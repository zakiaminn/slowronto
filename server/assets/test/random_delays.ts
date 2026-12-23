/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * random_delays.ts
 * The real station layout and made-up delays for the warp tests
 */

import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { toTracks } from "../js/city_map.ts"
import type { CityMap } from "../js/city_map.ts"
import { normalGrid, SMALLEST, smallestTriangle, Warp } from "../js/warp.ts"

// the real stations and tracks, saved from our own server
export const map: CityMap = JSON.parse(readFileSync(new URL("./fixtures/city_map.json", import.meta.url), "utf8"))

// random numbers that are the same every time, so a failure can be repeated
export function dice(seed: number): () => number {
  return () => {
    // a small well known recipe called mulberry32
    seed = (seed + 0x6d2b79f5) | 0
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed)
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
}

// makes random delays: up to 6 stretches of a line, each between 1 and 5 times slower
export function randomDelays(random: () => number, tracks: number): Float64Array {
  const ratios = new Float64Array(tracks).fill(1)
  const stretches = 1 + Math.floor(random() * 6)
  for (let i = 0; i < stretches; i++) {
    // where it starts, how long it is and how bad it is
    const start = Math.floor(random() * ratios.length)
    const length = 1 + Math.floor(random() * 15)
    const ratio = 1 + random() * 4
    // the tracks are sorted by name, so this also makes scattered delays
    for (let t = start; t < Math.min(start + length, ratios.length); t++) ratios[t] = Math.max(ratios[t], ratio)
  }
  return ratios
}

// tries many random delays in a row and fails if any of them folds the map
export function checkFolds(seed: number, count: number): void {
  const random = dice(seed)
  const warp = new Warp(toTracks(map))
  // start each one from the last one, like the real map does
  let grid = normalGrid()
  let last: Float64Array = new Float64Array(map.tracks.length).fill(1)
  for (let i = 0; i < count; i++) {
    const result = warp.safe(randomDelays(random, map.tracks.length), grid)
    // no triangle is too small, and a folded one would be below zero
    assert.ok(smallestTriangle(result.grid) > SMALLEST, `seed ${seed}, delay ${i} made a triangle too small`)
    // half way through the animation must be fine too
    const middle = result.ratios.map((ratio, t) => (ratio + last[t]) / 2)
    assert.ok(smallestTriangle(warp.swell(middle, grid)) > 0, `seed ${seed}, delay ${i} folded half way`)
    grid = result.grid
    last = result.ratios
  }
}
