/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * live_data.test.ts
 * Checks how the browser keeps data up to date and says how old it is
 */

import assert from "node:assert/strict"
import { test } from "node:test"
import { addUpdate, ageNow, nothingYet, sayAge, sayFeed } from "../js/live_data.ts"

// ages like the server sends them
const ages = { subway_trips: 10, subway_alerts: 5, surface_vehicles: 40, surface_trips: null }
// one alert
const alert = { id: "1", effect: "no_service", text: "No trains", lines: ["1"] }

test("an update only changes the parts it has", () => {
  // the first update has everything
  const first = addUpdate(nothingYet(), { ages, old_after: 120, alerts: [alert], vehicles: [["4401", "501", 43.6, -79.4]] }, 0)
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
  assert.equal(ageNow(data, "surface_trips", 65_000), null)
})

test("a feed changes from live to not updating after 2 minutes", () => {
  // an update came at time zero
  const data = addUpdate(nothingYet(), { ages, old_after: 120 }, 0)
  // 120 seconds old is still live
  assert.equal(sayFeed(data, "subway_trips", 110_000), "live, 2 minutes old")
  // one more second and it is not
  assert.equal(sayFeed(data, "subway_trips", 111_000), "not updating, 2 minutes old")
  // no data is its own thing
  assert.equal(sayFeed(data, "surface_trips", 0), "no data yet")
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
