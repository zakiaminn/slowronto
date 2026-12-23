/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * warp.ts
 * Swells the map around slow pieces of track without ever folding it
 * it only does the math, drawing happens somewhere else
 */

// a place on the map, in km from the top left corner of the grid
export interface Point {
  x: number
  y: number
}

// a straight piece of track between two stations
export interface Track {
  from: Point
  to: Point
}

// how many grid points there are across and down
export const COLUMNS = 47
export const ROWS = 34
// how many grid points there are in total
const COUNT = COLUMNS * ROWS
// how far the swelling reaches from the track, in km
const REACH = 2.5
// a tiny pull back to the normal map, it keeps the whole map from drifting away
const PULL = 0.001
// no triangle may shrink below this share of its normal size
export const SMALLEST = 0.15
// how much to ease the effect back each time it is too strong
const EASE = 0.85

// every grid point as x, y, x, y and so on
export type Grid = Float64Array

// makes the normal grid, with 1 km between points
export function normalGrid(): Grid {
  // two numbers for each point
  const grid = new Float64Array(COUNT * 2)
  // go through every point
  for (let i = 0; i < COUNT; i++) {
    // how far across it is
    grid[i * 2] = i % COLUMNS
    // how far down it is
    grid[i * 2 + 1] = Math.floor(i / COLUMNS)
  }
  return grid
}

// the shortest distance from a point to a piece of track
export function distanceToTrack(px: number, py: number, track: Track): number {
  // the track as an arrow
  const dx = track.to.x - track.from.x
  const dy = track.to.y - track.from.y
  // its length squared
  const length = dx * dx + dy * dy
  // how far along the track the closest spot is, from 0 to 1
  const along = length === 0 ? 0 : ((px - track.from.x) * dx + (py - track.from.y) * dy) / length
  // stay between the two ends
  const t = Math.min(1, Math.max(0, along))
  // the distance to that spot
  return Math.hypot(px - (track.from.x + t * dx), py - (track.from.y + t * dy))
}

// finds where a normal place ends up on a swollen grid
export function moved(grid: Grid, x: number, y: number): Point {
  // the nearest place that is still on the grid
  const gx = Math.min(COLUMNS - 1, Math.max(0, x))
  const gy = Math.min(ROWS - 1, Math.max(0, y))
  // the cell it is in
  const column = Math.min(COLUMNS - 2, Math.floor(gx))
  const row = Math.min(ROWS - 2, Math.floor(gy))
  // how far across and down that cell it is, from 0 to 1
  const u = gx - column
  const v = gy - row
  // the four corners of the cell
  const a = (row * COLUMNS + column) * 2
  const b = a + 2
  const c = a + COLUMNS * 2
  const d = c + 2
  // mixes the four corners, for x and then for y
  const mix = (k: number) =>
    (1 - v) * ((1 - u) * grid[a + k] + u * grid[b + k]) + v * ((1 - u) * grid[c + k] + u * grid[d + k])
  // places outside the grid move along with its edge
  return { x: mix(0) + x - gx, y: mix(1) + y - gy }
}

// the smallest triangle compared to its normal size, below zero means the map folded
export function smallestTriangle(grid: Grid): number {
  // start with something bigger than any answer
  let smallest = Infinity
  // twice the size of the triangle between three points, below zero if it is flipped
  const size = (a: number, b: number, c: number) =>
    (grid[b * 2] - grid[a * 2]) * (grid[c * 2 + 1] - grid[a * 2 + 1]) -
    (grid[c * 2] - grid[a * 2]) * (grid[b * 2 + 1] - grid[a * 2 + 1])
  // go through every cell
  for (let row = 0; row < ROWS - 1; row++) {
    for (let column = 0; column < COLUMNS - 1; column++) {
      // its four corners
      const a = row * COLUMNS + column
      const b = a + 1
      const c = a + COLUMNS
      const d = c + 1
      // the four triangles you get by cutting it both ways, each is normally size 1
      smallest = Math.min(smallest, size(a, b, c), size(b, d, c), size(a, b, d), size(a, d, c))
    }
  }
  return smallest
}

// works out swollen grids for one set of tracks
export class Warp {
  // the grid points at the two ends of every edge
  private readonly starts: Uint16Array
  private readonly ends: Uint16Array
  // how strongly each edge feels each track, from 0 to 1
  private readonly feel: Float32Array
  // the normal grid
  private readonly normal = normalGrid()
  // how many tracks and edges there are
  private readonly tracks: number
  private readonly edges: number

  constructor(tracks: Track[]) {
    // collect the edges here first
    const starts: number[] = []
    const ends: number[] = []
    // go through every grid point
    for (let row = 0; row < ROWS; row++) {
      for (let column = 0; column < COLUMNS; column++) {
        // its number
        const here = row * COLUMNS + column
        // the edge to the right
        if (column < COLUMNS - 1) (starts.push(here), ends.push(here + 1))
        // the edge down
        if (row < ROWS - 1) (starts.push(here), ends.push(here + COLUMNS))
        // the two diagonals of the cell
        if (column < COLUMNS - 1 && row < ROWS - 1) {
          starts.push(here, here + 1)
          ends.push(here + COLUMNS + 1, here + COLUMNS)
        }
      }
    }
    // keep them in a faster form
    this.starts = Uint16Array.from(starts)
    this.ends = Uint16Array.from(ends)
    this.tracks = tracks.length
    this.edges = starts.length
    // work out how strongly each edge feels each track, only once because it never changes
    this.feel = new Float32Array(this.edges * tracks.length)
    for (let e = 0; e < this.edges; e++) {
      // the middle of the edge
      const x = (this.normal[starts[e] * 2] + this.normal[ends[e] * 2]) / 2
      const y = (this.normal[starts[e] * 2 + 1] + this.normal[ends[e] * 2 + 1]) / 2
      // close tracks count almost fully and far ones hardly at all
      for (let t = 0; t < tracks.length; t++) {
        this.feel[e * tracks.length + t] = Math.exp(-((distanceToTrack(x, y, tracks[t]) / REACH) ** 2))
      }
    }
  }

  // how much each edge should grow, 1 means not at all
  growth(ratios: ArrayLike<number>): Float64Array {
    // start with no growth
    const growth = new Float64Array(this.edges).fill(1)
    // only slow tracks matter
    for (let t = 0; t < this.tracks; t++) {
      if (ratios[t] <= 1) continue
      // each edge listens to the worst delay near it
      for (let e = 0; e < this.edges; e++) {
        growth[e] = Math.max(growth[e], 1 + (ratios[t] - 1) * this.feel[e * this.tracks + t])
      }
    }
    return growth
  }

  // finds the grid whose edges are as close as possible to the sizes we want
  // it uses conjugate gradient, which starts from a guess and improves it step by step
  // a good guess, like the last frame, makes it much faster
  swell(ratios: ArrayLike<number>, guess: Grid = this.normal): Grid {
    const { starts, ends, normal, edges } = this
    // how much each edge should grow
    const growth = this.growth(ratios)
    // edges near a delay count more
    const weight = growth.map((s) => 1 + 4 * (s - 1))
    // what the equations should add up to
    const target = new Float64Array(COUNT * 2)
    // the biggest number in each row of the equations, used to speed things up
    const diagonal = new Float64Array(COUNT).fill(PULL)
    // the tiny pull back to the normal map
    for (let i = 0; i < COUNT * 2; i++) target[i] = PULL * normal[i]
    // go through the edges
    for (let e = 0; e < edges; e++) {
      const a = starts[e]
      const b = ends[e]
      // both ends feel this edge
      diagonal[a] += weight[e]
      diagonal[b] += weight[e]
      // for x and then for y
      for (let k = 0; k < 2; k++) {
        // the size and direction we want for this edge
        const want = weight[e] * growth[e] * (normal[b * 2 + k] - normal[a * 2 + k])
        target[b * 2 + k] += want
        target[a * 2 + k] -= want
      }
    }

    // works out the left side of the equations for some grid
    const apply = (input: Float64Array, output: Float64Array) => {
      // the tiny pull
      for (let i = 0; i < COUNT * 2; i++) output[i] = PULL * input[i]
      // every edge pulls on its two ends
      for (let e = 0; e < edges; e++) {
        const a = starts[e] * 2
        const b = ends[e] * 2
        const dx = weight[e] * (input[b] - input[a])
        const dy = weight[e] * (input[b + 1] - input[a + 1])
        output[b] += dx
        output[a] -= dx
        output[b + 1] += dy
        output[a + 1] -= dy
      }
    }

    // start from the guess
    const grid = Float64Array.from(guess)
    // how far off we are at each point
    const off = new Float64Array(COUNT * 2)
    // the direction to move in
    const step = new Float64Array(COUNT * 2)
    // what a move in that direction changes
    const change = new Float64Array(COUNT * 2)
    // measure how far off the guess is
    apply(grid, change)
    // how far off we are in total
    let total = 0
    for (let i = 0; i < COUNT * 2; i++) {
      off[i] = target[i] - change[i]
      step[i] = off[i] / diagonal[i >> 1]
      total += off[i] * step[i]
    }

    // improve it until it is within about half a metre, the limit of 1000 is only for safety
    for (let round = 0; round < 1000 && total > 1e-6; round++) {
      // see what this direction does
      apply(step, change)
      let bend = 0
      for (let i = 0; i < COUNT * 2; i++) bend += step[i] * change[i]
      // the best distance to move
      const distance = total / bend
      let next = 0
      for (let i = 0; i < COUNT * 2; i++) {
        // move
        grid[i] += distance * step[i]
        // update how far off we are
        off[i] -= distance * change[i]
        next += (off[i] * off[i]) / diagonal[i >> 1]
      }
      // pick the next direction, using some of the last one
      for (let i = 0; i < COUNT * 2; i++) {
        step[i] = off[i] / diagonal[i >> 1] + (next / total) * step[i]
      }
      total = next
    }
    return grid
  }

  // eases the delays back until no triangle gets too small
  // gives back the eased delays, so an animation can move toward them
  safe(ratios: ArrayLike<number>, guess: Grid = this.normal): { ratios: Float64Array; grid: Grid } {
    // start with the full effect
    let strength = 1
    let grid = guess
    for (;;) {
      // ease every delay by the same amount
      const eased = Float64Array.from(ratios, (ratio) => 1 + (ratio - 1) * strength)
      // try it, starting from the last try
      grid = this.swell(eased, grid)
      // stop when the map is fine
      if (smallestTriangle(grid) > SMALLEST) return { ratios: eased, grid }
      // otherwise ease it a bit more
      strength *= EASE
    }
  }
}
