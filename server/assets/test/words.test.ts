/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * words.test.ts
 * Checks the words for arrivals, delays, lines and the share picture
 */

import assert from "node:assert/strict"
import { test } from "node:test"
import { lineEnds, stationsInOrder } from "../js/city_map.ts"
import { demoFrom } from "../js/demo.ts"
import { addUpdate, arrivalsNow, nothingYet } from "../js/live_data.ts"
import type { Delay, LiveData, Subway, Update } from "../js/live_data.ts"
import { balance, fileName, sayTime, wrap } from "../js/share.ts"
import {
  otherAlerts,
  sayArrival,
  sayFresh,
  sayHeadline,
  sayLines,
  sayMinutes,
  sayOften,
  sayStation,
  sayTrip,
  sayVehicles,
} from "../js/words.ts"
import { map } from "./random_delays.ts"

// any moment works
const NOW = 1_000_000_000
// the platform at Union for trains to Finch
const UNION = map.platforms.find(([, station, , toward]) => station === "Union" && toward === "Finch")?.[0] ?? ""

// what we know after one update with fresh arrivals, with changes on top
function known({ ages, old_after, alerts, vehicles, ...changes }: Partial<Omit<Update, "subway"> & Subway> = {}): LiveData {
  // everything about the subway
  const subway: Subway = {
    arrivals: { [UNION]: [0, 120, 300] },
    gaps: { [UNION]: 151 },
    lines: { "1": "normal", "2": "normal", "4": "running", "5": "no_data", "6": "closed" },
    delays: [],
    smallest_delay: 10,
    slowness: {},
    trips: { [UNION]: ["Bloor-Yonge", 612, 1440] },
    schedule: 1,
    guessing: false,
    ...changes,
  }
  return addUpdate(
    nothingYet(),
    {
      ages: ages ?? { subway_trips: 10, subway_alerts: 10, surface_vehicles: 10 },
      old_after: old_after ?? 120,
      alerts: alerts ?? [],
      vehicles: vehicles ?? [],
      subway,
      subway_age: 0,
    },
    NOW,
  )
}

// a slow part and a part with no trains
const SLOW: Delay = { kind: "slow", line: "1", from: "Eglinton", to: "Union", slowness: 1.7, minutes: 14 }
const NONE: Delay = { kind: "no_service", line: "2", from: "Jane", to: "Kipling", slowness: 5, minutes: null }

// the direction toward Finch at Union
const toFinch = (data: LiveData, now = NOW) =>
  sayStation(map, data, "Union", now).find(({ title }) => title === "Line 1 toward Finch")

test("a station shows the next trains, how often they come and how long a trip takes", () => {
  assert.deepEqual(toFinch(known()), {
    line: "1",
    title: "Line 1 toward Finch",
    trains: "Now, 2 min, 5 min",
    why: "",
    often: "Every 2.5 min now, normally 2.5 min",
    trip: "24 min to Bloor-Yonge with the wait, normally 10 min",
  })
  // Union has two directions, and St George has two on each of its two lines
  const trains = (station: string) => Object.fromEntries(map.platforms.filter(([, name]) => name === station).map(([id], i) => [id, [60 * (i + 1)]]))
  assert.equal(sayStation(map, known({ arrivals: trains("Union") }), "Union", NOW).length, 2)
  assert.equal(sayStation(map, known({ arrivals: trains("St George") }), "St George", NOW).length, 4)
})

test("arrivals count down, and other updates do not start them over", () => {
  // a minute later the first train is gone and the others are closer
  assert.equal(toFinch(known(), NOW + 60_000)?.trains, "1 min, 4 min")
  // buses moved in between
  const { ages, old_after } = known()
  const later = addUpdate(known(), { ages, old_after, vehicles: [] }, NOW + 50_000)
  assert.deepEqual(arrivalsNow(later, UNION, NOW + 60_000), [60, 240])
})

test("arrivals that the server worked out a while ago are closer than they were", () => {
  // the server made the message once and keeps it, and we join 60 seconds later
  const { arrivals, gaps, lines, delays, smallest_delay, slowness, trips, schedule, guessing, ages, old_after } = known()
  const subway = { arrivals, gaps, lines, delays, smallest_delay, slowness, trips, schedule, guessing }
  const data = addUpdate(nothingYet(), { ages, old_after, subway, subway_age: 60 }, NOW)
  assert.deepEqual(arrivalsNow(data, UNION, NOW), [60, 240])
})

test("a phone that slept does not keep saying that the subway is closed", () => {
  // the last we heard is from the night, and trains start again while the phone sleeps
  const night = known({ arrivals: {}, lines: { "1": "closed", "2": "closed" } })
  // the server says something every 30 seconds, so this is still true a bit later
  assert.equal(sayHeadline(night, NOW + 60_000), "The subway is closed right now.")
  // 5 hours later there is no connection, so we do not know any more
  const morning = NOW + 5 * 3_600_000
  assert.doesNotMatch(sayHeadline(night, morning), /closed/)
  assert.doesNotMatch(sayLines(map, night, null, morning)[0].state, /Closed/)
  assert.doesNotMatch(toFinch(night, morning)?.trains ?? "", /Closed/)
  // but the server can tell us it is closed when the arrivals themselves are old
  const old = known({ lines: { "1": "closed" }, ages: { ...night.ages, subway_trips: 9000 } })
  assert.equal(sayHeadline(old, NOW), "The subway is closed right now.")
  // and when it started at night, because then no train was ever seen
  const started = known({ arrivals: {}, lines: { "1": "closed", "2": "closed" }, ages: { ...night.ages, subway_trips: null } })
  assert.equal(sayHeadline(started, NOW), "The subway is closed right now.")
})

test("buses are only counted while we know where they are", () => {
  const data = known({ vehicles: [["4401", 6000, 6000], ["4402", 6000, 6000]] })
  assert.equal(sayVehicles(data, NOW), "2")
  // the places are too old now, and before anything came in
  assert.equal(sayVehicles(data, NOW + 120_000), "")
  assert.equal(sayVehicles(nothingYet(), NOW), "")
})

test("one sentence says how old the data is, and names what is old", () => {
  const say = (ages: Partial<LiveData["ages"]>, connected = true, now = NOW) =>
    sayFresh(known({ ages: { subway_trips: 10, subway_alerts: 5, surface_vehicles: 20, ...ages } }), connected, now).join("")
  // all is well, and the oldest one counts
  assert.equal(say({}), "Live from the TTC, 20 seconds old.")
  assert.equal(say({}, true, NOW + 15_000), "Live from the TTC, 35 seconds old.")
  // one, two and all three stopped
  assert.equal(say({ subway_alerts: 300 }), "Subway alerts are not coming in, the last ones are 5 minutes old.")
  assert.equal(say({ subway_trips: 240, surface_vehicles: 300 }), "Subway arrivals and bus and streetcar locations are not coming in, the last ones are 5 minutes old.")
  assert.match(say({}, true, NOW + 300_000), /^Subway arrivals, subway alerts and bus and streetcar locations are not/)
  // one that never came has no age
  assert.equal(say({ subway_alerts: null }), "Subway alerts are not coming in.")
  // no connection, and nothing at all yet
  assert.equal(say({}, false), "Not connected, trying again, the last data is 20 seconds old.")
  assert.equal(sayFresh(nothingYet(), true, NOW).join(""), "Waiting for live data.")
  assert.equal(sayFresh(nothingYet(), false, NOW).join(""), "Connecting.")
})

test("no trains always comes with the right reason", () => {
  const none = { arrivals: {} }
  const ages = known().ages
  // nothing seen, old data, nothing yet, and closed are all different
  assert.equal(toFinch(known(none))?.why, "No live arrivals")
  assert.equal(toFinch(known(), NOW + 240_000)?.why, "Live arrivals stopped, the last ones are 4 minutes old")
  assert.equal(toFinch(known({ ages: { ...ages, subway_trips: null } }))?.why, "Waiting for live arrivals")
  // a closed station says it once, without the normal times
  assert.deepEqual(sayStation(map, known({ ...none, lines: { "1": "closed" } }), "Union", NOW), [
    { line: "1", title: "", trains: "", why: "Closed right now", often: "", trip: "" },
  ])
  // the normal gap is still there
  assert.equal(toFinch(known(none))?.often, "Normally every 2.5 min")
  // and the normal trip, but not the one from 4 minutes ago
  assert.equal(toFinch(known(), NOW + 240_000)?.trip, "Normally 10 min to Bloor-Yonge with the wait")
})

test("a station in a part with no service says so, and only there", () => {
  // both directions of Line 2 between Jane and Kipling
  const back = { ...NONE, from: "Kipling", to: "Jane" }
  const say = (station: string, delays: Delay[], arrivals = {}) =>
    sayStation(map, known({ delays, arrivals, gaps: {}, trips: {} }), station, NOW).map(({ title, why }) => `${title}: ${why}`)
  // in the middle there is nothing both ways, so it is said once
  assert.deepEqual(say("Royal York", [NONE, back]), [": No service between Jane and Kipling"])
  // trains still leave from the end of the part in the other direction
  assert.deepEqual(say("Jane", [NONE, back]), ["Line 2 toward Kennedy: No live arrivals", "Line 2 toward Kipling: No service between Jane and Kipling"])
  // one way only
  assert.deepEqual(say("Royal York", [NONE]), ["Line 2 toward Kennedy: No live arrivals", "Line 2 toward Kipling: No service between Jane and Kipling"])
  // somewhere else on the line, and on another line
  assert.deepEqual(say("Pape", [NONE, back]), [": No live arrivals"])
  assert.deepEqual(say("Eglinton", [NONE, back]), [": No live arrivals"])
  // a train that comes anyway is more important
  const id = map.platforms.find(([, name, , toward]) => name === "Royal York" && toward === "Kipling")?.[0] ?? ""
  assert.deepEqual(say("Royal York", [NONE, back], { [id]: [60] }), ["Line 2 toward Kipling: ", "Line 2 toward Kennedy: No service between Jane and Kipling"])
})

test("the parts of a station with trains come first, and a line without any is said once", () => {
  const finch = map.platforms.find(([, name, , toward]) => name === "Eglinton" && toward === "Finch")?.[0] ?? ""
  const data = known({ arrivals: { [finch]: [60, 180] }, gaps: {}, trips: {} })
  assert.deepEqual(
    sayStation(map, data, "Eglinton", NOW).map(({ title, trains, why }) => [title, trains || why]),
    [["Line 1 toward Finch", "1 min, 3 min"], ["Line 1 toward Vaughan Metropolitan Centre", "No live arrivals"], ["Line 5", "No live arrivals"]],
  )
})

test("a trip only says the parts we know", () => {
  // not measured yet, and no trains planned from here
  assert.equal(sayTrip(["Bloor-Yonge", 612, null], true), "Normally 10 min to Bloor-Yonge with the wait")
  assert.equal(sayTrip(undefined, true), "")
})

test("the sentence says the most important thing and never that all is well when we do not know", () => {
  const say = (changes: Parameters<typeof known>[0] = {}, now = NOW) => sayHeadline(known(changes), now)
  const ages = known().ages
  // a delay with its minutes, and no service without any
  assert.equal(say({ delays: [SLOW] }), "Line 1 is 14 minutes slower than normal between Eglinton and Union.")
  assert.equal(say({ delays: [NONE] }), "Line 2 has no service between Jane and Kipling.")
  // other lines are not left out, and a second delay on the same line does not count as another one
  assert.equal(say({ delays: [NONE, SLOW] }), "Line 2 has no service between Jane and Kipling, and Line 1 has problems too.")
  assert.equal(
    say({ delays: [NONE, { ...SLOW, line: "4" }, SLOW, { ...SLOW, line: "2" }] }),
    "Line 2 has no service between Jane and Kipling, and Lines 1 and 4 have problems too.",
  )
  // only the lines that we measured are called fine
  assert.equal(say(), "No delays over 10 minutes on Lines 1 and 2.")
  assert.equal(say({ lines: { "1": "no_data", "4": "normal" } }), "No delays over 10 minutes on Line 4.")
  assert.equal(say({ lines: { "1": "normal", "2": "normal", "4": "normal" } }), "No delays over 10 minutes on Lines 1, 2 and 4.")
  // and not the ones the TTC warns about
  const warning = { id: "1", effect: "significant_delays", text: "Line 1: delays", lines: ["1"] }
  assert.equal(say({ alerts: [warning] }), "No delays over 10 minutes on Line 2.")
  // trains we did not measure yet, no trains, and closed for the night are all different
  assert.equal(say({ lines: { "1": "running", "6": "closed" } }), "Trains are running. Still measuring how long they take.")
  assert.equal(say({ lines: { "1": "no_data", "6": "closed" } }), "We cannot see enough trains to know about delays.")
  assert.equal(say({ lines: { "1": "closed", "6": "closed" } }), "The subway is closed right now.")
  // nothing yet, old trains also when there was a delay, and old alerts
  assert.equal(sayHeadline(nothingYet(), NOW), "Waiting for live subway data.")
  const old = "The live subway data is 4 minutes old, so this is the normal map."
  assert.equal(say({}, NOW + 230_000), old)
  assert.equal(say({ delays: [SLOW] }, NOW + 230_000), old)
  assert.equal(say({ ages: { ...ages, subway_alerts: 500 } }), "Subway alerts are not coming in, so we could miss a problem.")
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
    "No delays over 10 minutes.",
    "No delays over 10 minutes.",
    "Trains are running. Still measuring how long they take.",
    "No live arrivals, so we cannot tell how it is doing.",
    "Closed right now.",
  ])
  // every delay is there, on its own line
  const both = known({ delays: [NONE, SLOW, { ...SLOW, from: "Finch", to: "Sheppard-Yonge", minutes: 11 }] })
  assert.deepEqual(states(both).slice(0, 2), [
    "Line 1 is 14 minutes slower than normal between Eglinton and Union. " +
      "Line 1 is 11 minutes slower than normal between Finch and Sheppard-Yonge.",
    "Line 2 has no service between Jane and Kipling.",
  ])
  // no trains both ways is one problem, so it is said once, but slow both ways has different minutes
  const back = { ...NONE, from: NONE.to, to: NONE.from }
  assert.equal(states(known({ delays: [NONE, back] }))[1], "Line 2 has no service between Jane and Kipling.")
  const slowBack = { ...SLOW, from: SLOW.to, to: SLOW.from, minutes: 11 }
  assert.equal(states(known({ delays: [SLOW, slowBack] }))[0].split(". ").length, 2)
  // when the news gets old we stop saying that a line is slow or fine
  const slow = known({ lines: { "1": "slow", "2": "normal" }, delays: [SLOW] })
  for (const line of [0, 1]) {
    assert.equal(states(slow, NOW + 240_000)[line], "No live arrivals, so we cannot tell how it is doing.")
  }
  // before anything came in
  assert.equal(states(nothingYet())[0], "Waiting for live data.")
  // an alert about no service
  const stopped = known({ lines: { "1": "no_service" } })
  assert.equal(states(stopped)[0], "Some or all of this line has no service.")
  // but not when the alerts are too old to know if it is still true
  assert.equal(states(stopped, NOW + 240_000)[0], "No live arrivals, so we cannot tell how it is doing.")
  // the name has both ends
  assert.equal(sayLines(map, known(), null, NOW)[1].title, "Line 2, Kennedy to Kipling")
})

test("the strip says how every line is doing in one or two words", () => {
  const short = (data: LiveData, now = NOW) => sayLines(map, data, null, now).map(({ short, look }) => `${short}, ${look}`)
  assert.deepEqual(short(known()), ["Normal, fine", "Normal, fine", "Measuring, unknown", "No data, unknown", "Closed, closed"])
  // the worst part of a line counts, and no trains is worse than slow
  const both = known({ delays: [NONE, SLOW, { ...SLOW, from: "Finch", to: "Sheppard-Yonge", minutes: 11 }, { ...SLOW, line: "2" }] })
  assert.deepEqual(short(both).slice(0, 2), ["+14 min, slow", "No service, stopped"])
  // an alert about delays that we did not see ourselves is not normal
  const alert = { id: "a", effect: "significant_delays", text: "Delays", lines: ["1"] }
  assert.equal(short(known({ alerts: [alert] }))[0], "See alert, unknown")
  // old news never says normal
  assert.deepEqual(short(known(), NOW + 300_000).slice(0, 2), ["No data, unknown", "No data, unknown"])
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

test("the last line of a sentence is not a single word", () => {
  const measure = (words: string) => words.length
  const sentence = "No delays over 10 minutes on Lines 1, 2 and 4."
  assert.deepEqual(wrap(sentence, 41, measure), ["No delays over 10 minutes on Lines 1, 2", "and 4."])
  assert.deepEqual(balance(sentence, 41, measure), ["No delays over 10 minutes", "on Lines 1, 2 and 4."])
  // one line stays one line, also when it is a single word that does not fit
  assert.deepEqual(balance("The subway is closed right now.", 41, measure), ["The subway is closed right now."])
  assert.deepEqual(balance("reallylongword", 5, measure), ["reallylongword"])
})
