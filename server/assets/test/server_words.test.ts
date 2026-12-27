/* Code Created by: Zaki Amin Ahmad
 * December 27, 2026
 * server_words.test.ts
 * Checks that the browser says the same things as the server, words_test.exs checks the server with the same list
 */

import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { test } from "node:test"
import { addUpdate, nothingYet } from "../js/live_data.ts"
import type { Alert, Subway, Update } from "../js/live_data.ts"
import { otherAlerts, sayHeadline, sayLines } from "../js/words.ts"
import { map } from "./random_delays.ts"

// one thing that can happen, and what the page has to say then
interface Case {
  name: string
  ages: Update["ages"]
  lines: Subway["lines"]
  delays: Subway["delays"]
  alerts: Alert[]
  headline: string
  states: string[]
  alerts_said: string[][]
  others: string[]
}

// the list that both sides use
const cases = JSON.parse(readFileSync(new URL("../../test/fixtures/words.json", import.meta.url), "utf8")) as Case[]
// any moment works
const NOW = 1_000_000_000

test("the browser says the same as the server", () => {
  assert.ok(cases.length > 10)
  // the parts of the subway that these words do not need
  const { old_after, arrivals, gaps, smallest_delay, slowness, trips, schedule, guessing } = nothingYet()
  const rest = { arrivals, gaps, smallest_delay, slowness, trips, schedule, guessing }
  for (const { name, ages, lines, delays, alerts, headline, states, alerts_said, others } of cases) {
    // put it in like a message from the server
    const data = addUpdate(nothingYet(), { ages, old_after, alerts, subway: { ...rest, lines, delays } }, NOW)
    const list = sayLines(map, data, null, NOW)
    assert.equal(sayHeadline(data, NOW), headline, name)
    assert.deepEqual(list.map(({ state }) => state), states, name)
    assert.deepEqual(list.map(({ alerts }) => alerts), alerts_said, name)
    assert.deepEqual(otherAlerts(map, data), others, name)
  }
})
