/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * labels.test.ts
 * Checks that words on the map stay out of the way of tracks and other words
 */

import assert from "node:assert/strict"
import { test } from "node:test"
import { boxesAround, clearest, distanceTo, isFree, isOffTrack } from "../js/labels.ts"
import type { Side } from "../js/labels.ts"

// words of 60 by 16 pixels around the middle of a map
const at = { x: 200, y: 200 }
const around = (sides: Side[]) => boxesAround(at, sides, 14, 60, 16)

test("words go to the first side when nothing is in the way", () => {
  assert.deepEqual(clearest(around(["above", "below"]), [], []), { x: 200, y: 186, width: 60, height: 16 })
})

test("words beside a place start next to it", () => {
  const [right, left] = around(["right", "left"])
  // the edge of the words is 14 pixels away
  assert.equal(right.x - right.width / 2, 214)
  assert.equal(left.x + left.width / 2, 186)
})

test("words in a corner end right above or below the place", () => {
  const [left, right] = around(["above left", "below right"])
  assert.deepEqual([left.x + left.width / 2, left.y], [200, 186])
  assert.deepEqual([right.x - right.width / 2, right.y], [200, 214])
})

test("words move to the other side when other words are in the way", () => {
  const other = { x: 210, y: 180, width: 80, height: 20 }
  assert.equal(clearest(around(["above", "below"]), [other], []).y, 214)
})

test("words move off the tracks", () => {
  // a track that goes down from the place
  const track = [0, 5, 10, 15, 20].map((down) => ({ x: 200, y: 200 + down }))
  assert.equal(clearest(around(["below", "above"]), [], track).y, 186)
})

test("words go further away when every side is full", () => {
  const above = { x: 200, y: 186, width: 60, height: 6 }
  const below = { x: 200, y: 214, width: 60, height: 6 }
  const best = clearest(around(["above", "below"]), [above, below], [])
  assert.ok(Math.abs(best.y - 200) > 14)
})

test("words always get a place, even when there is no clear one", () => {
  const all = { x: 200, y: 200, width: 400, height: 400 }
  assert.ok(clearest(around(["above", "below"]), [all], []))
})

test("we can tell when words would cover other words", () => {
  const box = { x: 200, y: 200, width: 60, height: 16 }
  assert.ok(isFree(box, []))
  assert.ok(isFree(box, [{ ...box, y: 220 }]))
  assert.ok(!isFree(box, [{ ...box, x: 250 }]))
})

test("the name of a part of the city can tell that a track runs through it", () => {
  const box = { x: 200, y: 200, width: 60, height: 16 }
  assert.equal(isOffTrack(box, [{ x: 220, y: 204 }]), false)
  // right beside it is fine, and so is no track at all
  assert.equal(isOffTrack(box, [{ x: 231, y: 200 }, { x: 200, y: 209 }]), true)
  assert.equal(isOffTrack(box, []), true)
})

test("the distance from words to a place starts at their edge", () => {
  const box = { x: 200, y: 200, width: 60, height: 16 }
  // inside, beside, below, and at a corner
  assert.equal(distanceTo(box, [{ x: 210, y: 195 }]), 0)
  assert.equal(distanceTo(box, [{ x: 240, y: 200 }]), 10)
  assert.equal(distanceTo(box, [{ x: 200, y: 220 }]), 12)
  assert.equal(distanceTo(box, [{ x: 233, y: 212 }]), 5)
  // the closest one counts
  assert.equal(distanceTo(box, [{ x: 500, y: 500 }, { x: 240, y: 200 }]), 10)
})
