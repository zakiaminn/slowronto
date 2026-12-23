/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * page.ts
 * Small helpers that change the words on the page
 */

// finds a part of the page that has to be there
export function part<T extends HTMLElement = HTMLElement>(id: string): T {
  const element = document.getElementById(id)
  // a missing part is a mistake in the page
  if (!element) throw new Error(`the page has no part called ${id}`)
  return element as T
}

// changes the words of one part, only when they are different so screen readers stay quiet
export function setText(id: string, text: string): void {
  const element = part(id)
  if (element.textContent !== text) element.textContent = text
}

// makes one element with words in it, textContent keeps any code in the words from running
export function make(tag: string, text: string, className = ""): HTMLElement {
  const element = document.createElement(tag)
  element.textContent = text
  if (className) element.className = className
  return element
}

// what each part was filled with last time
const filled = new Map<string, string>()

// fills a part again only when its content changed, so nothing jumps while someone reads it
export function refill<T>(id: string, content: T[], build: (item: T) => HTMLElement): void {
  // the same content always makes the same text
  const text = JSON.stringify(content)
  if (filled.get(id) === text) return
  filled.set(id, text)
  part(id).replaceChildren(...content.map(build))
}
