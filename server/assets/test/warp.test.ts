/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * warp.test.ts
 * Checks that the map swells the right way and never folds, on the real station layout
 */

import assert from "node:assert/strict"
import { test } from "node:test"
import { piecesBetween, toTracks } from "../js/city_map.ts"
import { distanceToTrack, moved, normalGrid, SMALLEST, smallestTriangle, Warp } from "../js/warp.ts"
import { dice, map, randomDelays } from "./random_delays.ts"

// the warp for them
const warp = new Warp(toTracks(map))
// no delays anywhere
const calm = () => new Float64Array(map.tracks.length).fill(1)

test("the worst delay everywhere does not fold the map", () => {
  // every piece of track is 5 times slower
  const { grid } = warp.safe(calm().fill(5))
  assert.ok(smallestTriangle(grid) > SMALLEST)
})

test("no delays leave the map exactly as it was", () => {
  const { grid } = warp.safe(calm())
  // every point is where it started
  normalGrid().forEach((value, i) => assert.ok(Math.abs(value - grid[i]) < 1e-6))
})

test("a delay makes its own area bigger and the lines longer", () => {
  // Eglinton to Union takes 3 times as long, like the first test picture
  const pieces = piecesBetween(map, "1", "Eglinton", "Union")
  assert.equal(pieces.length, 11)
  const delays = calm()
  for (const piece of pieces) delays[piece] = 3
  const { grid } = warp.safe(delays)
  const tracks = toTracks(map)
  // how much longer a piece of track is drawn
  const stretch = (index: number) => {
    const { from, to } = tracks[index]
    const a = moved(grid, from.x, from.y)
    const b = moved(grid, to.x, to.y)
    return Math.hypot(b.x - a.x, b.y - a.y) / Math.hypot(to.x - from.x, to.y - from.y)
  }
  // the slow part is clearly longer, but less than the real 3 times
  const slow = pieces.map(stretch)
  assert.ok(Math.min(...slow) > 1.3 && Math.max(...slow) < 3, `stretched ${slow.map((s) => s.toFixed(2))}`)
  // a part of Line 6 far away stays about the same
  const [far] = piecesBetween(map, "6", "Humber College", "Westmore")
  assert.ok(Math.abs(stretch(far) - 1) < 0.15, `far away stretched ${stretch(far)}`)
})

test("starting from the last frame gives the same answer as starting fresh", () => {
  const random = dice(7)
  const first = warp.swell(randomDelays(random, map.tracks.length))
  const delays = randomDelays(random, map.tracks.length)
  const fresh = warp.swell(delays)
  const warm = warp.swell(delays, first)
  // less than 5 metres apart everywhere
  fresh.forEach((value, i) => assert.ok(Math.abs(value - warm[i]) < 0.005))
})

test("the distance to a track stops at its ends", () => {
  const track = { from: { x: 0, y: 0 }, to: { x: 10, y: 0 } }
  // beside it, past its end, and a track with no length
  assert.equal(distanceToTrack(5, 3, track), 3)
  assert.equal(distanceToTrack(13, 4, track), 5)
  assert.equal(distanceToTrack(3, 4, { from: track.from, to: track.from }), 5)
})

test("places outside the grid move with its edge", () => {
  const grid = normalGrid()
  // push the top left corner by 1 km
  grid[0] -= 1
  assert.deepEqual(moved(grid, -5, 0), { x: -6, y: 0 })
  // the middle of the map did not move
  assert.deepEqual(moved(grid, 20.5, 10.25), { x: 20.5, y: 10.25 })
})
