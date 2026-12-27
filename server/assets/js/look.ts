/* Code Created by: Zaki Amin Ahmad
 * December 24, 2026
 * look.ts
 * The colours and letters of everything we draw, app.css has the same ones for the page
 */

// Toronto at night: green land, a dark lake and light tracks, hot is only ever used for slow
export const COLOURS = {
  // land outside the city
  outside: "#26332d",
  // the city
  city: "#36473d",
  // the lake
  lake: "#13242b",
  // the streets
  street: "#6f8575",
  // the lights of buses and streetcars
  vehicle: "#e9dfc0",
  // the subway
  track: "#fbf3df",
  text: "#fbf3df",
  // the names of the parts of the city, and of the lake
  place: "#b3c3b4",
  water: "#7ba0ae",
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
