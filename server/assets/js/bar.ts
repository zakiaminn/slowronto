/* Code Created by: Zaki Amin Ahmad
 * December 27, 2026
 * bar.ts
 * The bar of each line: it gets longer and thicker when the line is slow, like the map does
 */

import { make } from "./page.ts"

// how a line looks, the shape says the same as the colour
// fine is a line, slow is longer and thicker, stopped has gaps, closed is empty and unknown is dots
export type Look = "fine" | "slow" | "stopped" | "closed" | "unknown"

// what the strip needs to know about a line
export interface BarRow {
  line: string
  short: string
  look: Look
  slowness: number
}

// how long the bar is, from 1 when all is well to 3 when the line is three times slower or stopped
export function lengthOf(look: Look, slowness: number): number {
  // only problems we measured or the TTC told us about make it longer
  if (look !== "slow" && look !== "stopped") return 1
  return Math.min(3, Math.max(1, slowness))
}

// makes the bar for the list, the words beside it say the same so screen readers skip it
export function bar(look: Look, slowness: number): HTMLElement {
  const drawing = make("span", "", `bar ${look}`)
  drawing.setAttribute("aria-hidden", "true")
  // app.css makes it this many times longer
  drawing.style.setProperty("--long", String(lengthOf(look, slowness)))
  return drawing
}

// makes one place in the strip, it links to the line in the list
function makeCell(line: string): HTMLElement {
  const link = document.createElement("a")
  link.href = `#line-${line}`
  link.append(bar("unknown", 1), make("span", `Line ${line}`, "name"), make("span", "", "short"))
  const cell = document.createElement("li")
  cell.append(link)
  return cell
}

// shows every line in the strip
// the places stay the same and only change, so a bar can grow and the keyboard does not lose its spot
export function fillStrip(strip: HTMLElement, rows: BarRow[]): void {
  // make the places again only when there are other lines
  const names = rows.map(({ line }) => line).join()
  if (strip.dataset.lines !== names) {
    strip.replaceChildren(...rows.map(({ line }) => makeCell(line)))
    strip.dataset.lines = names
  }
  for (const [i, { short, look, slowness }] of rows.entries()) {
    const cell = strip.children[i] as HTMLElement
    const [drawing, , words] = (cell.firstElementChild as HTMLElement).children
    // the whole place gets wider, and the bar fills it
    cell.style.flexGrow = String(lengthOf(look, slowness))
    drawing.className = `bar ${look}`
    // changing words that are the same would make screen readers say them again
    if (words.textContent !== short) words.textContent = short
  }
}
