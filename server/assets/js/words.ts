/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * words.ts
 * Turns arrivals, delays and line states into the plain words people read
 */

import type { Look } from "./bar.ts"
import type { CityMap } from "./city_map.ts"
import { lineEnds, stationsInOrder } from "./city_map.ts"
import type { Delay, FeedName, LiveData, Trip } from "./live_data.ts"
import { ageNow, arrivalsNow, delaysNow, isClosed, isLive, sayAge, vehiclesNow } from "./live_data.ts"

// what people call the things in each feed
const FEED_NAMES: Record<FeedName, string> = {
  subway_trips: "subway arrivals",
  subway_alerts: "subway alerts",
  surface_vehicles: "bus and streetcar locations",
}

// one direction at a station
export interface Direction {
  // the line, like "1"
  line: string
  // where the trains go, like "Line 1 toward Finch", or nothing when it is about the whole station
  title: string
  // the next trains, like "Now, 3 min, 5 min", or nothing
  trains: string
  // why there are no trains, or nothing when there are
  why: string
  // how often trains come right now and normally
  often: string
  // how long a short trip takes right now and normally
  trip: string
}

// one line in the list
export interface LineRow {
  // the line, like "1"
  line: string
  // the line and its two ends
  title: string
  // how it is doing in one or two words, for the strip under the map
  short: string
  // what its bar looks like, and how long it is
  look: Look
  slowness: number
  // how it is doing in one or two short sentences
  state: string
  // the words of its alerts
  alerts: string[]
}

// says a number of seconds in minutes, to the nearest half minute
export function sayMinutes(seconds: number): string {
  return `${Math.round(seconds / 30) / 2} min`
}

// says when a train comes, the feed only knows whole minutes
export function sayArrival(seconds: number): string {
  const minutes = Math.round(seconds / 60)
  return minutes <= 0 ? "Now" : `${minutes} min`
}

// says how often trains come, right now and normally
export function sayOften(waits: number[], normal: number | undefined): string {
  // the average time between the trains we can see, one train is not enough to know
  const now = waits.length > 1 ? (waits[waits.length - 1] - waits[0]) / (waits.length - 1) : null
  // say only the parts we know
  if (now !== null && normal) return `Every ${sayMinutes(now)} now, normally ${sayMinutes(normal)}`
  if (now !== null) return `Every ${sayMinutes(now)} now`
  if (normal) return `Normally every ${sayMinutes(normal)}`
  return ""
}

// says how long a short trip takes with the wait, right now if we know it and normally
export function sayTrip(trip: Trip | undefined, live: boolean): string {
  // trains do not go anywhere from here, or not at this hour
  if (!trip) return ""
  const [to, normal, now] = trip
  // whole minutes, because the feed does not know more than that
  const minutes = (seconds: number) => `${Math.round(seconds / 60)} min`
  if (live && now !== null) return `${minutes(now)} to ${to} with the wait, normally ${minutes(normal)}`
  return `Normally ${minutes(normal)} to ${to} with the wait`
}

// says a delay in one plain sentence
export function sayDelay({ kind, line, from, to, minutes }: Delay): string {
  if (kind === "no_service") return `Line ${line} has no service between ${from} and ${to}.`
  return `Line ${line} is ${minutes} minute${minutes === 1 ? "" : "s"} slower than normal between ${from} and ${to}.`
}

// says how many buses and streetcars we can see, or nothing
export function sayVehicles(data: LiveData, now: number): string {
  const count = vehiclesNow(data, now).length
  // we do not know, which is not the same as none
  return count === 0 ? "" : String(count)
}

// says if the data is live and how old it is, as one sentence in two parts
// screen readers only hear the first part, because the second one changes every second
export function sayFresh(data: LiveData, connected: boolean, now: number): [state: string, age: string] {
  const feeds = Object.keys(FEED_NAMES) as FeedName[]
  // how old the oldest one of some feeds is, feeds that never came have no age
  const oldest = (some: FeedName[]) => sayAge(Math.max(...some.map((feed) => ageNow(data, feed, now) ?? 0)))
  const came = feeds.filter((feed) => data.ages[feed] !== null)
  // at the start there is nothing at all
  if (came.length === 0) return [connected ? "Waiting for live data" : "Connecting", "."]
  if (!connected) return ["Not connected, trying again", `, the last data is ${oldest(came)}.`]
  // the feeds that stopped, or never came
  const old = feeds.filter((feed) => !isLive(data, feed, now))
  if (old.length === 0) return ["Live from the TTC", `, ${oldest(feeds)}.`]
  const names = joinWords(old.map((feed) => FEED_NAMES[feed]))
  // the names start the sentence here, so the first letter is a big one
  const state = `${names[0].toUpperCase()}${names.slice(1)} are not coming in`
  // an age would be wrong for the ones that never came
  return [state, old.every((feed) => came.includes(feed)) ? `, the last ones are ${oldest(old)}.` : "."]
}

// true if both parts have no trains, and one is the way back of the other
function isWayBack(a: Delay, b: Delay): boolean {
  return a.kind === "no_service" && b.kind === "no_service" && a.from === b.to && a.to === b.from
}

// puts words in a sentence, like "1, 2 and 4"
const joinWords = (words: string[]) => (words.length === 1 ? words[0] : `${words.slice(0, -1).join(", ")} and ${words.at(-1)}`)

// puts names in a sentence, like "Line 2" or "Lines 1, 2 and 4"
const sayNames = (lines: string[]) => `Line${lines.length === 1 ? "" : "s"} ${joinWords(lines)}`

// the one sentence under the name, it never says all is well when we do not know
export function sayHeadline(data: LiveData, now: number): string {
  // the most important delay comes first
  const [worst, ...rest] = delaysNow(data, now)
  if (worst) {
    // other lines with a delay only get their name, so it stays one sentence
    const others = [...new Set(rest.map(({ line }) => line))].filter((line) => line !== worst.line).sort()
    if (others.length === 0) return sayDelay(worst)
    return `${sayDelay(worst).slice(0, -1)}, and ${sayNames(others)} ${others.length === 1 ? "has" : "have"} problems too.`
  }
  // each line and how it is doing, in order
  const states = Object.entries(data.lines).sort(([a], [b]) => a.localeCompare(b))
  // this goes first, because at night there are no trains to hear about
  if (states.length > 0 && states.every(([line]) => isClosed(data, line, now))) return "The subway is closed right now."
  // we have not heard anything yet
  const age = ageNow(data, "subway_trips", now)
  if (age === null) return "Waiting for live subway data."
  // the news is too old, so the map went back to normal
  if (age > data.old_after) return `The live subway data is ${sayAge(age)}, so this is the normal map.`
  // without the alerts we could miss that there is no service
  if (!isLive(data, "subway_alerts", now)) return "Subway alerts are not coming in, so we could miss a problem."
  // the lines that we measured, and that have no alert about delays that we did not see ourselves
  const warned = data.alerts.filter(({ effect }) => effect === "significant_delays").flatMap(({ lines }) => lines)
  const fine = states.filter(([line, state]) => state === "normal" && !warned.includes(line)).map(([line]) => line)
  if (fine.length > 0) return `No delays over ${data.smallest_delay} minutes on ${sayNames(fine)}.`
  // trains, but not enough of them yet
  if (states.some(([, state]) => state === "running")) return "Trains are running. Still measuring how long they take."
  return "We cannot see enough trains to know about delays."
}

// says which part of a line has no service, if trains from this station in this direction are in it
function sayNoService(map: CityMap, data: LiveData, station: string, line: string, toward: string, now: number): string {
  const order = stationsInOrder(map, line)
  const here = order.indexOf(station)
  // trains go up the list or down the list
  const down = order.indexOf(toward) > here
  const stopped = delaysNow(data, now).filter((delay) => delay.kind === "no_service" && delay.line === line)
  const mine = stopped.find(({ from, to }) => {
    const [start, end] = [order.indexOf(from), order.indexOf(to)]
    // the part has to go the same way, and trains still leave from its last station
    if (end > start !== down) return false
    return down ? here >= start && here < end : here <= start && here > end
  })
  if (!mine) return ""
  // both directions use the words of the first one, the sentence under the name does that too
  const { from, to } = stopped.find((delay) => delay === mine || isWayBack(delay, mine)) ?? mine
  return `No service between ${from} and ${to}`
}

// everything to show for one station, the parts with trains come first
export function sayStation(map: CityMap, data: LiveData, station: string, now: number): Direction[] {
  // how old the predictions are
  const age = ageNow(data, "subway_trips", now)
  const all = map.platforms
    .filter(([, name]) => name === station)
    .map(([id, , line, toward]) => {
      // the seconds until each train
      const waits = arrivalsNow(data, id, now)
      const trains = waits.map(sayArrival).join(", ")
      const title = `Line ${line} toward ${toward}`
      // these two are the whole story, how often trains come normally does not help then
      const story = trains ? "" : isClosed(data, line, now) ? "Closed right now" : sayNoService(map, data, station, line, toward, now)
      if (story) return { line, title, trains, why: story, often: "", trip: "" }
      // the first reason that fits, each one means something different
      const why = trains
        ? ""
        : age === null
          ? "Waiting for live arrivals"
          : age > data.old_after
            ? `Live arrivals stopped, the last ones are ${sayAge(age)}`
            : "No live arrivals"
      return { line, title, trains, why, often: sayOften(waits, data.gaps[id]), trip: sayTrip(data.trips[id], isLive(data, "subway_trips", now)) }
    })
  // two parts without trains say the same when everything under their title is the same
  const same = (a: (typeof all)[number], b: (typeof all)[number]) => !a.trains && !b.trains && a.why === b.why && a.often === b.often && a.trip === b.trip
  // when the whole station has one reason, one sentence without a title is enough
  if (all.length > 1 && all.every((part) => same(part, all[0]))) return [{ ...all[0], title: "" }]
  // and when both directions of a line have the same reason, the line is enough
  const twin = (part: (typeof all)[number]) => all.filter((other) => other.line === part.line && same(other, part))
  const parts = all
    .filter((part) => part.trains || twin(part)[0] === part)
    .map((part) => (twin(part).length > 1 ? { ...part, title: `Line ${part.line}` } : part))
  return [...parts.filter(({ trains }) => trains), ...parts.filter(({ trains }) => !trains)]
}

// how each line is doing, demo is the made-up delay or null
export function sayLines(map: CityMap, data: LiveData, demo: Delay[] | null, now: number): LineRow[] {
  // the real delays, or the made-up ones
  const delays = demo ?? delaysNow(data, now)
  // each line once, in order
  const lines = [...new Set(map.tracks.map(([line]) => line))].sort()
  return lines.map((line) => {
    const title = `Line ${line}, ${lineEnds(map, line).join(" to ")}`
    // everything that is wrong on this line
    const here = delays.filter((delay) => delay.line === line)
    // when there are no trains both ways, one sentence is enough
    const said = here.filter((delay, i) => !here.slice(0, i).some((other) => isWayBack(delay, other)))
    const wrong = said.map(sayDelay).join(" ")
    // a demo has its own made-up states and no real alerts
    if (demo) {
      const [short, look] = here.length > 0 ? sayShort(here) : (["Normal", "fine"] as const)
      return { line, title, short, look, slowness: worst(here), state: wrong || "On schedule.", alerts: [] }
    }
    // the real alerts for this line
    const alerts = data.alerts.filter((alert) => alert.lines.includes(line)).map((alert) => alert.text)
    const [short, look] = here.length > 0 ? sayShort(here) : shortState(data, line, now)
    return { line, title, short, look, slowness: worst(here), state: wrong || sayState(data, line, now), alerts }
  })
}

// how slow the slowest part is, 1 when there is none
const worst = (delays: Delay[]) => Math.max(1, ...delays.map(({ slowness }) => slowness))

// says the worst thing on a line in one or two words
function sayShort(delays: Delay[]): [short: string, look: Look] {
  if (delays.some(({ kind }) => kind === "no_service")) return ["No service", "stopped"]
  return [`+${Math.max(...delays.map(({ minutes }) => minutes ?? 0))} min`, "slow"]
}

// says how a line without a delay is doing in one or two words, sayState has the long version
function shortState(data: LiveData, line: string, now: number): [short: string, look: Look] {
  const state = data.lines[line]
  if (isClosed(data, line, now)) return ["Closed", "closed"]
  if (state === "no_service" && isLive(data, "subway_alerts", now)) return ["No service", "stopped"]
  // an alert about delays that we did not see ourselves
  const warned = data.alerts.some(({ effect, lines }) => effect === "significant_delays" && lines.includes(line))
  if (warned && isLive(data, "subway_alerts", now)) return ["See alert", "unknown"]
  if (!isLive(data, "subway_trips", now)) return ["No data", "unknown"]
  if (state === "normal") return ["Normal", "fine"]
  if (state === "running" || state === "slow") return ["Measuring", "unknown"]
  return ["No data", "unknown"]
}

// says how a line without a delay is doing, and never says all is well when we do not know
function sayState(data: LiveData, line: string, now: number): string {
  const state = data.lines[line]
  // these come from the schedule and the alerts, so old arrivals do not matter
  if (isClosed(data, line, now)) return "Closed right now."
  if (state === "no_service" && isLive(data, "subway_alerts", now)) return "Some or all of this line has no service."
  // we have not heard anything yet
  if (state === undefined || ageNow(data, "subway_trips", now) === null) return "Waiting for live data."
  // these need fresh news
  if (isLive(data, "subway_trips", now)) {
    if (state === "normal") return `No delays over ${data.smallest_delay} minutes.`
    if (state === "running" || state === "slow") return "Trains are running. Still measuring how long they take."
  }
  return "No live arrivals, so we cannot tell how it is doing."
}

// the alerts that are not about any line on the map
export function otherAlerts(map: CityMap, data: LiveData): string[] {
  const lines = new Set<string>(map.tracks.map(([line]) => line))
  return data.alerts.filter((alert) => !alert.lines.some((line) => lines.has(line))).map((alert) => alert.text)
}
