/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * city_map.ts
 * The stations and tracks from our server, and where they go on the grid
 */

import type { Delay, Vehicle } from "./live_data.ts"
import type { Point, Track } from "./warp.ts"
import { COLUMNS, ROWS } from "./warp.ts"

// one station
export interface Station {
  // its name
  name: string
  // how far north and east it is
  lat: number
  lon: number
}

// what the server sends: the number of the schedule it comes from, the stations, tracks like ["1", "King", "Union"],
// and platforms like ["13816", "Union", "1", "Finch"], where the last one is where trains go
export interface CityMap {
  schedule: number
  stations: Station[]
  tracks: [line: string, from: string, to: string][]
  platforms: [id: string, station: string, line: string, toward: string][]
}

// the middle of the city, which goes in the middle of the grid
const MIDDLE_LAT = 43.718
const MIDDLE_LON = -79.3775
// how many km one degree is, going east gets shorter the further north you are
const KM_PER_LAT = 111.13
const KM_PER_LON = 111.32 * Math.cos((MIDDLE_LAT * Math.PI) / 180)

// turns a place on Earth into km on the grid
export function toGrid(lat: number, lon: number): Point {
  // east is right and north is up
  return {
    x: (COLUMNS - 1) / 2 + (lon - MIDDLE_LON) * KM_PER_LON,
    y: (ROWS - 1) / 2 - (lat - MIDDLE_LAT) * KM_PER_LAT,
  }
}

// turns the short numbers of buses and streets into km on the grid
export function shortToGrid(north: number, east: number): Point {
  return toGrid(43 + north / 10_000, -80 + east / 10_000)
}

// how far the streets of Toronto are turned away from north
const TURN = (17 * Math.PI) / 180
const [COS, SIN] = [Math.cos(TURN), Math.sin(TURN)]

// turns a place on the grid the way people here see the city, with Yonge going up and Bloor going across
// only the drawing uses this, the grid and the math that swells it still have north at the top
export function turned({ x, y }: Point): Point {
  return { x: x * COS - y * SIN, y: x * SIN + y * COS }
}

// finds a bus or streetcar on the grid
export function vehicleToGrid([, north, east]: Vehicle): Point {
  return shortToGrid(north, east)
}

// turns the map from the server into track pieces, in the same order
export function toTracks(map: CityMap): Track[] {
  // look up stations by name
  const places = new Map(map.stations.map((station) => [station.name, toGrid(station.lat, station.lon)]))
  // find both ends of each piece, a missing station is a mistake in the data
  const find = (name: string) => {
    const place = places.get(name)
    if (!place) throw new Error(`the map has no station called ${name}`)
    return place
  }
  return map.tracks.map(([, from, to]) => ({ from: find(from), to: find(to) }))
}

// finds the track pieces between two stations on one line, in order, by their place in map.tracks
export function piecesBetween(map: CityMap, line: string, from: string, to: string): number[] {
  // the pieces that lead to each station we reached
  const routes = new Map<string, number[]>([[from, []]])
  // stations we still have to look around from
  const waiting = [from]
  // go one station further each time, so the first way we find is the shortest
  for (const here of waiting) {
    // we got there
    if (here === to) break
    map.tracks.forEach(([trackLine, a, b], index) => {
      // only use this line, and only pieces that touch this station
      if (trackLine !== line || (a !== here && b !== here)) return
      // the station on the other end
      const next = a === here ? b : a
      // we have already been there
      if (routes.has(next)) return
      // remember how we got there
      routes.set(next, [...(routes.get(here) ?? []), index])
      waiting.push(next)
    })
  }
  // an empty list means there is no way
  return routes.get(to) ?? []
}

// how many times slower than normal each track piece is, in the same order as map.tracks
export function trackSlowness(map: CityMap, delays: Delay[]): Float64Array {
  // no delay is 1
  const slowness = new Float64Array(map.tracks.length).fill(1)
  for (const delay of delays) {
    // when two delays overlap the worst one wins, both directions share a track
    for (const piece of piecesBetween(map, delay.line, delay.from, delay.to)) {
      slowness[piece] = Math.max(slowness[piece], delay.slowness)
    }
  }
  return slowness
}

// finds the stations at the ends of a line, these have only one track
export function lineEnds(map: CityMap, line: string): string[] {
  // every time a station shows up on this line
  const names = map.tracks.flatMap(([trackLine, a, b]) => (trackLine === line ? [a, b] : []))
  // keep the ones that show up once
  return names.filter((name) => names.indexOf(name) === names.lastIndexOf(name)).sort()
}

// lists the stations of a line in the order trains visit them
export function stationsInOrder(map: CityMap, line: string): string[] {
  const tracks = map.tracks.filter(([trackLine]) => trackLine === line)
  // start at one end, or anywhere if the line has no end
  const start = lineEnds(map, line)[0] ?? tracks[0]?.[1]
  if (start === undefined) return []
  // go one station further each time
  const order = [start]
  for (const here of order) {
    for (const [, a, b] of tracks) {
      // the other end of a track that touches this station
      const next = a === here ? b : b === here ? a : null
      if (next !== null && !order.includes(next)) order.push(next)
    }
  }
  return order
}
