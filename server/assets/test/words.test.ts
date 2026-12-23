/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * words.test.ts
 * Checks the words for arrivals, lines and the share picture
 */

import assert from "node:assert/strict"
import { test } from "node:test"
import { lineEnds, stationsInOrder } from "../js/city_map.ts"
import { demoFrom } from "../js/demo.ts"
import { addUpdate, arrivalsNow, nothingYet } from "../js/live_data.ts"
import type { LiveData, Update } from "../js/live_data.ts"
import { fileName, sayTime, wrap } from "../js/share.ts"
import { otherAlerts, sayArrival, sayLines, sayMinutes, sayOften, sayStation } from "../js/words.ts"
import { map } from "./random_delays.ts"

// any moment works
const NOW = 1_000_000_000
// the platform at Union for trains to Finch
const UNION = map.platforms.find(([, station, , toward]) => station === "Union" && toward === "Finch")?.[0] ?? ""

// what we know after one update with fresh arrivals, with changes on top
function known(changes: Partial<Update> = {}): LiveData {
  return addUpdate(
    nothingYet(),
    {
      ages: { subway_trips: 10, subway_alerts: 10, surface_vehicles: 10, surface_trips: 10 },
      old_after: 120,
      arrivals: { [UNION]: [0, 120, 300] },
      gaps: { [UNION]: 151 },
      lines: { "1": "running", "2": "running", "4": "running", "5": "no_data", "6": "closed" },
      ...changes,
    },
    NOW,
  )
}

// the direction toward Finch at Union
const toFinch = (data: LiveData, now = NOW) =>
  sayStation(map, data, "Union", now).find(({ title }) => title === "Line 1 toward Finch")

test("a station shows the next trains and how often they come", () => {
  assert.deepEqual(toFinch(known()), {
    title: "Line 1 toward Finch",
    trains: "Now, 2 min, 5 min",
    often: "Every 2.5 min now, normally 2.5 min",
  })
  // Union has two directions, and St George has two on each of its two lines
  assert.equal(sayStation(map, known(), "Union", NOW).length, 2)
  assert.equal(sayStation(map, known(), "St George", NOW).length, 4)
})

test("arrivals count down, and other updates do not start them over", () => {
  // a minute later the first train is gone and the others are closer
  assert.equal(toFinch(known(), NOW + 60_000)?.trains, "1 min, 4 min")
  // buses moved in between
  const { ages, old_after } = known()
  const later = addUpdate(known(), { ages, old_after, vehicles: [] }, NOW + 50_000)
  assert.deepEqual(arrivalsNow(later, UNION, NOW + 60_000), [60, 240])
})

test("no trains always comes with the right reason", () => {
  const none = { arrivals: {} }
  const ages = known().ages
  // nothing seen, old data, nothing yet, and closed are all different
  assert.equal(toFinch(known(none))?.trains, "No live arrivals")
  assert.equal(toFinch(known(), NOW + 240_000)?.trains, "Live arrivals stopped, the last ones are 4 minutes old")
  assert.equal(toFinch(known({ ages: { ...ages, subway_trips: null } }))?.trains, "Waiting for live arrivals")
  assert.equal(toFinch(known({ ...none, lines: { "1": "closed" } }))?.trains, "Closed right now")
  // the normal gap is still there
  assert.equal(toFinch(known(none))?.often, "Normally every 2.5 min")
})

test("says how often trains come with only the parts we know", () => {
  assert.equal(sayOften([60], 300), "Normally every 5 min")
  assert.equal(sayOften([60, 240], undefined), "Every 3 min now")
  assert.equal(sayOften([], undefined), "")
  // half minutes, and whole ones without .0
  assert.deepEqual([90, 119, 151].map(sayMinutes), ["1.5 min", "2 min", "2.5 min"])
  // a train that is just leaving is still now
  assert.deepEqual([-20, 29, 31, 90].map(sayArrival), ["Now", "Now", "1 min", "2 min"])
})

test("the list says how every line is doing and never mixes up the reasons", () => {
  const states = (data: LiveData, now = NOW) => sayLines(map, data, null, now).map((line) => line.state)
  assert.deepEqual(states(known()), [
    "Trains are running. Delays are not measured yet.",
    "Trains are running. Delays are not measured yet.",
    "Trains are running. Delays are not measured yet.",
    "No live arrivals, so we cannot tell how it is doing.",
    "Closed right now.",
  ])
  // when the news gets old we stop saying that trains are running
  assert.equal(states(known(), NOW + 240_000)[0], "No live arrivals, so we cannot tell how it is doing.")
  // before anything came in
  assert.equal(states(nothingYet())[0], "Waiting for live data.")
  // an alert about no service
  assert.equal(states(known({ lines: { "1": "no_service" } }))[0], "Some or all of this line has no service.")
  // the name has both ends
  assert.equal(sayLines(map, known(), null, NOW)[1].title, "Line 2, Kennedy to Kipling")
})

test("alerts go with their line, and the others are not lost", () => {
  const alert = (id: string, lines: string[]) => ({ id, effect: "other", text: `alert ${id}`, lines })
  const data = known({ alerts: [alert("a", ["5"]), alert("b", ["1", "2"]), alert("c", []), alert("d", ["501"])] })
  assert.deepEqual(
    sayLines(map, data, null, NOW).map((line) => line.alerts),
    [["alert b"], ["alert b"], [], ["alert a"], []],
  )
  assert.deepEqual(otherAlerts(map, data), ["alert c", "alert d"])
  // a demo never shows real alerts beside a made-up delay
  const demo = sayLines(map, data, demoFrom("?demo=line1"), NOW)
  assert.equal(demo[0].state, "Line 1 is 39 minutes slower than normal between Eglinton and Union.")
  assert.equal(demo[1].state, "On schedule.")
  assert.ok(demo.every((line) => line.alerts.length === 0))
})

test("stations are listed in the order trains visit them", () => {
  // both ends of the line
  assert.deepEqual(lineEnds(map, "4"), ["Don Mills", "Sheppard-Yonge"])
  assert.deepEqual(stationsInOrder(map, "4"), ["Don Mills", "Leslie", "Bessarion", "Bayview", "Sheppard-Yonge"])
  // Line 1 has all its stations once, with Union between its neighbours
  const line1 = stationsInOrder(map, "1")
  assert.equal(line1.length, 38)
  const union = line1.indexOf("Union")
  assert.deepEqual([line1[union - 1], line1[union + 1]].sort(), ["King", "St Andrew"])
  // a line we do not have
  assert.deepEqual(stationsInOrder(map, "9"), [])
})

test("the picture says the time in Toronto", () => {
  // 12:12 in London is 7:12 here
  const time = new Date("2026-12-23T12:12:00Z")
  assert.equal(sayTime(time), "Wednesday, December 23 at 7:12 a.m.")
  assert.equal(fileName(time), "slowronto-2026-12-23-0712.png")
})

test("a long sentence is cut into lines that fit", () => {
  // every letter is 1 wide
  const measure = (words: string) => words.length
  assert.deepEqual(wrap("Line 1 is slower than normal", 12, measure), ["Line 1 is", "slower than", "normal"])
  // a word that is too long gets its own line
  assert.deepEqual(wrap("a reallylongword b", 5, measure), ["a", "reallylongword", "b"])
})
