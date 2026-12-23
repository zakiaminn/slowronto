/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * city_map.ts
 * The stations and tracks from our server, and where they go on the grid
 */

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

// what the server sends: the stations, and tracks like ["1", "King", "Union"]
export interface CityMap {
  stations: Station[]
  tracks: [line: string, from: string, to: string][]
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
