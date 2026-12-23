/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * map_view.ts
 * Draws the city on the canvas and moves it smoothly when delays change
 */

import { piecesBetween, toGrid, toTracks } from "./city_map.ts"
import type { CityMap } from "./city_map.ts"
import { CITY, LAKE } from "./city_outline.ts"
import type { SlowStretch } from "./demo.ts"
import type { Vehicle } from "./live_data.ts"
import { COLUMNS, distanceToTrack, moved, normalGrid, ROWS, Warp } from "./warp.ts"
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
// where to write the name of each line: a station at its end, and if the name goes above or below
const LINE_LABELS: Record<string, [station: string, side: number]> = {
  "1": ["Finch", -1],
  "2": ["Kipling", 1],
  "4": ["Don Mills", -1],
  "5": ["Mount Dennis", 1],
  "6": ["Humber College", 1],
}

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
  // the drawing surface
  private readonly canvas: HTMLCanvasElement
  private readonly pen: CanvasRenderingContext2D
  // the stations and tracks
  private readonly map: CityMap
  private readonly tracks: Track[]
  private readonly stations: Map<string, Point>
  // the shapes under them
  private readonly city = CITY.map(toRing)
  private readonly lake = LAKE.map(toRing)
  // the math that swells the city
  private readonly warp: Warp
  // the grid as it is drawn right now
  private grid = normalGrid()
  // how slow each track is drawn right now, where we came from and where we are going
  private now: Float64Array
  private before: Float64Array
  private goal: Float64Array
  // when the last change started
  private changedAt = -Infinity
  // the slow parts, for the labels
  private stretches: SlowStretch[] = []
  // where the minutes go for each slow part
  private spots: Point[] = []
  // where each bus is and where it was, by its id
  private vehicles = new Map<string, { from: Point; to: Point }>()
  private vehiclesAt = -Infinity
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
    this.map = map
    this.tracks = toTracks(map)
    this.stations = new Map(map.stations.map((station) => [station.name, toGrid(station.lat, station.lon)]))
    this.warp = new Warp(this.tracks)
    // start with no delays
    this.now = new Float64Array(this.tracks.length).fill(1)
    this.before = this.now
    this.goal = this.now
    // draw again when the screen changes size
    new ResizeObserver(() => this.plan()).observe(canvas)
  }

  // changes the delays, the map moves there by itself
  setDelays(stretches: SlowStretch[]): void {
    this.stretches = stretches
    this.spots = stretches.map((stretch) => this.clearSpot(stretch))
    // no delay is 1
    const ratios = new Float64Array(this.tracks.length).fill(1)
    for (const { line, from, to, ratio } of stretches) {
      // when two delays overlap the worst one wins
      for (const piece of piecesBetween(this.map, line, from, to)) ratios[piece] = Math.max(ratios[piece], ratio)
    }
    // move from what is drawn now to the new delays, eased back so nothing folds
    this.before = this.now
    this.goal = this.warp.safe(ratios).ratios
    this.changedAt = performance.now()
    this.plan()
  }

  // finds the station on a slow part that is furthest from all other tracks, so the minutes have room
  private clearSpot({ line, from, to }: SlowStretch): Point {
    const pieces = piecesBetween(this.map, line, from, to)
    const others = this.tracks.filter((_, i) => !pieces.includes(i))
    // how much room a place has
    const room = (place: Point) => Math.min(...others.map((track) => distanceToTrack(place.x, place.y, track)))
    // compare the middle of every slow piece
    const middles = pieces.map((i) => {
      const { from: a, to: b } = this.tracks[i]
      return { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }
    })
    return middles.reduce((best, place) => (room(place) > room(best) ? place : best), middles[0])
  }

  // moves the buses and streetcars to their new places
  setVehicles(vehicles: Vehicle[]): void {
    const time = performance.now()
    const next = new Map<string, { from: Point; to: Point }>()
    for (const [id, , lat, lon] of vehicles) {
      const to = toGrid(lat, lon)
      // start from where it is drawn now, new ones just appear
      const old = this.vehicles.get(id)
      next.set(id, { from: old ? this.between(old, time) : to, to })
    }
    this.vehicles = next
    this.vehiclesAt = time
    this.plan()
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
    this.fit()
    this.draw(time)
    // keep going until everything has arrived
    if (t < 1 || (!this.still.matches && time - this.vehiclesAt < GLIDE_TIME)) this.plan()
  }

  // sets the canvas size and makes sure all the tracks fit on the screen
  private fit(): void {
    const { clientWidth: width, clientHeight: height } = this.canvas
    // screens with small pixels need more of them, more than 2 is not worth the work
    const pixels = Math.min(2, window.devicePixelRatio || 1)
    // changing the size also clears the canvas, so only do it when needed
    if (this.canvas.width !== Math.round(width * pixels) || this.canvas.height !== Math.round(height * pixels)) {
      this.canvas.width = Math.round(width * pixels)
      this.canvas.height = Math.round(height * pixels)
    }
    this.pen.setTransform(pixels, 0, 0, pixels, 0, 0)

    // the box around all stations, on the normal map and on the swollen one
    const box = (points: Point[]) => {
      const xs = points.map((point) => point.x)
      const ys = points.map((point) => point.y)
      return { left: Math.min(...xs), right: Math.max(...xs), top: Math.min(...ys), bottom: Math.max(...ys) }
    }
    const places = [...this.stations.values()]
    const normal = box(places)
    const swollen = box(places.map((place) => moved(this.grid, place.x, place.y)))
    // the title covers the top, so the tracks get the space under it
    const title = Math.min(190, height * 0.28)
    const space = height - title - 70
    // the normal map leaves room at the sides, so a swollen city really looks bigger
    const calm = Math.min((width * 0.82) / (normal.right - normal.left), (space * 0.82) / (normal.bottom - normal.top))
    // only shrink when the swollen city would not fit any more
    this.scale = Math.min(
      calm,
      (width * 0.94) / (swollen.right - swollen.left),
      (space * 0.98) / (swollen.bottom - swollen.top),
    )
    // keep the tracks in the middle, and a bit above the middle of the space under the title
    this.left = width / 2 - ((swollen.left + swollen.right) / 2) * this.scale
    const spare = space - (swollen.bottom - swollen.top) * this.scale
    this.top = title + spare * 0.35 - swollen.top * this.scale
  }

  // turns a normal place into a place on the screen
  private place(point: Point): Point {
    const { x, y } = moved(this.grid, point.x, point.y)
    return { x: this.left + x * this.scale, y: this.top + y * this.scale }
  }

  // draws everything, from the bottom up
  private draw(time: number): void {
    const { pen } = this
    const { clientWidth: width, clientHeight: height } = this.canvas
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

  // draws the lines and stations, slow parts are hot and thicker
  private drawTracks(size: number): void {
    const { pen } = this
    const calm = new Path2D()
    const slow = new Path2D()
    for (const [i, { from, to }] of this.tracks.entries()) {
      const path = this.now[i] > 1.01 ? slow : calm
      // four short pieces, so the track bends with the city
      for (let s = 0; s <= 4; s++) {
        const { x, y } = this.place({ x: from.x + ((to.x - from.x) * s) / 4, y: from.y + ((to.y - from.y) * s) / 4 })
        if (s === 0) path.moveTo(x, y)
        else path.lineTo(x, y)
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

  // writes the names of the lines, and the real minutes beside each slow part
  private drawLabels(width: number, size: number): void {
    for (const [line, [name, side]] of Object.entries(LINE_LABELS)) {
      const station = this.stations.get(name)
      if (!station) continue
      const { x, y } = this.place(station)
      this.write(`Line ${line}`, x, y + side * 14 * size, `600 ${12 * size}px ${FONT}`, COLOURS.text, width)
    }
    for (const [i, { from, to, minutes }] of this.stretches.entries()) {
      // the names at both ends
      for (const [name, side] of [[from, -1], [to, 1]] as const) {
        const station = this.stations.get(name)
        if (!station) continue
        const { x, y } = this.place(station)
        this.write(name, x, y + side * 14 * size, `600 ${13 * size}px ${FONT}`, COLOURS.text, width)
      }
      // the minutes go to the right of the clear spot
      const spot = this.spots[i]
      if (!spot) continue
      const { x, y } = this.place(spot)
      const words = `${minutes} min slower`
      const font = `700 ${17 * size}px ${FONT}`
      // half the width of the words, because they are written from their middle
      this.pen.font = font
      const half = this.pen.measureText(words).width / 2
      this.write(words, x + half + 12 * size, y, font, COLOURS.hot, width)
    }
  }

  // writes centred words with a dark edge, and keeps them on the screen
  private write(words: string, x: number, y: number, font: string, colour: string, width: number): void {
    const { pen } = this
    pen.font = font
    pen.textAlign = "center"
    pen.textBaseline = "middle"
    // half the width of the words, plus a small gap
    const half = pen.measureText(words).width / 2 + 6
    const safeX = Math.min(width - half, Math.max(half, x))
    // the dark edge keeps the words readable on top of lines
    pen.strokeStyle = COLOURS.lake
    pen.lineWidth = 4
    pen.lineJoin = "round"
    pen.strokeText(words, safeX, y)
    pen.fillStyle = colour
    pen.fillText(words, safeX, y)
  }
}
