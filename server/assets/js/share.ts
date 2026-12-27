/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * share.ts
 * Makes a picture of the map with the name, the sentence and the time, and shares or saves it
 */

import { COLOURS, FONT } from "./look.ts"
import type { MapView } from "./map_view.ts"
import { drawName, extraFor, heightOf, layoutName } from "./wordmark.ts"

// the picture is 4 wide and 5 high, which fits in most apps, and twice as sharp as this
const WIDTH = 540
const HEIGHT = 675
// the space around the words
const EDGE = 26
// how big the calm name is
const NAME = 62
// the letters of the sentence, and how far apart its lines are
const SENTENCE = `600 26px ${FONT}`
const LINE = 31
// everything is in Toronto time, even when the phone is somewhere else
const ZONE = "America/Toronto"

// the words that go on a picture
export interface PictureWords {
  // how slow the worst line is, the name stretches for it
  worst: number
  // the sentence under it
  sentence: string
  // true for demos
  madeUp: boolean
  // when it was made
  time: Date
}

// says the time, like "Wednesday, December 23 at 7:12 a.m."
export function sayTime(time: Date): string {
  const day = time.toLocaleDateString("en-CA", { weekday: "long", month: "long", day: "numeric", timeZone: ZONE })
  const clock = time.toLocaleTimeString("en-CA", { hour: "numeric", minute: "2-digit", timeZone: ZONE })
  // some browsers use a special space that looks odd in some fonts
  return `${day} at ${clock}`.replace(/\s/g, " ")
}

// a file name with the time in it, like slowronto-2026-12-23-0712.png
export function fileName(time: Date): string {
  // Swedish dates look like 2026-12-23 07:12, which sorts well
  const text = time.toLocaleString("sv-SE", { dateStyle: "short", timeStyle: "short", timeZone: ZONE })
  return `slowronto-${text.replace(":", "").replace(/\s/, "-")}.png`
}

// cuts a sentence into lines that fit, measure says how wide some words are
export function wrap(sentence: string, width: number, measure: (words: string) => number): string[] {
  const lines: string[] = []
  for (const word of sentence.split(" ")) {
    const line = lines.at(-1)
    // add the word to the last line if there is room, or start a new line
    if (line !== undefined && measure(`${line} ${word}`) <= width) lines[lines.length - 1] = `${line} ${word}`
    else lines.push(word)
  }
  return lines
}

// the same number of lines, but all about as long, so the last one is not a single word
export function balance(sentence: string, width: number, measure: (words: string) => number): string[] {
  const { length } = wrap(sentence, width, measure)
  // make it narrower until it would need one more line, half as wide is always enough
  let best = width
  while (best > width / 2 && wrap(sentence, best - 5, measure).length === length) best -= 5
  return wrap(sentence, best, measure)
}

// draws the map and puts the words on it
export function makePicture(view: MapView, words: PictureWords): HTMLCanvasElement {
  const room = WIDTH - EDGE * 2
  const extra = extraFor(words.worst)
  // a long name takes two lines, so ask how high it is first
  const under = EDGE + heightOf(layoutName(extra, room, NAME), NAME)
  // a pen that only measures, because the map has to know how many lines the sentence takes
  const ruler = document.createElement("canvas").getContext("2d") as CanvasRenderingContext2D
  ruler.font = SENTENCE
  const lines = balance(words.sentence, room, (text) => ruler.measureText(text).width)
  // leave room for the words above the tracks, and for the time and the name of a station below them
  const above = under + 20 + lines.length * LINE + (words.madeUp ? 40 : 0)
  const canvas = view.picture(WIDTH, HEIGHT, above, 124)
  const pen = canvas.getContext("2d") as CanvasRenderingContext2D
  pen.textAlign = "left"
  pen.textBaseline = "alphabetic"
  // the name, the same as on the page
  drawName(pen, EDGE, EDGE, room, NAME, extra)
  pen.fillStyle = COLOURS.text
  let y = under + 38

  // say that a demo is made up, dark on light so nobody misses it
  if (words.madeUp) {
    pen.font = `700 17px ${FONT}`
    const note = "This delay is made up."
    pen.beginPath()
    pen.roundRect(EDGE, y - 20, pen.measureText(note).width + 20, 30, 6)
    pen.fill()
    pen.fillStyle = COLOURS.lake
    pen.fillText(note, EDGE + 10, y)
    pen.fillStyle = COLOURS.text
    y += 40
  }

  // the sentence
  pen.font = SENTENCE
  for (const line of lines) {
    pen.fillText(line, EDGE, y)
    y += LINE
  }

  // the time, and the small print
  pen.font = `700 17px ${FONT}`
  pen.fillText(sayTime(words.time), EDGE, HEIGHT - EDGE - 34)
  pen.font = `400 11.5px ${FONT}`
  pen.fillText("Not affiliated with the TTC.", EDGE, HEIGHT - EDGE - 15)
  pen.fillText("Contains information licensed under the Open Government Licence – Toronto.", EDGE, HEIGHT - EDGE)
  return canvas
}

// opens the share menu on phones, and saves a file on computers
// gives back what to tell the person, or nothing if they can already see what happened
export async function sharePicture(view: MapView, words: PictureWords): Promise<string> {
  // turn the drawing into a png
  const canvas = makePicture(view, words)
  const blob = await new Promise<Blob | null>((done) => canvas.toBlob(done, "image/png"))
  if (!blob) return "The picture could not be made. Try again."
  const file = new File([blob], fileName(words.time), { type: "image/png" })

  // phones and tablets have a share menu that people know
  const touch = window.matchMedia("(pointer: coarse)").matches
  if (touch && navigator.canShare?.({ files: [file] })) {
    try {
      await navigator.share({ files: [file] })
      return ""
    } catch (error) {
      // closing the menu is not a problem, anything else falls through to saving
      if (error instanceof DOMException && error.name === "AbortError") return ""
    }
  }

  // save it like a normal download
  const link = document.createElement("a")
  link.href = URL.createObjectURL(blob)
  link.download = file.name
  link.click()
  // give the browser time to start before cleaning up
  setTimeout(() => URL.revokeObjectURL(link.href), 60_000)
  // we cannot see if the person cancels, so do not say it is done
  return "Saving the picture."
}
