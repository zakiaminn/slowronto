/* Code Created by: Zaki Amin Ahmad
 * December 24, 2026
 * look.ts
 * The colours and letters of everything we draw, app.css has the same ones for the page
 */

// Toronto at night from above, hot is only ever used for slow
export const COLOURS = {
  // land outside the city
  outside: "#0b2031",
  // the city, a bit lighter downtown
  city: "#143447",
  downtown: "#1d4b60",
  // the lake, and the shallow water along the shore
  lake: "#061523",
  shore: "#3c8197",
  // the squares of 1 km, and the streets
  mesh: "#2b566c",
  street: "#4a8ca2",
  // the lights of buses and streetcars
  vehicle: "#f0e9cf",
  // the subway
  track: "#f6f3ea",
  text: "#f6f3ea",
  hot: "#ff5c7c",
}

// our letters, and what to use until they are here
export const FONT = '"National Park", system-ui, sans-serif'

// how long the city and the name take to swell or calm down, in milliseconds
export const SWELL_TIME = 1600

// starts slow, speeds up and slows down again
export const smooth = (t: number) => t * t * (3 - 2 * t)

// a drawing does not change by itself when the letters arrive, so this says when to draw it again
export function whenLettersLoad(then: () => void): void {
  // the drawing still works with other letters, so a problem here does not matter
  Promise.all([document.fonts.load(`400 16px ${FONT}`), document.fonts.load(`700 16px ${FONT}`)]).then(then, () => {})
}
