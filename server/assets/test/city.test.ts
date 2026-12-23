/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * city.test.ts
 * Checks the station map, the demo delay and the stretching name
 */

import assert from "node:assert/strict"
import { test } from "node:test"
import { piecesBetween, toGrid, toTracks } from "../js/city_map.ts"
import { CITY, LAKE } from "../js/city_outline.ts"
import { demoFrom, sayDelay } from "../js/demo.ts"
import { COLUMNS, ROWS } from "../js/warp.ts"
import { wordmark } from "../js/wordmark.ts"
import { map } from "./random_delays.ts"

test("every station is inside the city outline", () => {
  for (const station of map.stations) {
    // count how many times a line going east crosses the outline, odd means inside
    let inside = false
    const ring = CITY[0]
    for (let i = 0, j = ring.length - 2; i < ring.length; j = i, i += 2) {
      const [latA, lonA, latB, lonB] = [ring[i], ring[i + 1], ring[j], ring[j + 1]]
      const crosses = latA > station.lat !== latB > station.lat
      if (crosses && station.lon < ((lonB - lonA) * (station.lat - latA)) / (latB - latA) + lonA) inside = !inside
    }
    // Line 1 goes past the city limit to Vaughan, so those two are outside
    const vaughan = ["Highway 407", "Vaughan Metropolitan Centre"].includes(station.name)
    assert.equal(inside, !vaughan, station.name)
  }
})

test("the whole city fits on the grid, with the islands in the lake", () => {
  for (let i = 0; i < CITY[0].length; i += 2) {
    const { x, y } = toGrid(CITY[0][i], CITY[0][i + 1])
    assert.ok(x > 0 && x < COLUMNS - 1 && y > 0 && y < ROWS - 1)
  }
  // the first ring is the shore and the others are islands
  assert.ok(LAKE.length > 1)
})

test("one degree north is about 111 km and east is shorter", () => {
  const start = toGrid(43.7, -79.4)
  assert.ok(Math.abs(start.y - toGrid(43.8, -79.4).y - 11.1) < 0.1)
  assert.ok(Math.abs(toGrid(43.7, -79.3).x - start.x - 8.05) < 0.1)
})

test("finds the way between two stations on a line", () => {
  // the names along the way
  const names = (line: string, from: string, to: string) =>
    piecesBetween(map, line, from, to).map((i) => map.tracks[i].slice(1).join(" "))
  assert.deepEqual(names("4", "Sheppard-Yonge", "Bayview"), ["Bayview Sheppard-Yonge"])
  // it works in both directions
  assert.deepEqual(names("1", "Union", "Eglinton").toSorted(), names("1", "Eglinton", "Union").toSorted())
  // there is no way to a station on another line, or to a made-up one
  assert.deepEqual(piecesBetween(map, "4", "Don Mills", "Kipling"), [])
  assert.deepEqual(piecesBetween(map, "1", "Union", "Narnia"), [])
})

test("a track with a missing station is a clear error", () => {
  assert.throws(() => toTracks({ stations: [], tracks: [["1", "King", "Union"]], platforms: [] }), /no station called King/)
})

test("the demo uses real stations and a plain sentence", () => {
  const demo = demoFrom("?demo=line1")
  assert.ok(demo)
  // it covers real tracks
  assert.ok(piecesBetween(map, demo[0].line, demo[0].from, demo[0].to).length > 0)
  assert.equal(sayDelay(demo[0]), "Line 1 is 39 minutes slower than normal between Eglinton and Union.")
  // one minute has no s
  assert.match(sayDelay({ ...demo[0], minutes: 1 }), /1 minute slower/)
  // anything else is the real map, even names that every object has
  for (const search of ["", "?demo=", "?demo=line9", "?demo=toString"]) assert.equal(demoFrom(search), null)
})

test("the name stretches from 1 o to 9", () => {
  // normal, faster than normal, a bit slow, twice as slow and much worse
  assert.deepEqual([1, 0.5, 1.25, 2, 5].map(wordmark), [
    "Slowronto",
    "Slowronto",
    "Slooowronto",
    "Slooooooooowronto",
    "Slooooooooowronto",
  ])
})
