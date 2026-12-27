/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * map_view.ts
 * Draws the city on the canvas and moves it smoothly when delays change
 */

import { piecesBetween, shortToGrid, toGrid, toTracks, trackSlowness, turned, vehicleToGrid } from "./city_map.ts"
import type { CityMap } from "./city_map.ts"
import { CITY, LAKE } from "./city_outline.ts"
import { boxesAround, clearest, distanceTo, isFree, isOffTrack } from "./labels.ts"
import type { Box, Side } from "./labels.ts"
import type { Delay, Vehicle } from "./live_data.ts"
import { COLOURS, FONT, smooth, SWELL_TIME, whenLettersLoad } from "./look.ts"
import { STREETS } from "./streets.ts"
import { moved, normalGrid, Warp } from "./warp.ts"
import type { Point, Track } from "./warp.ts"
import { closerFor, follow, goTo, keepInside, listenForZoom, WHOLE } from "./zoom.ts"
import type { Area, Fingers, Zoom } from "./zoom.ts"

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

// how far a finger is off, in pixels
const FINGER = 26
// from this much closer there is room for the names of all stations
const NAMES = 2.5

// streets longer than this many km are main streets
const MAIN_STREET = 9
// the spots for the name of a station, all of them touch the station
const ABOVE: Side[] = ["above", "above left", "above right"]
const BELOW: Side[] = ["below", "below left", "below right"]
const CORNERS: Side[] = ["below left", "below right", "above left", "above right"]

// the parts of the city, each with a few places where its name can go, the best one first
const PARTS: [name: string, ...places: [lat: number, lon: number][]][] = [
  ["Scarborough", [43.762, -79.235], [43.785, -79.25], [43.738, -79.24]],
  ["Etobicoke", [43.675, -79.557], [43.62, -79.525], [43.695, -79.565]],
  ["North York", [43.742, -79.362], [43.757, -79.45], [43.735, -79.335]],
]
// the same for the lake
const WATER: [name: string, ...places: [lat: number, lon: number][]] = [
  "Lake Ontario",
  [43.689, -79.212],
  [43.68, -79.17],
  [43.665, -79.18],
  [43.662, -79.25],
  [43.633, -79.275],
  [43.61, -79.32],
  [43.595, -79.42],
]

// how the words of a label look
interface Style {
  // how far it is from its place, and how big the letters are
  gap: number
  pixels: number
  // the colour of the letters, and of the edge around them that keeps them easy to read on top of lines
  colour: string
  edge: string
}

// how to look for a place for a label, see write
interface Options {
  skip?: boolean
  corners?: boolean
  others?: Point[]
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

// how long a street is, in km
const lengthOf = (street: Point[]) => street.reduce((km, { x, y }, i) => (i === 0 ? 0 : km + Math.hypot(x - street[i - 1].x, y - street[i - 1].y)), 0)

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
  // the small streets first and the main streets on top of them
  private readonly small = this.streets.filter((street) => lengthOf(street) <= MAIN_STREET)
  private readonly main = this.streets.filter((street) => lengthOf(street) > MAIN_STREET)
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
  // the first and the last line of pixels that no words or buttons of the page cover, and the last column
  private open = [0, 0, 0]
  // how close we are, right now and soon, and where the tracks are on the whole map
  private zoom = WHOLE
  private zoomGoal = WHOLE
  private tracksAt: Area = { left: 0, right: 0, top: 0, bottom: 0 }
  // hears it when we start or stop being close, and gives back where the button for the way back is
  private readonly onClose: (close: boolean) => Box | null
  private button: Box | null = null
  // what it heard last
  private told = false

  constructor(canvas: HTMLCanvasElement, map: CityMap, onClose: (close: boolean) => Box | null) {
    this.canvas = canvas
    this.onClose = onClose
    // every browser we support has this
    this.pen = canvas.getContext("2d") as CanvasRenderingContext2D
    this.setMap(map)
    listenForZoom(canvas, this)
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
    const place = station && this.stations.get(station)
    // when we are close, bring the station to the middle of what the box leaves free
    if (place && this.isClose) this.comeTo(this.place(place), this.zoomGoal.by)
    this.plan()
  }

  // true when we are closer than the whole city
  get isClose(): boolean {
    return this.zoomGoal.by > 1.01
  }

  // follows two fingers or the mouse, right away
  zoomWith(from: Fingers, to: Fingers): void {
    this.zoom = keepInside(follow(this.zoom, from, to), this.tracksAt, this.free([0, 0]))
    this.zoomGoal = this.zoom
    this.plan()
  }

  // glides until a spot of the screen is in the middle of what the box leaves free
  private comeTo(spot: Point, by: number): void {
    this.zoomGoal = keepInside(goTo(this.zoom, spot, by, this.free(this.coveredGoal)), this.tracksAt, this.free([0, 0]))
    this.plan()
  }

  // goes back to the whole city
  showAll(): void {
    this.zoomGoal = WHOLE
    this.plan()
  }

  // goes closer when a finger cannot tell the stations here apart, and says if it did
  goCloser(x: number, y: number): boolean {
    const away = (a: Point, b: Point) => Math.hypot(a.x - b.x, a.y - b.y)
    const near = [...this.stations.values()].map((station) => this.place(station)).sort((a, b) => away(a, { x, y }) - away(b, { x, y }))
    const others = near.slice(1).filter((other) => away(other, { x, y }) < FINGER)
    // how far the closest station is from the one next to it
    const by = closerFor(Math.min(...others.map((other) => away(near[0], other))), this.zoom.by)
    if (by === null) return false
    this.comeTo({ x, y }, by)
    return true
  }

  // the part of the screen that nothing covers
  private free([below, right]: number[]): Area {
    const { clientWidth, clientHeight } = this.canvas
    const [top, bottom] = this.edges
    return { left: 0, right: clientWidth - right, top, bottom: clientHeight - bottom - below }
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
    // the words and the buttons cover the map when we are close
    const [top, bottom] = this.bands()
    if (this.isClose && (y < top || y > bottom)) return null
    let closest = FINGER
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
    const { pen, scale, left, top, open, selected, zoom, tracksAt } = this
    // draw on the picture instead, without the mark for the open station
    this.pen = canvas.getContext("2d") as CanvasRenderingContext2D
    this.pen.scale(2, 2)
    this.selected = null
    // always the whole city, zoom 1 also means that there is no button
    this.zoom = WHOLE
    this.fit(width, height, above, below)
    // people see it small in a chat, so the words and lines are bigger than on the page
    this.draw(performance.now(), width, height, 1.25)
    // go back to the screen
    Object.assign(this, { pen, scale, left, top, open, selected, zoom, tracksAt })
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
    const glide = (now: number[], goal: number[], almost: number) =>
      this.still.matches || goal.every((end, i) => Math.abs(end - now[i]) < almost) ? goal : now.map((at, i) => at + (goal[i] - at) * 0.18)
    // while we are close the box only covers the map, because making everything smaller would lose our spot
    if (!this.isClose) this.covered = glide(this.covered, this.coveredGoal, 1)
    const [by, x, y] = glide([this.zoom.by, this.zoom.x, this.zoom.y], [this.zoomGoal.by, this.zoomGoal.x, this.zoomGoal.y], 0.01)
    this.zoom = { by, x, y }
    const arrived = by === this.zoomGoal.by && x === this.zoomGoal.x && y === this.zoomGoal.y && (this.isClose || this.covered === this.coveredGoal)
    // tell the page, so it can show the way back
    if (this.told !== this.isClose) {
      this.told = this.isClose
      this.button = this.onClose(this.told)
    }
    // draw it between the words and the buttons
    const { clientWidth: width, clientHeight: height } = this.canvas
    this.resize(width, height)
    const [below, right] = this.covered
    const [top, bottom] = this.edges
    this.fit(width - right, height, top, bottom + below)
    this.draw(time, width, height)
    // keep going until everything has arrived
    const gliding = !this.still.matches && time - this.vehiclesAt < GLIDE_TIME
    if (t < 1 || gliding || !arrived) this.plan()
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
    this.open = [above, height - below, width]
    // remember where the tracks are on the whole map, and then go closer
    const { left, top, scale } = this
    this.tracksAt = {
      left: left + swollen.left * scale,
      right: left + swollen.right * scale,
      top: top + swollen.top * scale,
      bottom: top + swollen.bottom * scale,
    }
    const { by, x, y } = this.zoom
    this.scale = scale * by
    this.left = left * by + x
    this.top = top * by + y
  }

  // the first and the last line of pixels of the map when we are close, the words and the buttons get the rest
  private bands(): [top: number, bottom: number] {
    const [top, bottom] = this.edges
    return [top - 16, this.canvas.clientHeight - bottom + 12]
  }

  // turns a normal place into a place on the screen
  private place(point: Point): Point {
    const { x, y } = turned(moved(this.grid, point.x, point.y))
    return { x: this.left + x * this.scale, y: this.top + y * this.scale }
  }

  // draws everything, from the bottom up
  // size is how big the lines and words are, small screens get smaller ones
  private draw(time: number, width: number, height: number, size = Math.min(1.5, Math.max(1, width / 800))): void {
    const { pen } = this
    // land outside the city
    pen.fillStyle = COLOURS.outside
    pen.fillRect(0, 0, width, height)
    this.fill(this.city, COLOURS.city)
    this.fill(this.lake, COLOURS.lake)
    this.drawStreets(this.small, 0.8 * size, 0.5)
    this.drawStreets(this.main, 1.6 * size, 0.85)
    // lines and stations get a bit bigger when we are close
    const bigger = size * Math.min(1.7, this.zoom.by ** 0.3)
    this.drawVehicles(time, bigger)
    this.drawTracks(bigger)
    this.drawSelected(bigger)
    // the words stay out from under the station box, and when we are close the map does not move out of its way
    this.drawLabels(this.zoom.by > 1.01 ? width - this.coveredGoal[1] : this.open[2], size)
    if (this.zoom.by > 1) this.drawBands(width, height)
  }

  // covers the map behind the words and the buttons when we are close, or nobody could read them
  private drawBands(width: number, height: number): void {
    const { pen } = this
    const [top, bottom] = this.bands()
    // comes in slowly at the start
    pen.globalAlpha = Math.min(1, (this.zoom.by - 1) * 3)
    pen.fillStyle = COLOURS.outside
    pen.fillRect(0, 0, width, top)
    pen.fillStyle = COLOURS.lake
    pen.fillRect(0, bottom, width, height - bottom)
    pen.globalAlpha = 1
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
  private fill(rings: Point[][], colour: string): void {
    this.pen.fillStyle = colour
    this.pen.fill(this.outline(rings), "evenodd")
  }

  // draws streets, the ones that stretch get thinner and lighter, like elastic
  private drawStreets(streets: Point[][], wide: number, strong: number): void {
    const { pen } = this
    // 5 groups, from calm to very stretched, because one stroke for each is much faster than one for each street
    const groups = Array.from({ length: 5 }, () => new Path2D())
    for (const street of streets) {
      // the corner before this one, on the normal map and on the screen
      let last = street[0]
      let a = this.place(last)
      for (const corner of street.slice(1)) {
        const b = this.place(corner)
        // how much longer this piece got
        const growth = Math.hypot(b.x - a.x, b.y - a.y) / this.scale / Math.hypot(corner.x - last.x, corner.y - last.y)
        // a tiny change is still calm
        const group = groups[Math.min(4, Math.max(0, Math.floor((growth - 1.05) * 4)))]
        group.moveTo(a.x, a.y)
        group.lineTo(b.x, b.y)
        last = corner
        a = b
      }
    }
    pen.strokeStyle = COLOURS.street
    pen.lineCap = "round"
    for (const [i, group] of groups.entries()) {
      pen.globalAlpha = strong * (1 - i * 0.13)
      pen.lineWidth = wide * (1 - i * 0.1)
      pen.stroke(group)
    }
    pen.globalAlpha = 1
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
    pen.globalAlpha = 0.6
    pen.fill()
    pen.globalAlpha = 1
  }

  // draws the lines and stations, slow parts are hot and thicker, and parts with no trains are dashed
  private drawTracks(size: number): void {
    const { pen } = this
    const calm = new Path2D()
    const slow = new Path2D()
    const stopped = new Path2D()
    // the stations on slow parts
    const hot = new Set<string>()
    this.trackPoints = []
    for (const [i, { from, to }] of this.tracks.entries()) {
      if (this.now[i] > 1.01) for (const name of this.map.tracks[i].slice(1)) hot.add(name)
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
    // an edge in the colour of the city keeps the tracks apart from the streets
    pen.strokeStyle = COLOURS.city
    pen.lineWidth = 9 * size
    pen.stroke(calm)
    pen.lineWidth = 17 * size
    pen.stroke(slow)
    pen.stroke(stopped)
    // slow parts are about three times as thick
    pen.strokeStyle = COLOURS.track
    pen.lineWidth = 4.4 * size
    pen.stroke(calm)
    pen.strokeStyle = COLOURS.hot
    pen.lineWidth = 12 * size
    pen.stroke(slow)
    // round ends would fill the gaps
    pen.lineCap = "butt"
    pen.setLineDash([6 * size, 5 * size])
    pen.stroke(stopped)
    pen.setLineDash([])
    // the stations are small holes in the track, a bit bigger on slow parts
    const holes = new Path2D()
    const rings = new Path2D()
    for (const [name, station] of this.stations) {
      const { x, y } = this.place(station)
      const slowHere = hot.has(name)
      // you can change lines at the bigger ones
      const [path, round] = this.changes.has(name) ? [rings, (slowHere ? 5.4 : 4.2) * size] : [holes, (slowHere ? 2.4 : 1.1) * size]
      path.moveTo(x + round, y)
      path.arc(x, y, round, 0, Math.PI * 2)
    }
    pen.fillStyle = COLOURS.city
    pen.fill(holes)
    pen.fillStyle = COLOURS.track
    pen.fill(rings)
    pen.strokeStyle = COLOURS.city
    pen.lineWidth = 2 * size
    pen.stroke(rings)
  }

  // writes the minutes beside each slow part, the open station, and the names of stations and lines
  // every label looks for a clear spot, so the most important ones go first
  private drawLabels(width: number, size: number): void {
    // nothing goes under the button
    this.words = this.button && this.zoom.by > 1 ? [this.button] : []
    // the names we already wrote
    const written = new Set<string>()
    // the most important slow part gets its minutes and its names before anything else
    if (this.labels.length > 0) {
      this.writeMinutes(0, width, size)
      this.writeEnds(0, width, size, written)
    }
    // the open station, when we are close its name goes beside it like all others, or it could look like the name of the next one
    const near: Side[] = this.zoom.by >= NAMES ? ["right", "left"] : []
    if (this.selected && !written.has(this.selected)) this.writeStation(this.selected, [...near, ...ABOVE, ...BELOW], 21, width, size)
    if (this.selected) written.add(this.selected)
    // the minutes of the other slow parts come before any of their names, because the minutes matter more
    for (let i = 1; i < this.labels.length; i++) this.writeMinutes(i, width, size)
    for (let i = 1; i < this.labels.length; i++) this.writeEnds(i, width, size, written)
    for (const [line, [name, side]] of Object.entries(LINE_LABELS)) {
      const station = this.stations.get(name)
      const sides: Side[] = [side, side === "above" ? "below" : "above", "left", "right"]
      const style = { gap: 16 * size, pixels: 14 * size, colour: COLOURS.text, edge: COLOURS.city }
      if (station) this.write(`Line ${line}`, [this.place(station)], sides, style, width, { skip: true })
    }
    // the names of all stations when there is room for them, the ones where you can change lines first
    if (this.zoom.by >= NAMES) {
      const names = [...this.stations.keys()].filter((name) => !written.has(name))
      for (const name of names.sort((a, b) => Number(this.changes.has(b)) - Number(this.changes.has(a)))) {
        this.writeStation(name, ["right", "left", "below", "above", ...CORNERS], 12, width, size, true)
      }
    }
    this.nameParts(width, size)
  }

  // writes how many minutes a slow part takes longer
  private writeMinutes(i: number, width: number, size: number): void {
    const { delay, spots, flat } = this.labels[i]
    const words = delay.kind === "no_service" ? "No service" : `+${delay.minutes} min`
    // under a flat track, or to the right of a steep one
    const sides: Side[] = flat ? ["below", "above", "right", "left"] : ["right", "left", "below", "above"]
    // the most important one is the biggest, and all of them are big enough to read in the hot colour
    const style = { gap: (flat ? 24 : 16) * size, pixels: (i === 0 ? 24 : 19) * size, colour: COLOURS.hot, edge: COLOURS.city }
    // where the other slow parts are, minutes that are closer to one of those would look like theirs
    const others = this.labels.flatMap((label, other) => (other === i ? [] : label.spots.map((spot) => this.place(spot))))
    this.write(words, spots.map((spot) => this.place(spot)), sides, style, width, { corners: true, others })
  }

  // writes the names at both ends of a slow part, above the higher one and below the lower one
  private writeEnds(i: number, width: number, size: number, written: Set<string>): void {
    const { delay } = this.labels[i]
    const height = (name: string) => this.place(this.stations.get(name) as Point).y
    const ends = [delay.from, delay.to].sort((a, b) => height(a) - height(b))
    for (const [end, name] of ends.entries()) {
      // slow parts that touch share a station, and its name is only needed once
      if (written.has(name)) continue
      written.add(name)
      // only the most important delay always gets its names, the others only when there is room
      this.writeStation(name, end === 0 ? [...ABOVE, ...BELOW] : [...BELOW, ...ABOVE], 15, width, size, i > 0)
    }
  }

  // writes the names of the lake and the parts of the city, each only where there is room for it
  private nameParts(width: number, size: number): void {
    const { pen } = this
    const lake = this.outline(this.lake)
    // the canvas asks for its own pixels here, and there are more of those than on the page
    const { a: pixels } = pen.getTransform()
    const wet = (x: number, y: number) => pen.isPointInPath(lake, x * pixels, y * pixels, "evenodd")
    for (const [name, ...places] of [WATER, ...PARTS]) {
      const water = name === WATER[0]
      const style = { gap: 0, pixels: (water ? 16 : 13) * size, colour: water ? COLOURS.water : COLOURS.place, edge: water ? COLOURS.lake : COLOURS.city }
      for (const [lat, lon] of places) {
        const at = this.place(toGrid(lat, lon))
        const box = this.boxFor(name, at, style)
        const [first, last, up, down] = [box.x - box.width / 2, box.x + box.width / 2, box.y - box.height / 2, box.y + box.height / 2]
        // it has to be on the screen and not under the words or the buttons of the page
        if (first < 4 || last > width - 4 || up < this.open[0] || down > this.open[1]) continue
        // and not on top of other words or a track
        if (!isFree(box, this.words) || !isOffTrack(box, this.trackPoints)) continue
        // the lake has its name on the water, and the parts of the city have theirs on land
        const corners = [first, box.x, last].flatMap((x) => [wet(x, up), wet(x, down)])
        if (corners.some((one) => one !== water)) continue
        this.put(name, box, style)
        break
      }
    }
  }

  // writes the name of a station
  private writeStation(name: string, sides: Side[], gap: number, width: number, size: number, skip = false): void {
    const station = this.stations.get(name)
    const style = { gap: gap * size, pixels: 14 * size, colour: COLOURS.text, edge: COLOURS.city }
    if (station) this.write(name, [this.place(station)], sides, style, width, { skip })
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
  // skip leaves them out when there is no room, corners also tries the corners when every side is taken,
  // and the words never go closer to one of the others than to their own places
  private write(words: string, places: Point[], sides: Side[], style: Style, width: number, options: Options = {}): void {
    const { skip = false, corners = false, others = [] } = options
    // when we are close, words only go next to places that are still on the screen
    const [top, low] = this.bands()
    // an open station box covers the lowest part, it starts about 30 pixels under the room we made for it
    const bottom = Math.min(low, low + 30 - this.coveredGoal[0])
    const seen = this.zoom.by > 1.01 ? places.filter(({ x, y }) => x > 0 && x < width && y > top && y < bottom) : places
    if (seen.length === 0) return
    const { width: wide, height: high } = this.boxFor(words, seen[0], style)
    // stay a bit away from the sides of the screen
    const most = width - wide / 2 - 4
    // the best side goes first at all the places, because on the other side there can be another line in between
    const around = (some: Side[]) => some.flatMap((side) => seen.flatMap((at) => boxesAround(at, [side], style.gap, wide, high)))
    // the corners touch the track, so they come after every place on a side
    const boxes = [...around(sides), ...(corners ? around(CORNERS) : [])].map((box) => ({ ...box, x: Math.min(most, Math.max(wide / 2 + 4, box.x)) }))
    const own = boxes.filter((box) => others.length === 0 || distanceTo(box, places) < distanceTo(box, others))
    // when we are close, half a word at the edge of the map helps nobody
    const whole = this.zoom.by > 1.01 ? own.filter(({ y }) => y - high / 2 > top && y + high / 2 < bottom) : own
    if (skip && whole.length === 0) return
    const box = clearest(whole.length > 0 ? whole : own.length > 0 ? own : boxes, this.words, this.trackPoints)
    // some words are better left out than written over others
    if (skip && !isFree(box, this.words)) return
    this.put(words, box, style)
  }

  // the box around some words with a place in its middle, with some room around them
  private boxFor(words: string, { x, y }: Point, { pixels }: Style): Box {
    this.pen.font = `700 ${pixels}px ${FONT}`
    return { x, y, width: this.pen.measureText(words).width + 8, height: pixels * 1.2 }
  }

  // writes words in a box, and remembers it so that nothing else goes there
  private put(words: string, box: Box, { pixels, colour, edge }: Style): void {
    const { pen } = this
    this.words.push(box)
    pen.font = `700 ${pixels}px ${FONT}`
    pen.textAlign = "center"
    pen.textBaseline = "alphabetic"
    // big letters are 0.7 high, so this puts them in the middle
    const y = box.y + pixels * 0.35
    // the edge goes under the letters, bigger letters get a wider one
    pen.lineJoin = "round"
    pen.strokeStyle = edge
    pen.lineWidth = Math.max(5, pixels * 0.3)
    pen.strokeText(words, box.x, y)
    pen.fillStyle = colour
    pen.fillText(words, box.x, y)
  }
}
