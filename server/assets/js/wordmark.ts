/* Code Created by: Zaki Amin Ahmad
 * December 27, 2026
 * wordmark.ts
 * Draws the name, it gets more and wider o's when a line is slow, so slow takes up more room
 */

import { LETTERS, STEPS, WIDE_O } from "./letters.ts"
import { COLOURS, smooth, SWELL_TIME } from "./look.ts"

// the most o's we add
const MOST = 8
// the S is a bit bigger, so it is as high as the l
const BIG_S = 1.15
// when one line makes the name smaller than this share of its normal size, two lines look better
const TOO_SMALL = 0.72
// how high the l is, and how far two lines are apart, both as a share of the size
const TALL = 0.8
const NEXT_LINE = 0.95

// one letter: how big it is and where it starts
export interface Letter {
  text: string
  size: number
  x: number
  // 0 for the first line and 1 for the second one
  line: number
  // true for the o's that show how slow it is, the two in "wronto" never change
  swells: boolean
  // how wide it is, from 0 for normal to 1 for the widest
  wide: number
  // how much room it takes
  room: number
}

// how many o's to add, from 0 when all is well up to 8 when a line takes twice as long or worse
export function extraFor(worst: number): number {
  return Math.round(MOST * Math.min(1, Math.max(0, worst - 1)))
}

// finds the size and place of every letter, so the name fits in this much room
// normal is the size when all is well, and the name never gets bigger than that
// extra does not have to be a whole number, a new o grows from nothing while the name stretches
export function layoutName(extra: number, room: number, normal: number): Letter[] {
  const os = Array.from({ length: 1 + Math.ceil(extra) }, (_, i) => {
    // the newest o is still growing
    const scale = i === 0 ? 1 : Math.min(1, extra - i + 1)
    // the ones in the middle are the widest, and the first one starts out normal
    const wide = Math.min(1, extra) * Math.sin(Math.PI * Math.min(1, (i + 0.5) / (1 + extra)))
    return { text: "o", swells: true, scale, wide, room: (LETTERS.o.room + (WIDE_O.room - LETTERS.o.room) * wide) / STEPS }
  })
  const plain = (text: string) => ({ text, swells: false, scale: text === "S" ? BIG_S : 1, wide: 0, room: LETTERS[text].room / STEPS })
  const letters = [..."Sl"].map(plain).concat(os, [..."wronto"].map(plain))
  // how long some letters are together when the size is 1
  const long = (some: typeof letters) => some.reduce((sum, letter) => sum + letter.room * letter.scale, 0)

  // try one line first
  let size = Math.min(normal, room / long(letters))
  let split = letters.length
  if (size < normal * TOO_SMALL) {
    // break between two o's, where the longest line is as short as it gets
    const longest = (at: number) => Math.max(long(letters.slice(0, at)), long(letters.slice(at)))
    // the first o is letter 2, so the second line can start at letter 3
    for (let at = 3; at < 2 + os.length; at++) if (split === letters.length || longest(at) < longest(split)) split = at
    if (split < letters.length) size = Math.min(normal, room / longest(split))
  }

  let x = 0
  return letters.map(({ text, swells, scale, wide, room }, i) => {
    // the second line starts at the left again
    if (i === split) x = 0
    const letter = { text, size: size * scale, x, line: i < split ? 0 : 1, swells, wide, room: room * size * scale }
    x += letter.room
    return letter
  })
}

// mixes two colours, 0 gives the first one and 1 the second one
function mix(from: string, to: string, t: number): string {
  // two hex digits at a time: red, green and blue
  const part = (colour: string, i: number) => parseInt(colour.slice(1 + i * 2, 3 + i * 2), 16)
  return `rgb(${[0, 1, 2].map((i) => Math.round(part(from, i) + (part(to, i) - part(from, i)) * t)).join(" ")})`
}

// the outline of an o between the normal one and the widest one
// both have the same steps, so every number goes the same part of the way
export function outlineO(wide: number): string {
  const widest = WIDE_O.shape.split(" ")
  // the letters M, Q and Z are the same in both
  const step = (part: string, i: number) => (/[A-Z]/.test(part) ? part : `${Number(part) + (Number(widest[i]) - Number(part)) * wide}`)
  return LETTERS.o.shape.split(" ").map(step).join(" ")
}

// how high the name is with all its lines
export function heightOf(letters: Letter[], normal: number): number {
  const last = letters[letters.length - 1]
  return normal * TALL + last.line * last.size * NEXT_LINE
}

// draws the name with its top left corner here, and gives back how high it is
export function drawName(pen: CanvasRenderingContext2D, x: number, y: number, room: number, normal: number, extra: number): number {
  const letters = layoutName(extra, room, normal)
  // the o's get hot like the slow part of the map
  const hot = mix(COLOURS.text, COLOURS.hot, Math.min(1, extra))
  for (const letter of letters) {
    pen.save()
    // go to where the letter stands, both lines keep the same distance from the top while the size changes
    pen.translate(x + letter.x, y + normal * TALL + letter.line * letters[letters.length - 1].size * NEXT_LINE)
    // the outlines count up from the line, and the screen counts down
    pen.scale(letter.size / STEPS, -letter.size / STEPS)
    pen.fillStyle = letter.swells ? hot : COLOURS.text
    pen.fill(new Path2D(letter.swells ? outlineO(letter.wide) : LETTERS[letter.text].shape))
    pen.restore()
  }
  return heightOf(letters, normal)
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
    // draw again when the screen changes size
    new ResizeObserver(() => this.plan()).observe(canvas)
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
    const width = this.canvas.clientWidth
    // app.css decides how big the calm name is
    const normal = parseFloat(getComputedStyle(this.canvas).fontSize)
    // make room for a second line right away, so the words under it move once and not in every frame
    const height = Math.ceil(heightOf(layoutName(Math.max(this.goal, this.now), width, normal), normal)) + 1
    this.canvas.style.height = `${height}px`
    // changing the size also clears it
    const pixels = Math.min(3, window.devicePixelRatio || 1)
    this.canvas.width = Math.round(width * pixels)
    this.canvas.height = Math.round(height * pixels)
    // every browser we support has this
    const pen = this.canvas.getContext("2d") as CanvasRenderingContext2D
    pen.scale(pixels, pixels)
    drawName(pen, 0, 0, width, normal, this.now)
    // keep going until it is there
    if (t < 1) this.plan()
  }
}
