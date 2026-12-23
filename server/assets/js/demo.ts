/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * demo.ts
 * Made-up delays for showing what the map does, always labelled as made up
 */

// a slow part of a line
export interface SlowStretch {
  // the line, and the stations at both ends
  line: string
  from: string
  to: string
  // how many times slower than normal it is
  ratio: number
  // how many extra minutes that adds
  minutes: number
}

// the delays you can ask for in the address, like ?demo=line1
const DEMOS: Record<string, SlowStretch[]> = {
  // this trip is normally 19 minutes with the wait, so 3 times as long adds about 39
  line1: [{ line: "1", from: "Eglinton", to: "Union", ratio: 3, minutes: 39 }],
}

// finds the demo in the address, or null for the real map
export function demoFrom(search: string): SlowStretch[] | null {
  // read the part after ?demo=
  const name = new URLSearchParams(search).get("demo") ?? ""
  // ignore names we do not have
  return Object.hasOwn(DEMOS, name) ? DEMOS[name] : null
}

// says a delay in one plain sentence
export function sayDelay({ line, from, to, minutes }: SlowStretch): string {
  return `Line ${line} is ${minutes} minute${minutes === 1 ? "" : "s"} slower than normal between ${from} and ${to}.`
}
