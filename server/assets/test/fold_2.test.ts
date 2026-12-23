/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * fold_2.test.ts
 * Part 2 of 3 of the fold test, 300 random delays in total, split up so they run at the same time
 */

import { test } from "node:test"
import { checkFolds } from "./random_delays.ts"

test("100 random delays never fold the map, part 2", () => {
  // each part has its own random delays
  checkFolds(2027, 100)
})
