/* Code Created by: Zaki Amin Ahmad
 * December 27, 2026
 * zoom.ts
 * Going closer to the map: the math, and the fingers and the mouse that do it
 */

import type { Point } from "./warp.ts"

// how many times closer people can go
export const MOST = 10

// a place on the whole map goes to place * by + x or y
export interface Zoom {
  by: number
  x: number
  y: number
}

// the whole city
export const WHOLE: Zoom = { by: 1, x: 0, y: 0 }

// the sides of a part of the screen
export interface Area {
  left: number
  right: number
  top: number
  bottom: number
}

// two fingers: the spot between them, and how far they are apart
export interface Fingers extends Point {
  apart: number
}

const middle = ({ left, right, top, bottom }: Area): Point => ({ x: (left + right) / 2, y: (top + bottom) / 2 })
const between = (low: number, value: number, high: number) => Math.min(high, Math.max(low, value))

// zooms and moves so that the spot under the fingers stays under them
export function follow(zoom: Zoom, from: Fingers, to: Fingers): Zoom {
  const by = between(1, (zoom.by * to.apart) / from.apart, MOST)
  const more = by / zoom.by
  return { by, x: to.x - (from.x - zoom.x) * more, y: to.y - (from.y - zoom.y) * more }
}

// puts a spot of the screen in the middle of the free area, this much closer
export function goTo(zoom: Zoom, spot: Point, by: number, free: Area): Zoom {
  const { x, y } = middle(free)
  return { by, x: x - ((spot.x - zoom.x) / zoom.by) * by, y: y - ((spot.y - zoom.y) / zoom.by) * by }
}

// keeps the city in the free area, the whole city cannot move at all and close by it can move more
// city is where the tracks are on the whole map
export function keepInside(zoom: Zoom, city: Area, free: Area): Zoom {
  const { by } = zoom
  const centre = middle(free)
  // 0 for the whole city and almost 1 when we are very close
  const close = 1 - 1 / by
  const one = (moved: number, at: number, low: number, high: number, half: number) => {
    // the spot of the whole map that is in the middle now
    const spot = (at - moved) / by
    // the last station on each side can come almost to the middle, and not further
    const [first, last] = [Math.min(at, low) - half / by, Math.max(at, high) + half / by]
    return at - between(at + (first - at) * close, spot, at + (last - at) * close) * by
  }
  return {
    by,
    x: one(zoom.x, centre.x, city.left, city.right, (free.right - free.left) / 2),
    y: one(zoom.y, centre.y, city.top, city.bottom, (free.bottom - free.top) / 2),
  }
}

// how much closer to go so that two places this many pixels apart are easy to tap, or null when they already are
export function closerFor(apart: number, by: number): number | null {
  // closer than this and a finger covers both
  if (apart >= 14 || by >= MOST) return null
  return Math.min(MOST, (by * 44) / Math.max(1, apart))
}

// what the fingers and the mouse need from the map
export interface Zoomable {
  // true when we are closer than the whole city
  readonly isClose: boolean
  zoomWith(from: Fingers, to: Fingers): void
}

// listens for two fingers, for a pinch on a trackpad, and for dragging with a mouse
// one finger is left alone, so it still scrolls the page
export function listenForZoom(canvas: HTMLCanvasElement, map: Zoomable): void {
  // where the fingers were last time
  let last: Fingers | null = null
  const read = (event: TouchEvent): Fingers | null => {
    // only fingers on the map count
    const [a, b] = event.targetTouches
    if (!a || !b) return null
    const { left, top } = canvas.getBoundingClientRect()
    // never 0, because we divide by it
    const apart = Math.max(10, Math.hypot(a.clientX - b.clientX, a.clientY - b.clientY))
    return { x: (a.clientX + b.clientX) / 2 - left, y: (a.clientY + b.clientY) / 2 - top, apart }
  }
  const touch = (event: TouchEvent) => {
    const now = read(event)
    // the page is already scrolling, and the browser does not let us stop that
    if (!now || !event.cancelable) {
      last = null
      return
    }
    // no page zoom and no tap
    event.preventDefault()
    if (last && event.type === "touchmove") map.zoomWith(last, now)
    last = now
  }
  // passive false is what lets us stop the page from moving
  for (const name of ["touchstart", "touchmove", "touchend", "touchcancel"] as const) canvas.addEventListener(name, touch, { passive: false })

  // browsers say that a pinch on a trackpad is a wheel with control
  canvas.addEventListener(
    "wheel",
    (event) => {
      if (!event.ctrlKey) return
      event.preventDefault()
      const at = { x: event.offsetX, y: event.offsetY }
      map.zoomWith({ ...at, apart: 1 }, { ...at, apart: Math.exp(-between(-50, event.deltaY, 50) / 100) })
    },
    { passive: false },
  )

  // the mouse moves the map when we are close
  let start: Point | null = null
  let dragged = false
  canvas.addEventListener("pointerdown", (event) => {
    dragged = false
    if (event.pointerType !== "mouse" || event.button !== 0 || !map.isClose) return
    start = { x: event.offsetX, y: event.offsetY }
    // keep following it outside the map
    canvas.setPointerCapture(event.pointerId)
  })
  canvas.addEventListener("pointermove", (event) => {
    if (!start) return
    const now = { x: event.offsetX, y: event.offsetY }
    // a hand that shakes a bit is still a click
    if (!dragged && Math.hypot(now.x - start.x, now.y - start.y) < 4) return
    dragged = true
    map.zoomWith({ ...start, apart: 1 }, { ...now, apart: 1 })
    start = now
  })
  for (const name of ["pointerup", "pointercancel"] as const) canvas.addEventListener(name, () => (start = null))
  // the end of a drag is not a click on a station
  canvas.addEventListener(
    "click",
    (event) => {
      if (dragged) event.stopImmediatePropagation()
      dragged = false
    },
    { capture: true },
  )
}
