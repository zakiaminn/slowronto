/* Code Created by: Zaki Amin Ahmad
 * December 27, 2026
 * look.test.ts
 * Checks that the page and the map use the same colours, and that the words are easy to read on them
 */

import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { test } from "node:test"
import { COLOURS } from "../js/look.ts"

// the colours at the top of app.css, by name
const css = readFileSync(new URL("../css/app.css", import.meta.url), "utf8")
const page = Object.fromEntries([...css.matchAll(/--(\w+): (#[0-9a-f]{6});/g)].map(([, name, colour]) => [name, colour]))

// how bright a colour looks, from 0 to 1, this is the recipe of the web accessibility rules
function brightness(colour: string): number {
  const [red, green, blue] = [1, 3, 5].map((i) => {
    const part = parseInt(colour.slice(i, i + 2), 16) / 255
    return part <= 0.04045 ? part / 12.92 : ((part + 0.055) / 1.055) ** 2.4
  })
  return 0.2126 * red + 0.7152 * green + 0.0722 * blue
}

// how much two colours differ, from 1 to 21
function contrast(a: string, b: string): number {
  const [dark, light] = [brightness(a), brightness(b)].sort((x, y) => x - y)
  return (light + 0.05) / (dark + 0.05)
}

test("the page and the map have the same colours", () => {
  const { lake, outside, city, text, hot } = COLOURS
  assert.deepEqual([page.lake, page.land, page.city, page.text, page.hot], [lake, outside, city, text, hot])
})

test("words are easy to read on every colour they are on", () => {
  // black on white is the most there is
  assert.ok(Math.abs(contrast("#000000", "#ffffff") - 21) < 0.01)
  for (const under of [page.lake, page.land, page.city]) {
    // the rules ask for 4.5 for normal words, and 3 for big ones and for lines
    assert.ok(contrast(page.text, under) >= 4.5)
    assert.ok(contrast(page.quiet, under) >= 4.5)
    assert.ok(contrast(page.hot, under) >= 3)
  }
  // the names of the parts of the city and of the lake
  assert.ok(contrast(COLOURS.place, COLOURS.city) >= 4.5)
  assert.ok(contrast(COLOURS.water, COLOURS.lake) >= 4.5)
})
