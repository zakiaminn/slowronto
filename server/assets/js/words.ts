/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * words.ts
 * Turns arrivals and line states into the plain words people read
 */

import type { CityMap } from "./city_map.ts"
import { lineEnds } from "./city_map.ts"
import type { SlowStretch } from "./demo.ts"
import { sayDelay } from "./demo.ts"
import type { LiveData } from "./live_data.ts"
import { ageNow, arrivalsNow, sayAge } from "./live_data.ts"

// one direction at a station
export interface Direction {
  // where the trains go, like "Line 1 toward Finch"
  title: string
  // the next trains, like "Now, 3 min, 5 min", or why there are none
  trains: string
  // how often trains come right now and normally
  often: string
}

// one line in the list
export interface LineRow {
  // the line and its two ends
  title: string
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

// everything to show for one station
export function sayStation(map: CityMap, data: LiveData, station: string, now: number): Direction[] {
  // how old the predictions are
  const age = ageNow(data, "subway_trips", now)
  return map.platforms
    .filter(([, name]) => name === station)
    .map(([id, , line, toward]) => {
      // the seconds until each train
      const waits = arrivalsNow(data, id, now)
      // the first reason that fits, each one means something different
      const why =
        data.lines[line] === "closed"
          ? "Closed right now"
          : age === null
            ? "Waiting for live arrivals"
            : age > data.old_after
              ? `Live arrivals stopped, the last ones are ${sayAge(age)}`
              : "No live arrivals"
      return {
        title: `Line ${line} toward ${toward}`,
        trains: waits.length > 0 ? waits.map(sayArrival).join(", ") : why,
        often: sayOften(waits, data.gaps[id]),
      }
    })
}

// how each line is doing, demo is the made-up delay or null
export function sayLines(map: CityMap, data: LiveData, demo: SlowStretch[] | null, now: number): LineRow[] {
  // how old the predictions are
  const age = ageNow(data, "subway_trips", now)
  // each line once, in order
  const lines = [...new Set(map.tracks.map(([line]) => line))].sort()
  return lines.map((line) => {
    const title = `Line ${line}, ${lineEnds(map, line).join(" to ")}`
    // a demo has its own made-up states and no real alerts
    if (demo) {
      const slow = demo.filter((stretch) => stretch.line === line)
      return { title, state: slow.length > 0 ? slow.map(sayDelay).join(" ") : "On schedule.", alerts: [] }
    }
    // the real alerts for this line
    const alerts = data.alerts.filter((alert) => alert.lines.includes(line)).map((alert) => alert.text)
    return { title, state: sayState(data.lines[line], age, data.old_after), alerts }
  })
}

// says how a line is doing, and never says all is well when we do not know
function sayState(state: LiveData["lines"][string] | undefined, age: number | null, oldAfter: number): string {
  // these come from the schedule and the alerts, so old arrivals do not matter
  if (state === "closed") return "Closed right now."
  if (state === "no_service") return "Some or all of this line has no service."
  // we have not heard anything yet
  if (state === undefined || age === null) return "Waiting for live data."
  // trains, but only if the news is fresh
  if (state === "running" && age <= oldAfter) return "Trains are running. Delays are not measured yet."
  return "No live arrivals, so we cannot tell how it is doing."
}

// the alerts that are not about any line on the map
export function otherAlerts(map: CityMap, data: LiveData): string[] {
  const lines = new Set<string>(map.tracks.map(([line]) => line))
  return data.alerts.filter((alert) => !alert.lines.some((line) => lines.has(line))).map((alert) => alert.text)
}
