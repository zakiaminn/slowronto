/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * live_data.ts
 * What the server sends us, and how to keep it up to date and say how old it is
 */

// the names of the live feeds
export type FeedName = "subway_trips" | "subway_alerts" | "surface_vehicles" | "surface_trips"

// one alert
export interface Alert {
  // its id
  id: string
  // what kind of problem it is, like "no_service"
  effect: string
  // the words
  text: string
  // the lines it is about
  lines: string[]
}

// one bus or streetcar: its id, and how far it is north of 43 and east of -80 degrees in steps of 0.0001 degrees
// small numbers keep the message small
export type Vehicle = [id: string, north: number, east: number]

// how a line is doing, no_data means trains are planned but we cannot see any
// running means there are trains but we did not see enough of them to measure delays
export type LineState = "slow" | "normal" | "running" | "no_service" | "closed" | "no_data"

// a part of a line that is slow or has no trains
export interface Delay {
  // what is wrong
  kind: "slow" | "no_service"
  // the line, and the stations at both ends, trains go from the first to the second
  line: string
  from: string
  to: string
  // how many times slower than normal it is, from 1 to 5
  slowness: number
  // how many extra minutes that adds, or null when there are no trains
  minutes: number | null
}

// a short trip from one platform: where it goes, the normal seconds, and the seconds right now if we know
// the wait for the train is in both times
export type Trip = [to: string, normal: number, now: number | null]

// everything the server can send, an update may have only some of it
export interface Update {
  // how many seconds old each feed was when the server sent this
  ages: Record<FeedName, number | null>
  // how many seconds until data is called old
  old_after: number
  // the active alerts
  alerts?: Alert[]
  // where the buses and streetcars are
  vehicles?: Vehicle[]
  // the seconds until the next trains, for each platform
  arrivals?: Record<string, number[]>
  // the normal seconds between trains, for each platform
  gaps?: Record<string, number>
  // how each line is doing
  lines?: Record<string, LineState>
  // every slow part and every part with no service, the most important one first
  delays?: Delay[]
  // delays smaller than this many minutes are not in there
  smallest_delay?: number
  // how slow each line is as a whole, from 1 to 5
  slowness?: Record<string, number>
  // a short trip from each platform
  trips?: Record<string, Trip>
}

// everything we know right now
export interface LiveData extends Required<Update> {
  // the time on this phone when the last update came, in milliseconds
  receivedAt: number
  // the same for the last update that had arrivals in it
  arrivalsAt: number
}

// what we know before the server says anything
export function nothingYet(): LiveData {
  // no ages and empty lists
  return {
    ages: { subway_trips: null, subway_alerts: null, surface_vehicles: null, surface_trips: null },
    old_after: 120,
    alerts: [],
    vehicles: [],
    arrivals: {},
    gaps: {},
    lines: {},
    delays: [],
    smallest_delay: 10,
    slowness: {},
    trips: {},
    receivedAt: 0,
    arrivalsAt: 0,
  }
}

// puts an update on top of what we have, parts that did not change stay the same
export function addUpdate(data: LiveData, update: Update, now: number): LiveData {
  // the newer parts win
  // the arrivals count down from when they came, other updates must not start them over
  return { ...data, ...update, receivedAt: now, arrivalsAt: update.arrivals ? now : data.arrivalsAt }
}

// true if we have this feed and it is not too old to call live
export function isLive(data: LiveData, feed: FeedName, now: number): boolean {
  const age = ageNow(data, feed, now)
  return age !== null && age <= data.old_after
}

// the delays to show right now, slow parts come from the trains and parts with no service from the alerts
export function delaysNow(data: LiveData, now: number): Delay[] {
  // old news must not stretch the map
  return data.delays.filter(({ kind }) => isLive(data, kind === "slow" ? "subway_trips" : "subway_alerts", now))
}

// how slow the slowest line is as a whole right now, 1 when nothing is wrong or when we do not know
export function worstLine(data: LiveData, now: number): number {
  return Math.max(1, ...delaysNow(data, now).map(({ line }) => data.slowness[line] ?? 1))
}

// the seconds until each train at a platform right now, or none if the predictions are too old
export function arrivalsNow(data: LiveData, platform: string, now: number): number[] {
  // old predictions are worse than none
  if (!isLive(data, "subway_trips", now)) return []
  // the time since they came, and never go backwards if the clock changes
  const waited = Math.max(0, (now - data.arrivalsAt) / 1000)
  // take that off, and leave out trains that are gone
  return (data.arrivals[platform] ?? []).map((seconds) => seconds - waited).filter((seconds) => seconds >= -30)
}

// how many seconds old a feed is right now, or null if we never got it
export function ageNow(data: LiveData, feed: FeedName, now: number): number | null {
  // how old it was when the server sent it
  const age = data.ages[feed]
  // we never got it
  if (age === null) return null
  // add the time since then, and never go backwards if the clock changes
  return age + Math.max(0, Math.floor((now - data.receivedAt) / 1000))
}

// says how old something is in plain words
export function sayAge(seconds: number): string {
  // under a minute we use seconds, after that whole minutes
  const [count, unit] = seconds < 60 ? [seconds, "second"] : [Math.floor(seconds / 60), "minute"]
  // add an s unless there is exactly one
  return `${count} ${unit}${count === 1 ? "" : "s"} old`
}

// says how a feed is doing in plain words
export function sayFeed(data: LiveData, feed: FeedName, now: number): string {
  // how old it is
  const age = ageNow(data, feed, now)
  // we never got it
  if (age === null) return "no data yet"
  // too old to call live, or fine
  return `${age > data.old_after ? "not updating" : "live"}, ${sayAge(age)}`
}
