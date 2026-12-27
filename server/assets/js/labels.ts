/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * labels.ts
 * Finds a place for words on the map where they do not cover the tracks or other words
 */

import type { Point } from "./warp.ts"

// a box around some words, x and y are its middle
export type Box = { x: number; y: number; width: number; height: number }
// where words can go around a place, a corner starts or ends right above or below it
export type Side =
  | "above"
  | "below"
  | "right"
  | "left"
  | "above left"
  | "above right"
  | "below left"
  | "below right"

// one piece of track under words is as bad as covering this many square pixels of other words
const TRACK = 50

// every box the words could go in, the ones we like best come first and the ones further away last
export function boxesAround(at: Point, sides: Side[], gap: number, width: number, height: number): Box[] {
  return [gap, gap * 1.7].flatMap((away) =>
    sides.map((side) => {
      const down = side.startsWith("below") ? away : side.startsWith("above") ? -away : 0
      // words that are not in the middle move over by half of their width, and straight beside a place also by the gap
      const over = width / 2 + (down === 0 ? away : 0)
      const across = side.endsWith("right") ? over : side.endsWith("left") ? -over : 0
      return { x: at.x + across, y: at.y + down, width, height }
    }),
  )
}

// how many square pixels two boxes share
function shared(a: Box, b: Box): number {
  // how far they reach into each other, a small box can be all the way inside a big one
  const across = Math.min(a.width, b.width, (a.width + b.width) / 2 - Math.abs(a.x - b.x))
  const down = Math.min(a.height, b.height, (a.height + b.height) / 2 - Math.abs(a.y - b.y))
  return across > 0 && down > 0 ? across * down : 0
}

// true if a box does not cover any other words
export function isFree(box: Box, words: Box[]): boolean {
  return words.every((other) => shared(box, other) === 0)
}

// true if a box does not cover any tracks
export function isOffTrack(box: Box, track: Point[]): boolean {
  return !track.some(({ x, y }) => Math.abs(x - box.x) < box.width / 2 && Math.abs(y - box.y) < box.height / 2)
}

// how far a box is from the closest of some places, 0 when one is inside it
export function distanceTo(box: Box, places: Point[]): number {
  const gaps = places.map(({ x, y }) =>
    Math.hypot(Math.max(0, Math.abs(x - box.x) - box.width / 2), Math.max(0, Math.abs(y - box.y) - box.height / 2)),
  )
  return Math.min(...gaps)
}

// the box that covers the least, and the first one of those when there are more
export function clearest(boxes: Box[], words: Box[], track: Point[]): Box {
  // how bad a box is
  const cost = (box: Box) =>
    words.reduce((sum, other) => sum + shared(box, other), 0) +
    TRACK * track.filter(({ x, y }) => Math.abs(x - box.x) < box.width / 2 && Math.abs(y - box.y) < box.height / 2).length
  let best = boxes[0]
  let least = cost(best)
  for (const box of boxes.slice(1)) {
    const now = cost(box)
    if (now < least) [best, least] = [box, now]
  }
  return best
}
