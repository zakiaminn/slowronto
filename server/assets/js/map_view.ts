/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * map_view.ts
 * Draws the city on the canvas and moves it smoothly when delays change
 */

import { piecesBetween, toGrid, toTracks, trackSlowness, vehicleToGrid } from "./city_map.ts"
import type { CityMap } from "./city_map.ts"
import { CITY, LAKE } from "./city_outline.ts"
import { boxesAround, clearest, isFree } from "./labels.ts"
import type { Box, Side } from "./labels.ts"
import type { Delay, Vehicle } from "./live_data.ts"
import { COLUMNS, moved, normalGrid, ROWS, Warp } from "./warp.ts"
import type { Point, Track } from "./warp.ts"

// the colours, hot is only ever used for slow
const COLOURS = {
  outside: "#12303a",
  city: "#1b424d",
  lake: "#0a1f29",
  mesh: "#2c5661",
  vehicle: "#86b9b3",
  track: "#dfe8e0",
  text: "#f3f6f0",
  hot: "#ff5c74",
}
// the font for labels, the round one is on Apple devices and the others use their own
const FONT = "ui-rounded, system-ui, sans-serif"
// how long the city takes to swell or calm down, in milliseconds
const SWELL_TIME = 1600
// how long buses take to glide to a new place, in milliseconds
const GLIDE_TIME = 2000
// where to write the name of each line: a station at its end, and the side we like best
const LINE_LABELS: Record<string, [station: string, side: Side]> = {
  "1": ["Finch", "above"],
  "2": ["Kipling", "below"],
  // under it, because above it the name runs into Line 1 on a small map
  "4": ["Don Mills", "below"],
  "5": ["Mount Dennis", "below"],
  "6": ["Humber College", "below"],
}

// the spots for the name of a station, all of them touch the station
const ABOVE: Side[] = ["above", "above left", "above right"]
const BELOW: Side[] = ["below", "below left", "below right"]

// starts slow, speeds up and slows down again
const smooth = (t: number) => t * t * (3 - 2 * t)

// cuts a ring of lat and lon into points at most half a km apart, so long edges can bend
function toRing(numbers: number[]): Point[] {
  const ring: Point[] = []
  for (let i = 0; i < numbers.length; i += 2) {
    // the next corner
    const corner = toGrid(numbers[i], numbers[i + 1])
    // the corner before it, the first one has none
    const last = ring.at(-1) ?? corner
    // how many short steps it takes to get there
    const steps = Math.max(1, Math.ceil(Math.hypot(corner.x - last.x, corner.y - last.y) / 0.5))
    for (let s = 1; s <= steps; s++) {
      ring.push({ x: last.x + ((corner.x - last.x) * s) / steps, y: last.y + ((corner.y - last.y) * s) / steps })
    }
  }
  return ring
}

export class MapView {
  // the drawing surface, and the pen for it or for a picture
  private readonly canvas: HTMLCanvasElement
  private pen: CanvasRenderingContext2D
  // the stations and tracks, setMap fills these in
  private map!: CityMap
  private tracks!: Track[]
  private stations!: Map<string, Point>
  // the shapes under them
  private readonly city = CITY.map(toRing)
  private readonly lake = LAKE.map(toRing)
  // the math that swells the city
  private warp!: Warp
  // the grid as it is drawn right now
  private grid = normalGrid()
  // how slow each track is drawn right now, where we came from and where we are going
  private now!: Float64Array
  private before!: Float64Array
  private goal!: Float64Array
  // when the last change started
  private changedAt = -Infinity
  // the delays we show
  private delays: Delay[] = []
  // the parts that get a label, where their minutes can go, and if the track there goes more across than up
  private labels: { delay: Delay; spots: Point[]; flat: boolean }[] = []
  // what is on the screen in this drawing: all the words, and points along every track
  private words: Box[] = []
  private trackPoints: Point[] = []
  // the track pieces with no trains
  private stopped = new Set<number>()
  // where each bus is and where it was, by its id
  private vehicles = new Map<string, { from: Point; to: Point }>()
  private vehiclesAt = -Infinity
  // the station that is open, or null
  private selected: string | null = null
  // how much of the bottom is covered by the station box, right now and soon, in pixels
  private covered = 0
  private coveredGoal = 0
  // true while a frame is planned
  private planned = false
  // true when the person asked for less motion
  private readonly still = window.matchMedia("(prefers-reduced-motion: reduce)")
  // turns places on the grid into places on the screen
  private scale = 1
  private left = 0
  private top = 0

  constructor(canvas: HTMLCanvasElement, map: CityMap) {
    this.canvas = canvas
    // every browser we support has this
    this.pen = canvas.getContext("2d") as CanvasRenderingContext2D
    this.setMap(map)
    // draw again when the screen changes size
    new ResizeObserver(() => this.plan()).observe(canvas)
  }

  // changes the stations and tracks, this happens again when there is a new schedule
  setMap(map: CityMap): void {
    this.tracks = toTracks(map)
    this.map = map
    this.stations = new Map(map.stations.map((station) => [station.name, toGrid(station.lat, station.lon)]))
    this.warp = new Warp(this.tracks)
    // start from the normal city
    this.grid = normalGrid()
    this.now = new Float64Array(this.tracks.length).fill(1)
    this.before = this.now
    this.goal = this.now
    // and swell again for the delays we already have
    if (this.delays.length > 0) this.setDelays(this.delays)
    this.plan()
  }

  // changes the delays, the map moves there by itself, the most important delay comes first
  setDelays(delays: Delay[]): void {
    this.delays = delays
    this.labels = []
    this.stopped = new Set()
    // the pieces that already have a label
    const taken = new Set<number>()
    for (const delay of delays) {
      const pieces = piecesBetween(this.map, delay.line, delay.from, delay.to)
      if (delay.kind === "no_service") for (const piece of pieces) this.stopped.add(piece)
      // both directions share a track, and two labels on it could not be read, the list still has both
      if (pieces.length > 0 && !pieces.some((piece) => taken.has(piece))) {
        this.labels.push({ delay, ...this.spotsAlong(pieces) })
      }
      for (const piece of pieces) taken.add(piece)
    }
    // move from what is drawn now to the new delays, eased back so nothing folds
    this.before = this.now
    this.goal = this.warp.safe(trackSlowness(this.map, delays)).ratios
    this.changedAt = performance.now()
    this.plan()
  }

  // finds the places along a slow part where its minutes can go
  private spotsAlong(pieces: number[]): { spots: Point[]; flat: boolean } {
    // the middle of every slow piece
    const spots = pieces.map((i) => {
      const { from: a, to: b } = this.tracks[i]
      return { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }
    })
    const [first, last] = [this.tracks[pieces[0]].from, this.tracks[pieces[pieces.length - 1]].to]
    const flat = Math.abs(first.x - last.x) > 2 * Math.abs(first.y - last.y)
    // start in the middle, because the names are at the ends
    const middle = spots[Math.floor(spots.length / 2)]
    const away = (spot: Point) => Math.hypot(spot.x - middle.x, spot.y - middle.y)
    return { spots: spots.sort((a, b) => away(a) - away(b)), flat }
  }

  // moves the buses and streetcars to their new places
  setVehicles(vehicles: Vehicle[]): void {
    const time = performance.now()
    const next = new Map<string, { from: Point; to: Point }>()
    for (const vehicle of vehicles) {
      const [id] = vehicle
      const to = vehicleToGrid(vehicle)
      // start from where it is drawn now, new ones just appear
      const old = this.vehicles.get(id)
      next.set(id, { from: old ? this.between(old, time) : to, to })
    }
    this.vehicles = next
    this.vehiclesAt = time
    this.plan()
  }

  // marks a station on the map, or none with null
  select(station: string | null): void {
    this.selected = station
    this.plan()
  }

  // says how much of the bottom is covered, so the tracks can move out of the way
  setCovered(pixels: number): void {
    this.coveredGoal = pixels
    this.plan()
  }

  // finds the station closest to a place on the screen, or null if none is near
  stationAt(x: number, y: number): string | null {
    // a finger is about this many pixels off
    let closest = 26
    let found: string | null = null
    for (const [name, station] of this.stations) {
      const place = this.place(station)
      const distance = Math.hypot(place.x - x, place.y - y)
      // keep the best one so far
      if (distance < closest) [closest, found] = [distance, name]
    }
    return found
  }

  // draws the map as it is now on a new canvas, with room for words above and below the tracks
  picture(width: number, height: number, above: number, below: number): HTMLCanvasElement {
    const canvas = document.createElement("canvas")
    // twice as many pixels so it is sharp
    canvas.width = width * 2
    canvas.height = height * 2
    // remember how the screen looks
    const { pen, scale, left, top, selected } = this
    // draw on the picture instead, without the mark for the open station
    this.pen = canvas.getContext("2d") as CanvasRenderingContext2D
    this.pen.scale(2, 2)
    this.selected = null
    this.fit(width, height, above, below)
    this.draw(performance.now(), width, height)
    // go back to the screen
    Object.assign(this, { pen, scale, left, top, selected })
    return canvas
  }

  // where a bus is on its way to its new place
  private between({ from, to }: { from: Point; to: Point }, time: number): Point {
    const t = this.still.matches ? 1 : smooth(Math.min(1, (time - this.vehiclesAt) / GLIDE_TIME))
    return { x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t }
  }

  // asks for one new frame, asking twice still gives one
  private plan(): void {
    if (this.planned) return
    this.planned = true
    requestAnimationFrame((time) => {
      this.planned = false
      this.frame(time)
    })
  }

  // makes one frame
  private frame(time: number): void {
    // how far the change is, from 0 to 1
    const t = this.still.matches ? 1 : Math.min(1, Math.max(0, (time - this.changedAt) / SWELL_TIME))
    if (this.now !== this.goal) {
      // use the goal itself at the end so it is exact
      this.now = t === 1 ? this.goal : this.goal.map((goal, i) => this.before[i] + (goal - this.before[i]) * smooth(t))
      // work out the new grid, starting from the last one
      this.grid = this.warp.swell(this.now, this.grid)
    }
    // move the tracks a bit closer to where they should be, or all the way when it is almost there
    const missing = this.coveredGoal - this.covered
    this.covered = this.still.matches || Math.abs(missing) < 1 ? this.coveredGoal : this.covered + missing * 0.18
    // draw it, the title covers the top, and the buttons and the lowest name need the bottom
    const { clientWidth: width, clientHeight: height } = this.canvas
    this.resize(width, height)
    this.fit(width, height, Math.min(190, height * 0.28), 90 + this.covered)
    this.draw(time, width, height)
    // keep going until everything has arrived
    const gliding = !this.still.matches && time - this.vehiclesAt < GLIDE_TIME
    if (t < 1 || gliding || this.covered !== this.coveredGoal) this.plan()
  }

  // gives the canvas as many pixels as the screen has
  private resize(width: number, height: number): void {
    // more than 2 for each point is not worth the work
    const pixels = Math.min(2, window.devicePixelRatio || 1)
    // changing the size also clears the canvas, so only do it when needed
    if (this.canvas.width !== Math.round(width * pixels) || this.canvas.height !== Math.round(height * pixels)) {
      this.canvas.width = Math.round(width * pixels)
      this.canvas.height = Math.round(height * pixels)
    }
    this.pen.setTransform(pixels, 0, 0, pixels, 0, 0)
  }

  // makes all the tracks fit between the words above and below them
  private fit(width: number, height: number, above: number, below: number): void {
    // the box around all stations, on the normal map and on the swollen one
    const box = (points: Point[]) => {
      const xs = points.map((point) => point.x)
      const ys = points.map((point) => point.y)
      return { left: Math.min(...xs), right: Math.max(...xs), top: Math.min(...ys), bottom: Math.max(...ys) }
    }
    const places = [...this.stations.values()]
    const normal = box(places)
    const swollen = box(places.map((place) => moved(this.grid, place.x, place.y)))
    // the height that is left for the tracks
    const space = Math.max(120, height - above - below)
    // the normal map leaves room at the sides, so a swollen city really looks bigger
    const calm = Math.min((width * 0.82) / (normal.right - normal.left), (space * 0.82) / (normal.bottom - normal.top))
    // only shrink when the swollen city would not fit any more
    this.scale = Math.min(
      calm,
      (width * 0.94) / (swollen.right - swollen.left),
      (space * 0.98) / (swollen.bottom - swollen.top),
    )
    // keep the tracks in the middle, and a bit above the middle of their space
    this.left = width / 2 - ((swollen.left + swollen.right) / 2) * this.scale
    const spare = space - (swollen.bottom - swollen.top) * this.scale
    this.top = above + spare * 0.35 - swollen.top * this.scale
  }

  // turns a normal place into a place on the screen
  private place(point: Point): Point {
    const { x, y } = moved(this.grid, point.x, point.y)
    return { x: this.left + x * this.scale, y: this.top + y * this.scale }
  }

  // draws everything, from the bottom up
  private draw(time: number, width: number, height: number): void {
    const { pen } = this
    // small screens get thinner lines
    const size = Math.min(1.5, Math.max(1, width / 800))
    // land outside the city
    pen.fillStyle = COLOURS.outside
    pen.fillRect(0, 0, width, height)
    // the city, and the lake on top of it
    this.fill(this.city, COLOURS.city)
    this.fill(this.lake, COLOURS.lake)
    this.drawMesh(width, height)
    this.drawVehicles(time, size)
    this.drawTracks(size)
    this.drawLabels(width, size)
    this.drawSelected(width, size)
  }

  // fills a shape, rings inside it become holes
  private fill(rings: Point[][], colour: string): void {
    const { pen } = this
    pen.beginPath()
    for (const ring of rings) {
      for (const [i, point] of ring.entries()) {
        const { x, y } = this.place(point)
        if (i === 0) pen.moveTo(x, y)
        else pen.lineTo(x, y)
      }
      pen.closePath()
    }
    pen.fillStyle = colour
    pen.fill("evenodd")
  }

  // draws the 1 km squares, they glow where the city is slow
  private drawMesh(width: number, height: number): void {
    const { pen } = this
    // how far past the grid the screen goes, in km
    const extra = Math.ceil(Math.max(width, height) / this.scale / 2)
    // each piece of the mesh goes in one of 5 groups, from calm to hot
    const groups = Array.from({ length: 5 }, () => new Path2D())
    const line = (ax: number, ay: number, bx: number, by: number) => {
      const a = this.place({ x: ax, y: ay })
      const b = this.place({ x: bx, y: by })
      // skip pieces that are off the screen
      if (Math.max(a.x, b.x) < 0 || Math.min(a.x, b.x) > width || Math.max(a.y, b.y) < 0 || Math.min(a.y, b.y) > height) return
      // how much longer this piece got
      const growth = Math.hypot(b.x - a.x, b.y - a.y) / this.scale / Math.hypot(bx - ax, by - ay)
      // a tiny change is still calm
      const group = groups[Math.min(4, Math.max(0, Math.floor((growth - 1.05) * 6)))]
      group.moveTo(a.x, a.y)
      group.lineTo(b.x, b.y)
    }
    // the lines across, with one long piece on each side of the grid
    for (let row = -extra; row < ROWS + extra; row++) {
      line(-extra, row, 0, row)
      for (let column = 0; column < COLUMNS - 1; column++) line(column, row, column + 1, row)
      line(COLUMNS - 1, row, COLUMNS + extra, row)
    }
    // the lines down
    for (let column = -extra; column < COLUMNS + extra; column++) {
      line(column, -extra, column, 0)
      for (let row = 0; row < ROWS - 1; row++) line(column, row, column, row + 1)
      line(column, ROWS - 1, column, ROWS + extra)
    }
    pen.lineWidth = 1
    for (const [i, group] of groups.entries()) {
      // the first group is calm and the others are more and more hot
      pen.strokeStyle = i === 0 ? COLOURS.mesh : COLOURS.hot
      pen.globalAlpha = i === 0 ? 0.55 : 0.15 + i * 0.15
      pen.stroke(group)
    }
    pen.globalAlpha = 1
  }

  // draws every bus and streetcar as a small dot
  private drawVehicles(time: number, size: number): void {
    const { pen } = this
    pen.beginPath()
    for (const vehicle of this.vehicles.values()) {
      const { x, y } = this.place(this.between(vehicle, time))
      pen.moveTo(x + size, y)
      pen.arc(x, y, size, 0, Math.PI * 2)
    }
    pen.fillStyle = COLOURS.vehicle
    pen.globalAlpha = 0.7
    pen.fill()
    pen.globalAlpha = 1
  }

  // draws the lines and stations, slow parts are hot and thicker, and parts with no trains are dashed
  private drawTracks(size: number): void {
    const { pen } = this
    const calm = new Path2D()
    const slow = new Path2D()
    const stopped = new Path2D()
    this.trackPoints = []
    for (const [i, { from, to }] of this.tracks.entries()) {
      const path = this.now[i] <= 1.01 ? calm : this.stopped.has(i) ? stopped : slow
      // four short pieces, so the track bends with the city
      for (let s = 0; s <= 4; s++) {
        const { x, y } = this.place({ x: from.x + ((to.x - from.x) * s) / 4, y: from.y + ((to.y - from.y) * s) / 4 })
        if (s === 0) path.moveTo(x, y)
        else path.lineTo(x, y)
        this.trackPoints.push({ x, y })
      }
    }
    pen.lineCap = "round"
    pen.lineJoin = "round"
    pen.strokeStyle = COLOURS.track
    pen.lineWidth = 2 * size
    pen.stroke(calm)
    pen.strokeStyle = COLOURS.hot
    pen.lineWidth = 6 * size
    pen.stroke(slow)
    // round ends would fill the gaps
    pen.lineCap = "butt"
    pen.setLineDash([5 * size, 4 * size])
    pen.stroke(stopped)
    pen.setLineDash([])
    // the stations, small beads in the calm colour so they show up on slow parts too
    pen.beginPath()
    for (const station of this.stations.values()) {
      const { x, y } = this.place(station)
      pen.moveTo(x + 2 * size, y)
      pen.arc(x, y, 2 * size, 0, Math.PI * 2)
    }
    pen.fillStyle = COLOURS.track
    pen.fill()
  }

  // writes the real minutes beside each slow part or that it has no service, and the names of the lines
  // every label looks for a clear spot, so the most important ones go first
  private drawLabels(width: number, size: number): void {
    this.words = []
    // slow parts that touch share a station, and its name is only needed once
    const written = new Set<string>()
    for (const [place, { delay, spots, flat }] of this.labels.entries()) {
      const { kind, from, to, minutes } = delay
      // under a flat track, or to the right of a steep one
      const sides: Side[] = flat ? ["below", "above", "right", "left"] : ["right", "left", "below", "above"]
      const words = kind === "no_service" ? "No service" : `${minutes} min slower`
      const places = spots.map((spot) => this.place(spot))
      this.write(words, places, sides, (flat ? 22 : 12) * size, 700, 17 * size, COLOURS.hot, width)
      // the names at both ends, above the higher one and below the lower one
      const ends = [from, to].flatMap((name) => {
        const station = this.stations.get(name)
        return station ? [{ name, at: this.place(station) }] : []
      })
      ends.sort((a, b) => a.at.y - b.at.y)
      for (const [i, { name, at }] of ends.entries()) {
        if (written.has(name)) continue
        written.add(name)
        const around = i === 0 ? [...ABOVE, ...BELOW] : [...BELOW, ...ABOVE]
        // only the most important delay always gets its names, the others only when there is room
        this.write(name, [at], around, 14 * size, 600, 13 * size, COLOURS.text, width, place > 0)
      }
    }
    for (const [line, [name, side]] of Object.entries(LINE_LABELS)) {
      const station = this.stations.get(name)
      const sides: Side[] = [side, side === "above" ? "below" : "above", "left", "right"]
      if (station) this.write(`Line ${line}`, [this.place(station)], sides, 14 * size, 600, 12 * size, COLOURS.text, width)
    }
  }

  // puts a ring around the open station and writes its name
  private drawSelected(width: number, size: number): void {
    const name = this.selected
    const station = name && this.stations.get(name)
    if (!name || !station) return
    const { pen } = this
    const { x, y } = this.place(station)
    pen.beginPath()
    pen.arc(x, y, 8 * size, 0, Math.PI * 2)
    // a dark ring under a light one shows up on everything
    pen.strokeStyle = COLOURS.lake
    pen.lineWidth = 6
    pen.stroke()
    pen.strokeStyle = COLOURS.text
    pen.lineWidth = 2.5
    pen.stroke()
    // the ends of a slow part already have their names
    if (this.labels.some(({ delay }) => delay.from === name || delay.to === name)) return
    this.write(name, [{ x, y }], [...ABOVE, ...BELOW], 20 * size, 600, 13 * size, COLOURS.text, width)
  }

  // writes words with a dark edge in the clearest spot around a few places, and keeps them on the screen
  private write(
    words: string,
    places: Point[],
    sides: Side[],
    gap: number,
    weight: number,
    pixels: number,
    colour: string,
    width: number,
    skip = false,
  ): void {
    const { pen } = this
    pen.font = `${weight} ${pixels}px ${FONT}`
    // the size of the words, with a small gap at both sides
    const wide = pen.measureText(words).width + 8
    const boxes = places
      .flatMap((at) => boxesAround(at, sides, gap, wide, pixels * 1.2))
      .map((box) => ({ ...box, x: Math.min(width - wide / 2, Math.max(wide / 2, box.x)) }))
    const box = clearest(boxes, this.words, this.trackPoints)
    // some words are better left out than written over others
    if (skip && !isFree(box, this.words)) return
    this.words.push(box)
    pen.textAlign = "center"
    pen.textBaseline = "middle"
    // the dark edge keeps the words readable on top of lines
    pen.strokeStyle = COLOURS.lake
    pen.lineWidth = 4
    pen.lineJoin = "round"
    pen.strokeText(words, box.x, box.y)
    pen.fillStyle = colour
    pen.fillText(words, box.x, box.y)
  }
}
