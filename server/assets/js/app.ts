/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * app.ts
 * Where the browser code starts, it connects the map, the words and the live data
 */

import { bar, fillStrip } from "./bar.ts"
import type { CityMap } from "./city_map.ts"
import { connect } from "./connection.ts"
import { demoFrom } from "./demo.ts"
import type { Box } from "./labels.ts"
import { delaysNow, nothingYet, sayFeed, vehiclesNow, worstLine } from "./live_data.ts"
import type { Delay, FeedName } from "./live_data.ts"
import { MapView } from "./map_view.ts"
import { make, part, refill, setText } from "./page.ts"
import { sharePicture } from "./share.ts"
import { StationPanel } from "./station_panel.ts"
import { NameView } from "./wordmark.ts"
import { otherAlerts, sayDelay, sayHeadline, sayLines, sayVehicles } from "./words.ts"

// what people see for each feed
const FEED_LABELS: Record<FeedName, string> = {
  subway_trips: "Subway arrivals",
  subway_alerts: "Subway alerts",
  surface_vehicles: "Bus and streetcar locations",
}
// how long to wait before trying to load the map again, in milliseconds
const TRY_AGAIN = 5000
// how long the demo shows the normal map before the delay starts, in milliseconds
const DEMO_WAIT = 1200

// the made-up delay from the address, or null for the real map
const demo = demoFrom(window.location.search)
// the part of it that already started, a demo begins with no delay at all
let played: Delay[] | null = demo ? [] : null
// the newest data
let data = nothingYet()
// true while the connection is open
let connected = false
// the stations and tracks, the drawing and the station box, once they are loaded
let loaded: { map: CityMap; view: MapView; panel: StationPanel } | null = null
// the name on the screen
const name = new NameView(part<HTMLCanvasElement>("name"))
// how slow the worst line is, and the sentence on the screen, the share picture uses them too
let worst = 1
let sentence = ""
// the delays on the map, as text so we can see if they changed
let shown = "[]"
// the buses on the map
let drawn = data.vehicles
// the last schedule we asked a new map for, so we ask once for each
let asked: number | null = null

// changes the sentence under the name, and what screen readers hear for the map
function setHeadline(text: string): void {
  // this runs every second, and most of the time nothing is new
  if (text === sentence) return
  sentence = text
  setText("headline", text)
  part("map").setAttribute("aria-label", `Map of Toronto. ${text}`)
}

// makes one item for a list
const item = (text: string) => make("li", text)

// shows how the connection, each feed and each line are doing
function showStatus(): void {
  // the time on this phone
  const now = Date.now()
  // say if we are connected
  setText("connection", connected ? "Connected" : "Not connected, trying again")
  // say how old each feed is
  for (const feed of Object.keys(FEED_LABELS) as FeedName[]) {
    setText(feed, `${FEED_LABELS[feed]}: ${sayFeed(data, feed, now)}`)
  }
  setText("vehicles", sayVehicles(data, now))
  // say it when there is no schedule for today
  part("guessing").hidden = !data.guessing
  // the rest needs the map
  if (!loaded) return
  loaded.panel.tick()
  // only move the buses when there are new ones, or when they got too old to show
  const vehicles = vehiclesNow(data, now)
  if (vehicles !== drawn) loaded.view.setVehicles(vehicles)
  drawn = vehicles
  // the server wrote how the subway is doing into the page, keep that until the first live news comes or it gets old
  if (!demo && data.receivedAt === 0 && performance.now() <= data.old_after * 1000) {
    // the share picture and screen readers use the same sentence
    setHeadline(part("headline").textContent ?? "")
    return
  }
  // a demo plays its own delay
  if (!demo) showDelays(delaysNow(data, now), worstLine(data, now), sayHeadline(data, now))
  const lines = sayLines(loaded.map, data, played, now)
  // the strip under the map, every line goes to its place in the list
  fillStrip(part("strip"), lines)
  refill("lines", lines, ({ line, title, look, slowness, state, alerts }) => {
    // the bar, the name, how it is doing, and its alerts
    const words = document.createElement("div")
    words.append(make("h3", title), make("p", state), ...alerts.map((alert) => make("p", alert, "alert")))
    const row = document.createElement("li")
    row.id = `line-${line}`
    row.append(bar(look, slowness), words)
    return row
  })
  // alerts about anything else, a demo has none
  const others = demo ? [] : otherAlerts(loaded.map, data)
  part("other-alerts").hidden = others.length === 0
  refill("alerts", others, item)
}

// shows the button that goes back to the whole city, and says where it is so no words go under it
function showWayBack(close: boolean): Box | null {
  const button = part("whole")
  button.hidden = !close
  if (!close) return null
  const { left, top, width, height } = button.getBoundingClientRect()
  const map = part("map").getBoundingClientRect()
  // words have their place in the middle
  return { x: left - map.left + width / 2, y: top - map.top + height / 2, width, height }
}

// gets the stations and tracks from our server
async function fetchMap(cache: RequestCache): Promise<CityMap> {
  const answer = await fetch("/map.json", { cache })
  // the server may still be getting its first schedule
  if (!answer.ok) throw new Error(`the map answered with code ${answer.status}`)
  return (await answer.json()) as CityMap
}

// gets the map again after the TTC changed its schedule, because a page can stay open for weeks
async function renewMap(): Promise<void> {
  const { schedule } = data
  // the map we have is the right one, or we already asked
  if (!loaded || schedule === null || schedule === loaded.map.schedule || schedule === asked) return
  asked = schedule
  try {
    // the browser may still keep the old one
    const map = await fetchMap("reload")
    loaded.view.setMap(map)
    loaded.panel.setMap(map)
    loaded.map = map
    showStatus()
  } catch (error) {
    // the old map still works, so write it down and ask again soon
    console.warn("could not load the new map", error)
    setTimeout(() => (asked = null), TRY_AGAIN)
  }
}

// starts the map
async function loadMap(): Promise<void> {
  try {
    const map = await fetchMap("default")
    const view = new MapView(part<HTMLCanvasElement>("map"), map, showWayBack)
    loaded = { map, view, panel: new StationPanel(map, view) }
  } catch (error) {
    // write down why, tell the person and try again soon
    console.warn("could not load the map", error)
    setHeadline("The map is not ready yet. Trying again.")
    setTimeout(loadMap, TRY_AGAIN)
    return
  }
  // the map stays clear of the words and the buttons, and the names around the tracks need a bit more
  const { view } = loaded
  const room = () => {
    const title = part("title").offsetHeight
    view.setEdges(title + 30, part("controls").offsetHeight + 46)
    // the station box goes under the words on wide screens
    part("screen").style.setProperty("--title", `${title}px`)
  }
  const watcher = new ResizeObserver(room)
  for (const id of ["title", "controls"]) watcher.observe(part(id))
  // use what we already know
  loaded.panel.update(data)
  showStatus()
  // the share button works now
  part<HTMLButtonElement>("share").disabled = false
  // the real delays are on the map already, a demo shows the normal city first
  if (demo) {
    setHeadline("Everything is on schedule.")
    // stretch the name for the made-up part and not for the whole line, because this shows what it can do
    const slowest = Math.max(...demo.map((delay) => delay.slowness))
    setTimeout(() => {
      played = demo
      showDelays(demo, slowest, demo.map(sayDelay).join(" "))
      // the bars grow together with the city
      showStatus()
    }, DEMO_WAIT)
  }
}

// swells the city, stretches the name for how slow it is, and says it in words
function showDelays(delays: Delay[], slowest: number, words: string): void {
  setHeadline(words)
  worst = slowest
  name.setWorst(worst)
  // moving the city is a lot of work, so only do it when something is different
  const text = JSON.stringify(delays)
  if (text === shown) return
  shown = text
  loaded?.view.setDelays(delays)
}

// say what is made up in a demo before anything else shows
if (demo) for (const id of ["made-up", "lines-made-up", "panel-made-up"]) part(id).hidden = false
// start the map
loadMap()

// share or save a picture of what is on the screen
part("share").addEventListener("click", async () => {
  if (!loaded) return
  const result = await sharePicture(loaded.view, { worst, sentence, madeUp: demo !== null, time: new Date() })
  // say how it went, and take the words away after a while
  setText("share-result", result)
  if (result) setTimeout(() => setText("share-result", ""), 5000)
})

// connect, and update the page each time something changes
connect((newData, isConnected) => {
  // keep the newest
  data = newData
  connected = isConnected
  // show it
  loaded?.panel.update(data)
  showStatus()
  renewMap()
})

// the ages and arrivals change every second, and delays go away when they get old, even when nothing comes in
setInterval(showStatus, 1000)
