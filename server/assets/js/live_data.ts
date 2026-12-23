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

// one bus or streetcar: its id, its line, how far north and how far east
export type Vehicle = [id: string, line: string, lat: number, lon: number]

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
}

// everything we know right now
export interface LiveData extends Required<Update> {
  // the time on this phone when the last update came, in milliseconds
  receivedAt: number
}

// what we know before the server says anything
export function nothingYet(): LiveData {
  // no ages and empty lists
  return {
    ages: { subway_trips: null, subway_alerts: null, surface_vehicles: null, surface_trips: null },
    old_after: 120,
    alerts: [],
    vehicles: [],
    receivedAt: 0,
  }
}

// puts an update on top of what we have, parts that did not change stay the same
export function addUpdate(data: LiveData, update: Update, now: number): LiveData {
  // the newer parts win
  return { ...data, ...update, receivedAt: now }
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
