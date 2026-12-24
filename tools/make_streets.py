# Code Created by: Zaki Amin Ahmad
# December 24, 2026
# make_streets.py
# Makes the small file with the streets that the map draws, from the routes of buses and streetcars

# lets us read csv files
import csv
# lets us read text inside the zip
import io
# lets us read lists of numbers
import json
# lets us measure distances
import math
# lets us find text in a file
import re
# lets us read what was typed after the command
import sys
# lets us open the zip file
import zipfile
# lets us keep one list for each shape
from collections import defaultdict
# lets us skip repeated corners
from itertools import groupby
# lets us build file paths
from pathlib import Path

# lets us make lines
from shapely.geometry import LineString, Point, Polygon
# lets us join lines and find the closest spot on them
from shapely.ops import nearest_points, unary_union

# the file we make, and the one with the shape of the city
TARGET = Path(__file__).parent.parent / "server/assets/js/streets.ts"
OUTLINE = TARGET.parent / "city_outline.ts"
# streets this close to the edge of the city still count, in km
EDGE = 0.15
# how many km one degree is in Toronto, going east gets shorter the further north you are
KM_PER_LAT = 111.13
KM_PER_LON = 111.32 * math.cos(math.radians(43.718))
# routes closer together than this are the same street, in km
SAME = 0.09
# pieces shorter than this are left out, in km
SHORT = 0.35
# how much detail to drop, in km
DETAIL = 0.03


# turns lat and lon into km, so distances mean the same in every direction
def to_km(lat, lon):
    # north of 43 and east of -80 keeps the numbers small
    return ((lon + 80) * KM_PER_LON, (lat - 43) * KM_PER_LAT)


# turns km into the short numbers that buses use too, steps of 0.0001 degrees
def to_short(x, y):
    # north first and then east
    return (round(y / KM_PER_LAT * 10000), round(x / KM_PER_LON * 10000))


# reads one file inside the zip, one row at a time
def rows(archive, name):
    # open it as text, the first letter can be a hidden mark
    with archive.open(name) as file:
        # give back each row by its column names
        yield from csv.DictReader(io.TextIOWrapper(file, "utf-8-sig"))


# reads the shape of the city that make_city_outline.py made
def read_city():
    # the first list in the file, without the comma after the last ring
    text = re.search(r"CITY: number\[\]\[\] = (\[.*?\n\])", OUTLINE.read_text(), re.S).group(1)
    rings = json.loads(re.sub(r",\s*\]$", "]", text))
    # each ring is lat, lon, lat, lon and so on
    return unary_union([Polygon([to_km(lat, lon) for lat, lon in zip(ring[::2], ring[1::2])]).buffer(EDGE) for ring in rings])


# reads the path of every route
def read_routes(path):
    # open the schedule
    with zipfile.ZipFile(path) as archive:
        # the points of each shape, with their place in the line
        points = defaultdict(list)
        for row in rows(archive, "shapes.txt"):
            points[row["shape_id"]].append((int(row["shape_pt_sequence"]), float(row["shape_pt_lat"]), float(row["shape_pt_lon"])))
    # put the points in order and turn them into lines, dropping the detail makes the rest faster
    lines = [LineString([to_km(lat, lon) for _, lat, lon in sorted(shape)]).simplify(DETAIL / 2) for shape in points.values() if len(shape) > 1]
    # the longest first, so short routes only add what is new
    return sorted(lines, key=lambda line: -line.length)


# gives back all the separate lines of a shape
def parts(shape):
    # nothing left means no lines
    if shape.is_empty:
        return []
    # one line, or many of them
    return [part for part in getattr(shape, "geoms", [shape]) if part.geom_type == "LineString"]


# keeps every street once, even when many routes use it
def unique_streets(routes):
    # the streets so far, and the area around them
    streets, around = [], None
    for route in routes:
        # the parts of this route that are not on a street we have
        new = parts(route if around is None else route.difference(around))
        for piece in new:
            # tiny pieces are turns and stations
            if piece.length < SHORT:
                continue
            # connect both ends to the street they came from, so there are no gaps at corners
            ends = list(piece.coords)
            if streets:
                known = unary_union(streets)
                for place, spot in ((0, ends[0]), (len(ends), ends[-1])):
                    # the closest spot on the streets we have
                    close = nearest_points(known, Point(spot))[0]
                    if close.distance(Point(spot)) < SAME * 1.3:
                        ends.insert(place if place == 0 else len(ends), (close.x, close.y))
            streets.append(LineString(ends))
        # the next routes skip these streets
        if new:
            around = unary_union([piece.buffer(SAME) for piece in new] + ([around] if around is not None else []))
    # drop the extra detail at the end
    return [street.simplify(DETAIL) for street in streets]


# writes one street as a start and then small steps, small numbers make a small file
def write_street(street):
    # the short numbers of every corner, two corners in the same spot count as one
    corners = [spot for spot, _ in groupby(to_short(x, y) for x, y in street.coords)]
    # the first corner as it is
    numbers = list(corners[0])
    for before, after in zip(corners, corners[1:]):
        # how far north and east the next one is
        numbers += [after[0] - before[0], after[1] - before[1]]
    # one list of numbers
    return "[" + ",".join(map(str, numbers)) + "]"


# makes the file
def main():
    # the schedule with the buses and streetcars, from Toronto Open Data
    source = sys.argv[1] if len(sys.argv) > 1 else "schedule/surfacegtfs.zip"
    # all routes inside the city, some of them go further
    city = read_city()
    routes = [part for route in read_routes(source) for part in parts(route.intersection(city))]
    # every street once
    streets = unique_streets(sorted(routes, key=lambda line: -line.length))
    # put the file together, one street on each line
    text = f"""/* Code Created by: Zaki Amin Ahmad
 * December 24, 2026
 * streets.ts
 * The streets with a bus or streetcar, made by tools/make_streets.py from the TTC schedule on Toronto Open Data
 */

// each list starts with how far north of 43 and east of -80 degrees it is in steps of 0.0001 degrees
// after that come the steps to each next corner
export const STREETS: number[][] = [
  {(","+chr(10)+"  ").join(map(write_street, streets))},
]
"""
    # save it
    TARGET.write_text(text)
    # say what we made
    corners = sum(len(street.coords) for street in streets)
    print(f"{len(streets)} streets, {corners} corners, {sum(street.length for street in streets):.0f} km, {len(text) // 1024} KB")


# only run when started from the command line
if __name__ == "__main__":
    # start the program
    main()
