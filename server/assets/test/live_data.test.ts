/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * live_data.test.ts
 * Checks how the browser keeps data up to date and says how old it is
 */

import assert from "node:assert/strict"
import { test } from "node:test"
import { addUpdate, ageNow, delaysNow, nothingYet, sayAge, sayFeed, vehiclesNow, worstLine } from "../js/live_data.ts"
import type { Delay, Subway } from "../js/live_data.ts"
import { wordmark } from "../js/wordmark.ts"

// ages like the server sends them
const ages = { subway_trips: 10, subway_alerts: 5, surface_vehicles: null }
// one alert
const alert = { id: "1", effect: "no_service", text: "No trains", lines: ["1"] }
// nothing about the subway, with changes on top
const subway = (changes: Partial<Subway> = {}): Subway => ({
  arrivals: {},
  gaps: {},
  lines: {},
  delays: [],
  smallest_delay: 10,
  slowness: {},
  trips: {},
  schedule: 1,
  guessing: false,
  ...changes,
})

test("an update only changes the parts it has", () => {
  // the first update has everything
  const first = addUpdate(nothingYet(), { ages, old_after: 120, alerts: [alert], vehicles: [["4401", 6000, 6000]] }, 0)
  // the second one only has ages
  const second = addUpdate(first, { ages: { ...ages, subway_trips: 0 }, old_after: 120 }, 1000)
  // the alert and the vehicle are still there
  assert.deepEqual(second.alerts, [alert])
  assert.equal(second.vehicles.length, 1)
  // the age changed
  assert.equal(second.ages.subway_trips, 0)
})

test("an empty alert list clears the old alert", () => {
  // there was an alert
  const before = addUpdate(nothingYet(), { ages, old_after: 120, alerts: [alert] }, 0)
  // now there is none
  const after = addUpdate(before, { ages, old_after: 120, alerts: [] }, 1000)
  // it has to go away
  assert.deepEqual(after.alerts, [])
})

test("ages keep growing when nothing comes in", () => {
  // an update came at time 50 seconds
  const data = addUpdate(nothingYet(), { ages, old_after: 120 }, 50_000)
  // 10 seconds old then, so 25 seconds old after 15 more
  assert.equal(ageNow(data, "subway_trips", 65_000), 25)
  // a clock that jumps back does not make it younger
  assert.equal(ageNow(data, "subway_trips", 1_000), 10)
  // a feed we never got has no age
  assert.equal(ageNow(data, "surface_vehicles", 65_000), null)
})

test("a feed changes from live to not updating after 2 minutes", () => {
  // an update came at time zero
  const data = addUpdate(nothingYet(), { ages, old_after: 120 }, 0)
  // 120 seconds old is still live
  assert.equal(sayFeed(data, "subway_trips", 110_000), "live, 2 minutes old")
  // one more second and it is not
  assert.equal(sayFeed(data, "subway_trips", 111_000), "not updating, 2 minutes old")
  // no data is its own thing
  assert.equal(sayFeed(data, "surface_vehicles", 0), "no data yet")
})

test("ages are in plain words", () => {
  // seconds, one second, one minute and more
  assert.deepEqual([0, 1, 59, 60, 119, 600].map(sayAge), [
    "0 seconds old",
    "1 second old",
    "59 seconds old",
    "1 minute old",
    "1 minute old",
    "10 minutes old",
  ])
})

test("delays only count while the feed they come from is live", () => {
  // slow comes from the trains and no service comes from the alerts
  const slow: Delay = { kind: "slow", line: "1", from: "Union", to: "Bloor-Yonge", slowness: 2.4, minutes: 14 }
  const none: Delay = { kind: "no_service", line: "2", from: "Kipling", to: "Jane", slowness: 5, minutes: null }
  const about = { ages: { ...ages, subway_trips: 60 }, old_after: 120 }
  const slowness = { "1": 1.2, "2": 1.8, "4": 3 }
  const data = addUpdate(nothingYet(), { ...about, subway: subway({ delays: [none, slow], slowness }) }, 0)
  assert.deepEqual(delaysNow(data, 0), [none, slow])
  // the slowest line that has a delay, line 4 has none so its number is not used
  assert.equal(worstLine(data, 0), 1.8)
  // the trains are too old after another minute, and the alerts a minute later
  assert.deepEqual(delaysNow(data, 61_000), [none])
  assert.deepEqual(delaysNow(data, 116_000), [])
  assert.equal(worstLine(data, 116_000), 1)
  // nothing at all, and an empty list takes the delay away
  assert.equal(worstLine(nothingYet(), 0), 1)
  assert.deepEqual(delaysNow(addUpdate(data, { ...about, subway: subway() }, 1000), 1000), [])
})

test("old places of buses are not shown", () => {
  const vehicles: [string, number, number][] = [["4401", 6000, 6000]]
  const data = addUpdate(nothingYet(), { ages: { ...ages, surface_vehicles: 20 }, old_after: 120, vehicles }, 0)
  // the same list while it is live, so the map can see that nothing changed
  assert.equal(vehiclesNow(data, 100_000), data.vehicles)
  // too old, and the empty list is always the same one too
  assert.deepEqual(vehiclesNow(data, 101_000), [])
  assert.equal(vehiclesNow(data, 101_000), vehiclesNow(data, 102_000))
})

test("the name stretches for how slow the whole line is", () => {
  const slow: Delay = { kind: "slow", line: "1", from: "Union", to: "Bloor-Yonge", slowness: 2.4, minutes: 14 }
  const name = (slowness: number) => {
    const update = { ages, old_after: 120, subway: subway({ delays: [slow], slowness: { "1": slowness } }) }
    return wordmark(worstLine(addUpdate(nothingYet(), update, 0), 0))
  }
  // 14 minutes on a line of 70, half as long again, and twice as long
  assert.deepEqual([1.2, 1.5, 2].map(name), ["Slooowronto", "Slooooowronto", "Slooooooooowronto"])
})
