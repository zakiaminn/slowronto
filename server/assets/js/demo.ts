/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * demo.ts
 * Made-up delays for showing what the map does, always labelled as made up
 */

import type { Delay } from "./live_data.ts"

// the delays you can ask for in the address, like ?demo=line1
const DEMOS: Record<string, Delay[]> = {
  // this trip is normally 19 minutes with the wait, so 3 times as long adds about 39
  line1: [{ kind: "slow", line: "1", from: "Eglinton", to: "Union", slowness: 3, minutes: 39 }],
}

// finds the demo in the address, or null for the real map
export function demoFrom(search: string): Delay[] | null {
  // read the part after ?demo=
  const name = new URLSearchParams(search).get("demo") ?? ""
  // ignore names we do not have
  return Object.hasOwn(DEMOS, name) ? DEMOS[name] : null
}
