/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * app.ts
 * Where the browser code starts, it shows the live data as plain text until the map is built
 */

import { connect } from "./connection.ts"
import { nothingYet, sayFeed } from "./live_data.ts"
import type { FeedName } from "./live_data.ts"

// what people see for each feed
const FEED_LABELS: Record<FeedName, string> = {
  subway_trips: "Subway arrivals",
  subway_alerts: "Subway alerts",
  surface_vehicles: "Bus and streetcar locations",
  surface_trips: "Bus and streetcar arrivals",
}

// the newest data
let data = nothingYet()
// true while the connection is open
let connected = false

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

// connect, and update the page each time something changes
connect((newData, isConnected) => {
  // keep the newest
  data = newData
  connected = isConnected
  // show it
  showStatus()
  showData()
})

// the ages grow every second, even when nothing comes in
setInterval(showStatus, 1000)
