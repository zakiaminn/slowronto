/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * station_panel.ts
 * The box with the next trains at one station, and the list to pick a station from
 */

import type { CityMap } from "./city_map.ts"
import { stationsInOrder } from "./city_map.ts"
import { nothingYet } from "./live_data.ts"
import type { LiveData } from "./live_data.ts"
import type { MapView } from "./map_view.ts"
import { make, part, refill, setText } from "./page.ts"
import { sayStation } from "./words.ts"

// screens narrower than this show the box over the full width, the same number is in app.css
const NARROW = "(max-width: 1039px)"

export class StationPanel {
  // the stations, and the picture of them
  private map: CityMap
  private readonly view: MapView
  // the parts of the page we use
  private readonly picker = part<HTMLSelectElement>("station")
  private readonly panel = part("panel")
  // true on phones and small tablets
  private readonly narrow = window.matchMedia(NARROW)
  // true when people use a finger and not a mouse
  private readonly finger = window.matchMedia("(pointer: coarse)")
  // the station that is open, or null
  private open: string | null = null
  // the newest data, app.ts gives it to us
  private data = nothingYet()

  constructor(map: CityMap, view: MapView) {
    this.map = map
    this.view = view
    this.fillPicker()
    // picking a name from the list, the first choice is empty and closes the box
    this.picker.addEventListener("change", () => this.show(this.picker.value || null))
    // tapping the map near a station
    const canvas = part<HTMLCanvasElement>("map")
    canvas.addEventListener("click", ({ offsetX, offsetY }) => {
      const station = view.stationAt(offsetX, offsetY)
      // downtown a finger covers many stations, so the first tap goes closer and the next one picks
      if (station && this.finger.matches && view.goCloser(offsetX, offsetY)) return
      this.show(station)
    })
    // the way back to the whole city
    part("whole").addEventListener("click", () => {
      view.showAll()
      // this button goes away now, so the keyboard goes on from the list
      this.picker.focus({ preventScroll: true })
    })
    // show a hand when a mouse is near a station
    canvas.addEventListener("pointermove", (event) => {
      if (event.pointerType !== "mouse") return
      canvas.style.cursor = view.stationAt(event.offsetX, event.offsetY) ? "pointer" : ""
    })
    // two ways to close it, both go back to the list so the keyboard is not lost
    part("panel-close").addEventListener("click", () => this.close())
    document.addEventListener("keydown", (event) => {
      if (event.key === "Escape" && this.open) this.close()
    })
    // make room each time the box opens, closes or changes size
    new ResizeObserver(() => this.makeRoom()).observe(this.panel)
    // the list works now
    this.picker.disabled = false
  }

  // changes the stations when there is a new schedule
  setMap(map: CityMap): void {
    this.map = map
    this.fillPicker()
    // keep the box open if its station is still there
    this.show(map.stations.some(({ name }) => name === this.open) ? this.open : null)
  }

  // puts every station in the list, by line and in the order trains visit them
  private fillPicker(): void {
    const lines = [...new Set(this.map.tracks.map(([line]) => line))].sort()
    const groups = lines.map((line) => {
      // one group for each line
      const group = document.createElement("optgroup")
      group.label = `Line ${line}`
      group.append(...stationsInOrder(this.map, line).map((name) => new Option(name, name)))
      return group
    })
    // after the first choice, which is the empty one
    this.picker.replaceChildren(this.picker.options[0], ...groups)
  }

  // closes the box and goes back to the list
  private close(): void {
    this.show(null)
    this.picker.focus()
  }

  // opens a station, or closes the box with null
  private show(station: string | null): void {
    this.open = station
    // keep the list the same as the map, a station on two lines is already right if it was picked
    if (this.picker.value !== (station ?? "")) this.picker.value = station ?? ""
    this.panel.hidden = station === null
    // the arrivals come with the next tick, so do one now
    this.tick()
    // the map starts moving together with the box, now that we know how high it is
    this.makeRoom()
    this.view.select(station)
  }

  // the map moves away from the box, up on phones and to the left on wide screens
  private makeRoom(): void {
    const { offsetHeight, offsetWidth } = this.panel
    if (!this.open) this.view.setCovered(0, 0)
    // the box already covers the lines, so only the rest of it takes more room
    else if (this.narrow.matches) this.view.setCovered(offsetHeight - part("strip").offsetHeight, 0)
    // and some space around it
    else this.view.setCovered(0, offsetWidth + 24)
  }

  // shows newer data
  update(data: LiveData): void {
    this.data = data
    this.tick()
  }

  // counts the minutes down, app.ts calls this every second
  tick(): void {
    if (!this.open) return
    setText("panel-name", this.open)
    refill("panel-trains", sayStation(this.map, this.data, this.open, Date.now()), (direction) => {
      // one block for each direction
      const block = document.createElement("li")
      // only the parts that say something
      if (direction.title) block.append(make("h3", direction.title))
      if (direction.trains) block.append(make("p", direction.trains, "trains"))
      if (direction.why) block.append(make("p", direction.why, "why"))
      for (const words of [direction.often, direction.trip]) if (words) block.append(make("p", words, "often"))
      return block
    })
  }
}
