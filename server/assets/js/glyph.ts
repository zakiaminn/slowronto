/* Code Created by: Zaki Amin Ahmad
 * December 24, 2026
 * glyph.ts
 * The small drawing next to each line: flat when all is well, a hump when it is slow, a gap when there are no trains
 */

// how a line looks, the shape says the same as the colour
export type Look = "fine" | "slow" | "stopped" | "unknown"

// the size of the drawing, and how high the line is
const WIDTH = 56
const HEIGHT = 20
const FLOOR = 16

// the shape of the hump, a slower line gets a higher one
export function hump(slowness: number): string {
  // from a small bump up to the full height at 3 times slower
  const high = 5 + 8 * Math.min(1, Math.max(0, (slowness - 1) / 2))
  const top = FLOOR - high
  return `M12 ${FLOOR}C20 ${FLOOR} 19 ${top} 28 ${top}S36 ${FLOOR} 44 ${FLOOR}`
}

// the pieces of each drawing, each with the style it gets in app.css
function pieces(look: Look, slowness: number): [style: string, path: string][] {
  const flat = `M2 ${FLOOR}H${WIDTH - 2}`
  if (look === "fine") return [["calm", flat]]
  if (look === "unknown") return [["faint", flat]]
  // the ends are fine and the middle is not
  const ends = `M2 ${FLOOR}H12M44 ${FLOOR}H${WIDTH - 2}`
  if (look === "slow") return [["calm", ends], ["hot", hump(slowness)]]
  // the track stops at two walls
  return [["calm", ends], ["hot", `M14 ${FLOOR - 7}V${FLOOR + 3}M42 ${FLOOR - 7}V${FLOOR + 3}`]]
}

// makes the drawing, the words beside it say the same so screen readers skip it
export function glyph(look: Look, slowness: number): SVGSVGElement {
  const picture = document.createElementNS("http://www.w3.org/2000/svg", "svg")
  picture.setAttribute("viewBox", `0 0 ${WIDTH} ${HEIGHT}`)
  picture.setAttribute("class", "glyph")
  picture.setAttribute("aria-hidden", "true")
  for (const [style, path] of pieces(look, slowness)) {
    const line = document.createElementNS("http://www.w3.org/2000/svg", "path")
    line.setAttribute("d", path)
    line.setAttribute("class", style)
    picture.append(line)
  }
  return picture
}
