/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * city.test.ts
 * Checks the station map, the streets, the demo delay and the stretching name
 */

import assert from "node:assert/strict"
import { test } from "node:test"
import { lengthOf } from "../js/bar.ts"
import { piecesBetween, toGrid, toTracks, trackSlowness, turned, vehicleToGrid } from "../js/city_map.ts"
import { CITY, LAKE } from "../js/city_outline.ts"
import { demoFrom } from "../js/demo.ts"
import type { Delay } from "../js/live_data.ts"
import { STREETS } from "../js/streets.ts"
import { LETTERS, WIDE_O } from "../js/letters.ts"
import { COLUMNS, moved, ROWS, Warp } from "../js/warp.ts"
import { extraFor, heightOf, layoutName, outlineO } from "../js/wordmark.ts"
import { sayDelay } from "../js/words.ts"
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

test("on the screen Yonge goes up, Bloor goes across and nothing is a mirror image", () => {
  // where a station is drawn on a normal day, in km
  const at = (name: string) => {
    const station = map.stations.find((one) => one.name === name)
    assert.ok(station)
    return turned(toGrid(station.lat, station.lon))
  }
  // from Bloor to Eglinton the subway runs under or beside Yonge
  const [south, north] = [at("Bloor-Yonge"), at("Eglinton")]
  assert.ok(south.y - north.y > 3 && Math.abs(south.x - north.x) < 0.4)
  // and between these two it runs beside Bloor
  const [west, east] = [at("Jane"), at("Bloor-Yonge")]
  assert.ok(east.x - west.x > 7 && Math.abs(east.y - west.y) < 0.8)
  // turning does not change how far apart things are
  const [a, b] = ["Finch", "Union"].map((name) => map.stations.find((one) => one.name === name)!).map(({ lat, lon }) => toGrid(lat, lon))
  const far = Math.hypot(at("Finch").x - at("Union").x, at("Finch").y - at("Union").y)
  assert.ok(Math.abs(far - Math.hypot(a.x - b.x, a.y - b.y)) < 1e-9)
})

test("the short numbers of a bus are the same place as its degrees", () => {
  assert.deepEqual(vehicleToGrid(["4401", 6512, 6077]), toGrid(43.6512, -79.3923))
  // west of -80 and south of 43 still works
  assert.ok(vehicleToGrid(["1", -10, -10]).x < vehicleToGrid(["1", 0, 0]).x)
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

test("the name gets up to 8 more o's", () => {
  // normal, faster than normal, a bit slow, twice as slow and much worse
  assert.deepEqual([1, 0.5, 1.25, 2, 5].map(extraFor), [0, 0, 2, 8, 8])
})

// the words on one line of the name, and how long that line is
const lineOf = (letters: ReturnType<typeof layoutName>, line: number) => {
  const own = letters.filter((letter) => letter.line === line)
  return { text: own.map(({ text }) => text).join(""), long: Math.max(0, ...own.map(({ x, room }) => x + room)) }
}

test("the name keeps its size on a wide screen and only its o's get wider", () => {
  const calm = layoutName(0, 2000, 80)
  assert.deepEqual(lineOf(calm, 0).text, "Slowronto")
  assert.ok(calm.every(({ wide }) => wide === 0))
  const worst = layoutName(8, 2000, 80)
  assert.equal(lineOf(worst, 0).text, "Slooooooooowronto")
  // every letter is as big as before, and the o in the middle is the widest
  assert.ok(worst.every(({ text, size }) => text === "S" || size === 80))
  assert.equal(Math.max(...worst.map(({ room }) => room)), worst[6].room)
  assert.ok(worst[6].wide === 1 && worst[2].wide < worst[3].wide && Math.abs(worst[2].wide - worst[10].wide) < 1e-6)
  // only the 9 o's in the middle swell, the two in "wronto" never change
  assert.deepEqual(worst.flatMap(({ swells }, i) => (swells ? [i] : [])), [2, 3, 4, 5, 6, 7, 8, 9, 10])
  assert.ok(worst.every(({ swells, wide }) => swells || wide === 0))
})

test("the name always fits, and a long one takes two lines on a phone", () => {
  // small phone, phone, tablet and laptop, with any number of o's because a new one grows slowly
  for (const [room, normal] of [[280, 44], [335, 52], [704, 86], [1372, 86]]) {
    for (let extra = 0; extra <= 8; extra += 0.1) {
      const letters = layoutName(extra, room, normal)
      const [first, second] = [lineOf(letters, 0), lineOf(letters, 1)]
      assert.ok(first.long <= room + 1e-6 && second.long <= room + 1e-6, `${room} ${extra}`)
      // it never gets so small that it is not the first thing you see
      assert.ok(letters[1].size > normal * 0.7, `${room} ${extra}`)
      // the second line starts with an o, and the letters touch and never overlap
      assert.ok(second.text === "" || /^o+wronto$/.test(second.text), second.text)
      for (const [i, letter] of letters.entries()) {
        const last = letters[i - 1]
        const start = last && last.line === letter.line ? last.x + last.room : 0
        assert.ok(Math.abs(letter.x - start) < 1e-6)
      }
    }
  }
  assert.equal(lineOf(layoutName(0, 335, 52), 1).text, "")
  assert.notEqual(lineOf(layoutName(8, 335, 52), 1).text, "")
  // two lines need more height
  assert.ok(heightOf(layoutName(8, 335, 52), 52) > heightOf(layoutName(0, 335, 52), 52) * 1.5)
})

test("an o can be any width between normal and the widest", () => {
  const numbers = (shape: string) => shape.split(" ").filter((part) => !/[A-Z]/.test(part)).map(Number)
  // both ends are the ones from the font, with the same steps
  assert.equal(outlineO(0), LETTERS.o.shape)
  assert.equal(outlineO(1), WIDE_O.shape)
  assert.equal(LETTERS.o.shape.replace(/[-\d]+/g, ""), WIDE_O.shape.replace(/[-\d]+/g, ""))
  // halfway is halfway
  const [normal, half, wide] = [0, 0.5, 1].map((share) => numbers(outlineO(share)))
  assert.ok(half.every((number, i) => number === (normal[i] + wide[i]) / 2))
})

test("every street is near the city and has no repeated corners", () => {
  for (const [north, east, ...steps] of STREETS) {
    assert.ok(north > 5700 && north < 8700 && east > 3500 && east < 9100)
    for (let i = 0; i < steps.length; i += 2) assert.ok(steps[i] !== 0 || steps[i + 1] !== 0)
  }
})

test("a slower line gets a longer bar, up to a limit", () => {
  assert.deepEqual([1, 1.2, 2, 3, 5].map((slowness) => lengthOf("slow", slowness)), [1, 1.2, 2, 3, 3])
  assert.equal(lengthOf("stopped", 5), 3)
  // a line that is fine, closed or unknown never looks slow
  for (const look of ["fine", "closed", "unknown"] as const) assert.equal(lengthOf(look, 5), 1)
})

test("a live delay swells the city where it is, and nowhere when there is none", () => {
  const delay: Delay = { kind: "slow", line: "1", from: "Union", to: "Bloor-Yonge", slowness: 2.4, minutes: 14 }
  // how far apart two stations are drawn
  const warp = new Warp(toTracks(map))
  const drawn = (delays: Delay[], from: string, to: string) => {
    const { grid } = warp.safe(trackSlowness(map, delays))
    const [a, b] = [from, to].map((name) => {
      const station = map.stations.find((one) => one.name === name)
      assert.ok(station)
      const { x, y } = toGrid(station.lat, station.lon)
      return moved(grid, x, y)
    })
    return Math.hypot(a.x - b.x, a.y - b.y)
  }
  const normal = drawn([], "Union", "Bloor-Yonge")
  // it is clearly longer, but never as long as the real delay, that is why the minutes are written next to it
  const slow = drawn([delay], "Union", "Bloor-Yonge")
  assert.ok(slow > normal * 1.3 && slow < normal * 2.4, `${slow / normal}`)
  // the far end of the city hardly moves
  assert.ok(Math.abs(drawn([delay], "Kipling", "Islington") / drawn([], "Kipling", "Islington") - 1) < 0.1)
  // no trains at all is the most the map can do
  assert.ok(drawn([{ ...delay, kind: "no_service", slowness: 5 }], "Union", "Bloor-Yonge") > slow)
})

test("two delays on the same track do not add up", () => {
  const north: Delay = { kind: "slow", line: "1", from: "Union", to: "Bloor-Yonge", slowness: 2.4, minutes: 14 }
  // the other direction is less slow and goes one station further
  const south: Delay = { ...north, from: "Rosedale", to: "Union", slowness: 2, minutes: 11 }
  const slowness = trackSlowness(map, [south, north])
  assert.ok(piecesBetween(map, "1", "Union", "Bloor-Yonge").every((piece) => slowness[piece] === 2.4))
  assert.deepEqual(piecesBetween(map, "1", "Bloor-Yonge", "Rosedale").map((piece) => slowness[piece]), [2])
  // everything else is normal, also with a station that is not on the map
  assert.equal(slowness.filter((one) => one > 1).length, 7)
  assert.ok(trackSlowness(map, [{ ...north, to: "Somewhere" }]).every((one) => one === 1))
})
