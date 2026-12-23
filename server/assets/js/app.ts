/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * app.ts
 * Where the browser code starts, it connects the map, the words and the live data
 */

import type { CityMap } from "./city_map.ts"
import { connect } from "./connection.ts"
import { demoFrom, sayDelay } from "./demo.ts"
import { nothingYet, sayFeed } from "./live_data.ts"
import type { FeedName } from "./live_data.ts"
import { MapView } from "./map_view.ts"
import { wordmark } from "./wordmark.ts"

// what people see for each feed
const FEED_LABELS: Record<FeedName, string> = {
  subway_trips: "Subway arrivals",
  subway_alerts: "Subway alerts",
  surface_vehicles: "Bus and streetcar locations",
  surface_trips: "Bus and streetcar arrivals",
}
// how long to wait before trying to load the map again, in milliseconds
const TRY_AGAIN = 5000
// how long the demo shows the normal map before the delay starts, in milliseconds
const DEMO_WAIT = 1200

// the made-up delay from the address, or null for the real map
const demo = demoFrom(window.location.search)
// the newest data
let data = nothingYet()
// true while the connection is open
let connected = false
// the map, once it is loaded
let view: MapView | null = null

// changes the words of one part of the page, only when they are different
function setText(id: string, text: string): void {
  // find the part
  const element = document.getElementById(id)
  // leave it alone if it already says this, so screen readers stay quiet
  if (element && element.textContent !== text) element.textContent = text
}

// fills a list on the page with one item for each text
function setList(id: string, texts: string[]): void {
  // find the list
  const list = document.getElementById(id)
  // this page does not have it
  if (!list) return
  // make the items, textContent keeps any code in the text from running
  const items = texts.map((text) => {
    // one list item
    const item = document.createElement("li")
    // with these words
    item.textContent = text
    return item
  })
  // swap the old items for the new ones
  list.replaceChildren(...items)
}

// changes the sentence under the name, and what screen readers hear for the map
function setHeadline(text: string): void {
  setText("headline", text)
  document.getElementById("map")?.setAttribute("aria-label", `Map of Toronto. ${text}`)
}

// shows how the connection and each feed are doing
function showStatus(): void {
  // the time on this phone
  const now = Date.now()
  // say if we are connected
  setText("connection", connected ? "Connected" : "Not connected, trying again")
  // go through the feeds
  for (const feed of Object.keys(FEED_LABELS) as FeedName[]) {
    // say how old each one is
    setText(feed, `${FEED_LABELS[feed]}: ${sayFeed(data, feed, now)}`)
  }
}

// shows the alerts and how many vehicles there are
function showData(): void {
  // one item for each alert, or say there are none if we really know that
  const alerts = data.alerts.map((alert) => alert.text)
  // no alerts and no data are different things
  const none = data.ages.subway_alerts === null ? "Waiting for alerts" : "No subway alerts right now"
  // put them on the page
  setList("alerts", alerts.length > 0 ? alerts : [none])
  // count the vehicles
  setText("vehicles", `${data.vehicles.length} buses and streetcars on the road`)
}

// gets the stations and tracks and starts the map
async function loadMap(): Promise<void> {
  // the drawing surface
  const canvas = document.getElementById("map") as HTMLCanvasElement
  try {
    // ask our server
    const answer = await fetch("/map.json")
    // the server may still be getting its first schedule
    if (!answer.ok) throw new Error(`the map answered with code ${answer.status}`)
    // draw it
    view = new MapView(canvas, (await answer.json()) as CityMap)
  } catch (error) {
    // write down why, tell the person and try again soon
    console.warn("could not load the map", error)
    setHeadline("The map is not ready yet. Trying again.")
    setTimeout(loadMap, TRY_AGAIN)
    return
  }
  // put the vehicles we already know on it
  view.setVehicles(data.vehicles)
  if (demo) {
    // show the normal city first, then the delay
    setHeadline("Everything is on schedule.")
    setTimeout(() => startDemo(demo), DEMO_WAIT)
  } else {
    // we do not measure delays yet, so do not say that all is well
    setHeadline("This is the normal map. Live delays are not measured yet.")
  }
}

// plays the made-up delay
function startDemo(stretches: NonNullable<typeof demo>): void {
  // swell the city
  view?.setDelays(stretches)
  // say it in words
  setHeadline(stretches.map(sayDelay).join(" "))
  // stretch the name for the worst one
  setText("wordmark", wordmark(Math.max(...stretches.map((stretch) => stretch.ratio))))
}

// say that a demo is made up before anything else shows
if (demo) document.getElementById("made-up")?.removeAttribute("hidden")
// start the map
loadMap()

// connect, and update the page each time something changes
connect((newData, isConnected) => {
  // only move the vehicles when there are new ones
  if (newData.vehicles !== data.vehicles) view?.setVehicles(newData.vehicles)
  // keep the newest
  data = newData
  connected = isConnected
  // show it
  showStatus()
  showData()
})

// the ages grow every second, even when nothing comes in
setInterval(showStatus, 1000)
