/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * map_view.ts
 * Draws the city on the canvas and moves it smoothly when delays change
 */

import { piecesBetween, shortToGrid, toGrid, toTracks, trackSlowness, turned, vehicleToGrid } from "./city_map.ts"
import type { CityMap } from "./city_map.ts"
import { CITY, LAKE } from "./city_outline.ts"
import { boxesAround, clearest, isFree } from "./labels.ts"
import type { Box, Side } from "./labels.ts"
import type { Delay, Vehicle } from "./live_data.ts"
import { COLOURS, FONT, smooth, SWELL_TIME, whenLettersLoad } from "./look.ts"
import { STREETS } from "./streets.ts"
import { COLUMNS, moved, normalGrid, ROWS, Warp } from "./warp.ts"
import type { Point, Track } from "./warp.ts"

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

// Union Station, where the city is brightest
const DOWNTOWN = toGrid(43.6453, -79.3806)
// the spots for the name of a station, all of them touch the station
const ABOVE: Side[] = ["above", "above left", "above right"]
const BELOW: Side[] = ["below", "below left", "below right"]

// how the words of a label look, a fill or an edge makes it a tag
interface Style {
  // how far it is from its place, and how big the letters are
  gap: number
  pixels: number
  // the colour of the letters
  colour: string
  // what the tag is filled with, and the line around it
  fill?: string
  edge?: string
}

// adds points between corners that are far apart, at most half a km, so long edges can bend
function bendable(corners: Point[]): Point[] {
  return corners.flatMap((corner, i) => {
    // the corner before it, the first one has none
    const last = corners[i - 1] ?? corner
    // how many short steps it takes to get there
    const steps = Math.max(1, Math.ceil(Math.hypot(corner.x - last.x, corner.y - last.y) / 0.5))
    return Array.from({ length: steps }, (_, s) => ({
      x: last.x + ((corner.x - last.x) * (s + 1)) / steps,
      y: last.y + ((corner.y - last.y) * (s + 1)) / steps,
    }))
  })
}

// turns a ring of lat, lon, lat, lon and so on into points
function toRing(numbers: number[]): Point[] {
  const corners: Point[] = []
  for (let i = 0; i < numbers.length; i += 2) corners.push(toGrid(numbers[i], numbers[i + 1]))
  return bendable(corners)
}

// turns a street into points, every corner is a small step from the one before
function toStreet(numbers: number[]): Point[] {
  const corners: Point[] = []
  let [north, east] = [0, 0]
  for (let i = 0; i < numbers.length; i += 2) {
    north += numbers[i]
    east += numbers[i + 1]
    corners.push(shortToGrid(north, east))
  }
  return bendable(corners)
}

// makes a soft hot spot, many of them along a slow part look like heat
function makeSpark(): HTMLCanvasElement {
  const canvas = document.createElement("canvas")
  canvas.width = canvas.height = 128
  const pen = canvas.getContext("2d") as CanvasRenderingContext2D
  const glow = pen.createRadialGradient(64, 64, 0, 64, 64, 64)
  // the last two digits say how strong the colour is, it fades to nothing at the edge
  for (const [i, strength] of ["ff", "a0", "48", "12", "00"].entries()) glow.addColorStop(i / 4, COLOURS.hot + strength)
  pen.fillStyle = glow
  pen.fillRect(0, 0, 128, 128)
  return canvas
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
  private readonly streets = STREETS.map(toStreet)
  // the soft hot spot
  private readonly spark = makeSpark()
  // the stations where you can change lines
  private changes = new Set<string>()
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
  // how much room the words at the top and the buttons at the bottom need, in pixels
  private edges = [190, 170]
  // how much the station box covers of the bottom and of the right side, right now and soon, in pixels
  private covered = [0, 0]
  private coveredGoal = [0, 0]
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
    // draw again when the screen changes size, and when our letters are here
    new ResizeObserver(() => this.plan()).observe(canvas)
    whenLettersLoad(() => this.plan())
  }

  // changes the stations and tracks, this happens again when there is a new schedule
  setMap(map: CityMap): void {
    this.tracks = toTracks(map)
    this.map = map
    this.stations = new Map(map.stations.map((station) => [station.name, toGrid(station.lat, station.lon)]))
    // a station that is on more than one line
    const lines = new Map<string, Set<string>>()
    for (const [line, ...ends] of map.tracks) for (const name of ends) lines.set(name, (lines.get(name) ?? new Set()).add(line))
    this.changes = new Set([...lines].filter(([, on]) => on.size > 1).map(([name]) => name))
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
    const [first, last] = [this.tracks[pieces[0]].from, this.tracks[pieces[pieces.length - 1]].to].map(turned)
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

  // says how much room the words at the top and the buttons at the bottom need
  setEdges(top: number, bottom: number): void {
    this.edges = [top, bottom]
    this.plan()
  }

  // says how much of the bottom and of the right side is covered, so the tracks can move out of the way
  setCovered(bottom: number, right: number): void {
    this.coveredGoal = [bottom, right]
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
    const close = this.coveredGoal.every((goal, i) => Math.abs(goal - this.covered[i]) < 1)
    this.covered =
      this.still.matches || close
        ? this.coveredGoal
        : this.covered.map((covered, i) => covered + (this.coveredGoal[i] - covered) * 0.18)
    // draw it between the words and the buttons
    const { clientWidth: width, clientHeight: height } = this.canvas
    this.resize(width, height)
    const [below, right] = this.covered
    const [top, bottom] = this.edges
    this.fit(width - right, height, top, bottom + below)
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
    const normal = box(places.map(turned))
    const swollen = box(places.map((place) => turned(moved(this.grid, place.x, place.y))))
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
    const { x, y } = turned(moved(this.grid, point.x, point.y))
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
    // the city is lighter downtown, like it is at night
    const { x, y } = this.place(DOWNTOWN)
    const light = pen.createRadialGradient(x, y, 0, x, y, 20 * this.scale)
    light.addColorStop(0, COLOURS.downtown)
    light.addColorStop(1, COLOURS.city)
    this.fill(this.city, light)
    this.fill(this.lake, COLOURS.lake)
    this.drawShore(size)
    this.drawMesh(width, height)
    this.drawGlow()
    this.drawStreets(width, height, size)
    this.drawVehicles(time, size)
    this.drawTracks(size)
    this.drawSelected(size)
    this.drawLabels(width, size)
  }

  // the outline of a shape on the screen
  private outline(rings: Point[][]): Path2D {
    const path = new Path2D()
    for (const ring of rings) {
      for (const [i, point] of ring.entries()) {
        const { x, y } = this.place(point)
        if (i === 0) path.moveTo(x, y)
        else path.lineTo(x, y)
      }
      path.closePath()
    }
    return path
  }

  // fills a shape, rings inside it become holes
  private fill(rings: Point[][], colour: string | CanvasGradient): void {
    this.pen.fillStyle = colour
    this.pen.fill(this.outline(rings), "evenodd")
  }

  // draws the shallow water along the shore, a few wide soft lines that stay inside the lake
  private drawShore(size: number): void {
    const { pen } = this
    const shore = this.outline(this.lake)
    pen.save()
    pen.clip(shore, "evenodd")
    pen.strokeStyle = COLOURS.shore
    pen.lineJoin = "round"
    for (const wide of [60, 48, 37, 27, 18, 10, 3]) {
      pen.globalAlpha = 0.055
      pen.lineWidth = wide * size
      pen.stroke(shore)
    }
    pen.restore()
  }

  // draws the 1 km squares, they show how the land and the lake stretch
  private drawMesh(width: number, height: number): void {
    const { pen } = this
    // how far past the grid the screen goes, in km
    const extra = Math.ceil(Math.max(width, height) / this.scale / 2)
    const heat = this.heat(width, height)
    // the lines across, with one long piece on each side of the grid
    for (let row = -extra; row < ROWS + extra; row++) {
      heat.add({ x: -extra, y: row }, { x: 0, y: row })
      for (let column = 0; column < COLUMNS - 1; column++) heat.add({ x: column, y: row }, { x: column + 1, y: row })
      heat.add({ x: COLUMNS - 1, y: row }, { x: COLUMNS + extra, y: row })
    }
    // the lines down
    for (let column = -extra; column < COLUMNS + extra; column++) {
      heat.add({ x: column, y: -extra }, { x: column, y: 0 })
      for (let row = 0; row < ROWS - 1; row++) heat.add({ x: column, y: row }, { x: column, y: row + 1 })
      heat.add({ x: column, y: ROWS - 1 }, { x: column, y: ROWS + extra })
    }
    pen.lineWidth = 1
    heat.stroke(COLOURS.mesh, 0.32, 0.1)
  }

  // draws the streets, they stretch and get hot with the city
  private drawStreets(width: number, height: number, size: number): void {
    const { pen } = this
    const heat = this.heat(width, height)
    for (const street of this.streets) {
      for (let i = 1; i < street.length; i++) heat.add(street[i - 1], street[i])
    }
    pen.lineWidth = 0.9 * size
    pen.lineCap = "round"
    heat.stroke(COLOURS.street, 0.62, 0.3)
  }

  // collects lines in 5 groups, from calm to hot, by how much longer they got
  private heat(width: number, height: number) {
    const { pen } = this
    const groups = Array.from({ length: 5 }, () => new Path2D())
    const add = (from: Point, to: Point) => {
      const a = this.place(from)
      const b = this.place(to)
      // skip pieces that are off the screen
      if (Math.max(a.x, b.x) < 0 || Math.min(a.x, b.x) > width || Math.max(a.y, b.y) < 0 || Math.min(a.y, b.y) > height) return
      // how much longer this piece got
      const growth = Math.hypot(b.x - a.x, b.y - a.y) / this.scale / Math.hypot(to.x - from.x, to.y - from.y)
      // a tiny change is still calm
      const group = groups[Math.min(4, Math.max(0, Math.floor((growth - 1.05) * 6)))]
      group.moveTo(a.x, a.y)
      group.lineTo(b.x, b.y)
    }
    // draws them, calm and hot say how strong the colours are
    const stroke = (colour: string, calm: number, hot: number) => {
      for (const [i, group] of groups.entries()) {
        pen.strokeStyle = i === 0 ? colour : COLOURS.hot
        pen.globalAlpha = i === 0 ? calm : hot + i * 0.13
        pen.stroke(group)
      }
      pen.globalAlpha = 1
    }
    return { add, stroke }
  }

  // draws the heat around slow parts
  private drawGlow(): void {
    const { pen } = this
    pen.save()
    for (const [i, { from, to }] of this.tracks.entries()) {
      const strength = Math.min(1, (this.now[i] - 1) / 1.5)
      if (strength <= 0.01) continue
      // one spot for every km, so long and short pieces are as bright
      const km = Math.hypot(to.x - from.x, to.y - from.y)
      const spots = Math.max(1, Math.round(km))
      pen.globalAlpha = 0.3 * strength * Math.min(1, km / spots)
      const reach = 4.2 * this.scale * (1 + strength * 0.4)
      for (let s = 0; s < spots; s++) {
        const along = (s + 0.5) / spots
        const { x, y } = this.place({ x: from.x + (to.x - from.x) * along, y: from.y + (to.y - from.y) * along })
        pen.drawImage(this.spark, x - reach, y - reach, reach * 2, reach * 2)
      }
    }
    pen.restore()
  }

  // draws every bus and streetcar as a small light
  private drawVehicles(time: number, size: number): void {
    const { pen } = this
    pen.beginPath()
    for (const vehicle of this.vehicles.values()) {
      const { x, y } = this.place(this.between(vehicle, time))
      pen.moveTo(x + size, y)
      pen.arc(x, y, size, 0, Math.PI * 2)
    }
    pen.fillStyle = COLOURS.vehicle
    pen.globalAlpha = 0.75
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
    // a dark edge keeps the tracks apart from the streets
    pen.strokeStyle = COLOURS.lake
    pen.globalAlpha = 0.65
    pen.lineWidth = 7 * size
    pen.stroke(calm)
    pen.lineWidth = 13 * size
    pen.stroke(slow)
    pen.stroke(stopped)
    pen.globalAlpha = 1
    pen.strokeStyle = COLOURS.track
    pen.lineWidth = 2.6 * size
    pen.stroke(calm)
    pen.strokeStyle = COLOURS.hot
    pen.lineWidth = 7 * size
    pen.stroke(slow)
    // round ends would fill the gaps
    pen.lineCap = "butt"
    pen.setLineDash([5 * size, 4 * size])
    pen.stroke(stopped)
    pen.setLineDash([])
    // the stations, small beads in the calm colour so they show up on slow parts too
    const beads = new Path2D()
    const rings = new Path2D()
    for (const [name, station] of this.stations) {
      const { x, y } = this.place(station)
      // you can change lines at the bigger ones
      const [path, round] = this.changes.has(name) ? [rings, 3.6 * size] : [beads, 2.3 * size]
      path.moveTo(x + round, y)
      path.arc(x, y, round, 0, Math.PI * 2)
    }
    pen.fillStyle = COLOURS.track
    pen.fill(beads)
    pen.fillStyle = COLOURS.lake
    pen.fill(rings)
    pen.strokeStyle = COLOURS.track
    pen.lineWidth = 2 * size
    pen.stroke(rings)
  }

  // writes the minutes beside each slow part, the open station, and the names of stations and lines
  // every label looks for a clear spot, so the most important ones go first
  private drawLabels(width: number, size: number): void {
    this.words = []
    for (const [i, { delay, spots, flat }] of this.labels.entries()) {
      // the most important one gets all the words, the others only the minutes
      const words = delay.kind === "no_service" ? "No service" : i === 0 ? `${delay.minutes} min slower` : `+${delay.minutes} min`
      // under a flat track, or to the right of a steep one
      const sides: Side[] = flat ? ["below", "above", "right", "left"] : ["right", "left", "below", "above"]
      // no trains looks hollow, so you can tell it apart without the colour
      const tag =
        delay.kind === "no_service"
          ? { colour: COLOURS.hot, fill: COLOURS.lake, edge: COLOURS.hot }
          : { colour: COLOURS.lake, fill: COLOURS.hot }
      const style = { gap: (flat ? 26 : 16) * size, pixels: (i === 0 ? 15.5 : 13) * size, ...tag }
      this.write(words, spots.map((spot) => this.place(spot)), sides, style, width)
    }
    // the open station
    const written = new Set<string>()
    if (this.selected) this.writeStation(this.selected, [...ABOVE, ...BELOW], 21, width, size)
    if (this.selected) written.add(this.selected)
    // the names at both ends of the slow parts, above the higher one and below the lower one
    for (const [i, { delay }] of this.labels.entries()) {
      const height = (name: string) => this.place(this.stations.get(name) as Point).y
      const ends = [delay.from, delay.to].sort((a, b) => height(a) - height(b))
      for (const [end, name] of ends.entries()) {
        // slow parts that touch share a station, and its name is only needed once
        if (written.has(name)) continue
        written.add(name)
        // only the most important delay always gets its names, the others only when there is room
        const skip = i > 0 || this.selected !== null
        this.writeStation(name, end === 0 ? [...ABOVE, ...BELOW] : [...BELOW, ...ABOVE], 15, width, size, skip)
      }
    }
    for (const [line, [name, side]] of Object.entries(LINE_LABELS)) {
      const station = this.stations.get(name)
      const sides: Side[] = [side, side === "above" ? "below" : "above", "left", "right"]
      const style = { gap: 18 * size, pixels: 12.5 * size, colour: COLOURS.text, fill: COLOURS.lake, edge: COLOURS.street }
      if (station) this.write(`Line ${line}`, [this.place(station)], sides, style, width, true)
    }
  }

  // writes the name of a station
  private writeStation(name: string, sides: Side[], gap: number, width: number, size: number, skip = false): void {
    const station = this.stations.get(name)
    const style = { gap: gap * size, pixels: 14 * size, colour: COLOURS.text }
    if (station) this.write(name, [this.place(station)], sides, style, width, skip)
  }

  // puts a ring around the open station
  private drawSelected(size: number): void {
    const station = this.selected && this.stations.get(this.selected)
    if (!station) return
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
  }

  // writes words in the clearest spot around a few places, and keeps them on the screen
  // words without a tag get a dark edge, so you can read them on top of lines
  private write(words: string, places: Point[], sides: Side[], style: Style, width: number, skip = false): void {
    const { pen } = this
    const { gap, pixels, colour, fill, edge } = style
    pen.font = `700 ${pixels}px ${FONT}`
    // the size of the words, with some room around them
    const wide = pen.measureText(words).width + (fill ? pixels : 8)
    const high = pixels * (fill ? 1.6 : 1.2)
    // stay a bit away from the sides of the screen
    const most = width - wide / 2 - 4
    const boxes = places
      .flatMap((at) => boxesAround(at, sides, gap, wide, high))
      .map((box) => ({ ...box, x: Math.min(most, Math.max(wide / 2 + 4, box.x)) }))
    const box = clearest(boxes, this.words, this.trackPoints)
    // some words are better left out than written over others
    if (skip && !isFree(box, this.words)) return
    this.words.push(box)
    pen.lineJoin = "round"
    if (fill) {
      pen.beginPath()
      pen.roundRect(box.x - wide / 2, box.y - high / 2, wide, high, pixels * 0.4)
      pen.fillStyle = fill
      pen.fill()
      pen.strokeStyle = edge ?? COLOURS.lake
      pen.lineWidth = 1.5
      pen.stroke()
    }
    pen.textAlign = "center"
    pen.textBaseline = "alphabetic"
    // big letters are 0.7 high, so this puts them in the middle
    const y = box.y + pixels * 0.35
    if (!fill) {
      pen.strokeStyle = COLOURS.lake
      pen.lineWidth = 4
      pen.strokeText(words, box.x, y)
    }
    pen.fillStyle = colour
    pen.fillText(words, box.x, y)
  }
}
