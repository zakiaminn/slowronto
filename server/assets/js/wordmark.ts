/* Code Created by: Zaki Amin Ahmad
 * December 24, 2026
 * wordmark.ts
 * Draws the name, its o's swell and push the other letters aside like the map does
 */

import { COLOURS, FONT, smooth, SWELL_TIME, whenLettersLoad } from "./look.ts"

// the most o's we add
const MOST = 6
// how much bigger the o in the middle gets
const BULGE = 1.15
// how much longer the whole name gets when there is room
const LONGER = 0.45
// how high a small letter is, as a share of its size
const SMALL_LETTER = 0.515

// one letter: how big it is, and where it starts
export interface Letter {
  text: string
  size: number
  x: number
  // how swollen it is, from 0 to 1
  heat: number
}

// how many o's to add, from 0 when all is well up to 6 when a line takes twice as long or worse
export function extraFor(worst: number): number {
  return Math.round(MOST * Math.min(1, Math.max(0, worst - 1)))
}

// finds the size and place of every letter, so the name is exactly this wide
// extra does not have to be a whole number, a new o grows from nothing while the name stretches
export function layoutName(extra: number, width: number, measure: (letter: string) => number): Letter[] {
  // how strong the bulge is right now
  const bulge = BULGE * (extra / MOST)
  const os = Array.from({ length: 1 + Math.ceil(extra) }, (_, i) => {
    // the newest o is still growing
    const born = i === 0 ? 1 : Math.min(1, extra - i + 1)
    // the ones in the middle are the biggest
    const hump = Math.sin(Math.PI * Math.min(1, (i + 0.5) / (1 + extra)))
    return { text: "o", scale: born * (1 + bulge * hump), heat: (bulge / BULGE) * hump }
  })
  const plain = (text: string) => ({ text, scale: 1, heat: 0 })
  const letters = [..."Sl"].map(plain).concat(os, [..."wronto"].map(plain))
  // the size that makes it fit, the bigger the o's the smaller the rest
  const size = width / letters.reduce((sum, { text, scale }) => sum + measure(text) * scale, 0)
  let x = 0
  return letters.map(({ text, scale, heat }) => {
    const letter = { text, size: size * scale, x, heat }
    x += measure(text) * letter.size
    return letter
  })
}

// mixes two colours, 0 gives the first one and 1 the second one
function mix(from: string, to: string, t: number): string {
  // two hex digits at a time: red, green and blue
  const part = (colour: string, i: number) => parseInt(colour.slice(1 + i * 2, 3 + i * 2), 16)
  return `rgb(${[0, 1, 2].map((i) => Math.round(part(from, i) + (part(to, i) - part(from, i)) * t)).join(" ")})`
}

// draws the name from the left, y is the middle of the small letters, and room is as wide as it may get
export function drawName(pen: CanvasRenderingContext2D, x: number, y: number, calm: number, room: number, extra: number): void {
  const width = Math.min(room, calm * (1 + LONGER * (extra / MOST)))
  // measure big letters, small ones are rounded
  pen.font = `700 100px ${FONT}`
  const measure = (letter: string) => pen.measureText(letter).width / 100
  pen.textAlign = "left"
  pen.textBaseline = "alphabetic"
  for (const letter of layoutName(extra, width, measure)) {
    pen.font = `700 ${letter.size}px ${FONT}`
    // the o's get hot like the slow part of the map
    pen.fillStyle = mix(COLOURS.text, COLOURS.hot, letter.heat)
    // every letter has the same middle, so a big o grows up and down
    pen.fillText(letter.text, x + letter.x, y + (letter.size * SMALL_LETTER) / 2)
  }
}

// the name on the page
export class NameView {
  private readonly canvas: HTMLCanvasElement
  // how many extra o's there are right now, where we came from and where we are going
  private now = 0
  private before = 0
  private goal = 0
  // when the last change started
  private changedAt = -Infinity
  // true while a frame is planned
  private planned = false
  // true when the person asked for less motion
  private readonly still = window.matchMedia("(prefers-reduced-motion: reduce)")

  constructor(canvas: HTMLCanvasElement) {
    this.canvas = canvas
    // draw again when the screen changes size, and when our letters are here
    new ResizeObserver(() => this.plan()).observe(canvas)
    whenLettersLoad(() => this.plan())
  }

  // stretches the name for how slow the worst line is
  setWorst(worst: number): void {
    const goal = extraFor(worst)
    // this runs every second, and most of the time nothing is new
    if (goal === this.goal) return
    this.before = this.now
    this.goal = goal
    this.changedAt = performance.now()
    this.plan()
  }

  // asks for one new frame, asking twice still gives one
  private plan(): void {
    if (this.planned) return
    this.planned = true
    requestAnimationFrame((time) => {
      this.planned = false
      this.frame(time)
    })
  }

  // makes one frame
  private frame(time: number): void {
    const t = this.still.matches ? 1 : Math.min(1, Math.max(0, (time - this.changedAt) / SWELL_TIME))
    this.now = this.before + (this.goal - this.before) * smooth(t)
    const { clientWidth: width, clientHeight: height } = this.canvas
    // changing the size also clears it
    const pixels = Math.min(3, window.devicePixelRatio || 1)
    this.canvas.width = Math.round(width * pixels)
    this.canvas.height = Math.round(height * pixels)
    // every browser we support has this
    const pen = this.canvas.getContext("2d") as CanvasRenderingContext2D
    pen.scale(pixels, pixels)
    // the height decides how big the calm name is, the l is the highest letter and needs the most room
    drawName(pen, 0, height * 0.56, Math.min(width, height * 4.55), width, this.now)
    // keep going until it is there
    if (t < 1) this.plan()
  }
}
