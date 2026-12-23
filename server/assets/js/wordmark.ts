/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * wordmark.ts
 * Stretches the name when the city is slow
 */

// repeats the first o, from 1 when all is well up to 9 when a line takes twice as long or worse
export function wordmark(worst: number): string {
  // how many extra ones to add
  const extra = Math.round(8 * Math.min(1, Math.max(0, worst - 1)))
  return `Sl${"o".repeat(1 + extra)}wronto`
}
