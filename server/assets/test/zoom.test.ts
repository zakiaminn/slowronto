/* Code Created by: Zaki Amin Ahmad
 * December 27, 2026
 * zoom.test.ts
 * Checks the math of going closer to the map
 */

import assert from "node:assert/strict"
import { test } from "node:test"
import { closerFor, follow, goTo, keepInside, MOST, WHOLE } from "../js/zoom.ts"
import type { Zoom } from "../js/zoom.ts"

// a phone with words at the top and buttons at the bottom, and the tracks between them
const FREE = { left: 0, right: 375, top: 180, bottom: 640 }
const TRACKS = { left: 34, right: 341, top: 270, bottom: 500 }

// where a place of the whole map is on the screen, and the other way around
const show = ({ by, x, y }: Zoom, place: { x: number; y: number }) => ({ x: place.x * by + x, y: place.y * by + y })
const under = ({ by, x, y }: Zoom, spot: { x: number; y: number }) => ({ x: (spot.x - x) / by, y: (spot.y - y) / by })
// the same up to a tiny rounding mistake
const same = (a: { x: number; y: number }, b: { x: number; y: number }) => assert.ok(Math.hypot(a.x - b.x, a.y - b.y) < 1e-6, `${JSON.stringify(a)} is not ${JSON.stringify(b)}`)

test("the spot under two fingers stays under them", () => {
  const start = { by: 2, x: -100, y: -250 }
  const from = { x: 200, y: 400, apart: 80 }
  const to = { x: 230, y: 380, apart: 200 }
  const zoom = follow(start, from, to)
  assert.equal(zoom.by, 5)
  same(under(start, from), under(zoom, to))
  // also at the limits, where the fingers go on but the map does not
  for (const apart of [1, 5000]) {
    const end = follow(start, from, { ...to, apart })
    assert.equal(end.by, apart === 1 ? 1 : MOST)
    same(under(start, from), under(end, to))
  }
})

test("a tap brings its spot to the middle of what is free", () => {
  const zoom = { by: 3, x: -200, y: -500 }
  const spot = { x: 90, y: 560 }
  same(show(goTo(zoom, spot, 6, FREE), under(zoom, spot)), { x: 187.5, y: 410 })
})

test("the whole city always comes back to its own place", () => {
  // no matter how far it was moved
  for (const x of [-900, 0, 900]) same(show(keepInside({ by: 1, x, y: -x }, TRACKS, FREE), { x: 50, y: 300 }), { x: 50, y: 300 })
  assert.deepEqual(WHOLE, { by: 1, x: 0, y: 0 })
})

test("the tracks never leave the screen, and every station can be moved into view", () => {
  for (const by of [1.2, 2, 5, MOST]) {
    // pushed as far as possible in every direction
    for (const [x, y] of [[-1e5, -1e5], [1e5, 1e5], [-1e5, 1e5], [1e5, -1e5]]) {
      const zoom = keepInside({ by, x, y }, TRACKS, FREE)
      const first = show(zoom, { x: TRACKS.left, y: TRACKS.top })
      const last = show(zoom, { x: TRACKS.right, y: TRACKS.bottom })
      assert.ok(first.x < FREE.right && first.y < FREE.bottom && last.x > FREE.left && last.y > FREE.top)
      // the side that was pulled in is on the screen
      if (x > 0) assert.ok(first.x > FREE.left)
      else assert.ok(last.x < FREE.right)
      if (y > 0) assert.ok(first.y > FREE.top)
      else assert.ok(last.y < FREE.bottom)
    }
    // a zoom that is fine stays the same
    const fine = keepInside({ by, x: 0, y: 0 }, TRACKS, FREE)
    assert.deepEqual(keepInside(fine, TRACKS, FREE), fine)
  }
})

test("a tap only goes closer when a finger covers two stations", () => {
  // 5 pixels apart downtown, far enough apart, and already as close as it gets
  assert.equal(closerFor(5, 1), 8.8)
  assert.equal(closerFor(14, 1), null)
  assert.equal(closerFor(5, MOST), null)
  // no other station near, and two stations in the same place
  assert.equal(closerFor(Infinity, 1), null)
  assert.equal(closerFor(0, 1), MOST)
})
