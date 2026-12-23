# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# make_city_outline.py
# Makes the small file with the shape of Toronto and its lake that the map draws

# lets us read json
import json
# lets us check that websites are who they say they are
import ssl
# lets us download from the web
import urllib.request
# lets us build file paths
from pathlib import Path

# gives us a list of trusted website certificates
import certifi
# lets us fix broken shapes
from shapely import make_valid
# lets us make and read shapes
from shapely.geometry import Polygon, shape
# lets us join shapes
from shapely.ops import unary_union

# where Toronto Open Data lists its files
API = "https://ckan0.cf.opendata.inter.prod-toronto.ca/api/3/action/package_show?id="
# tells the city who is asking
HEADERS = {"User-Agent": "Slowronto/0.1 (student transit map project)"}
# checks websites using the trusted certificate list
SECURE = ssl.create_default_context(cafile=certifi.where())
# the file we make
TARGET = Path(__file__).parent.parent / "server/assets/js/city_outline.ts"
# how much detail to drop, in degrees, this is about 30 metres
DETAIL = 0.0003
# islands smaller than this are left out, in square degrees, this is about 0.05 square km
SMALL = 0.0000055
# the city's lake data stops a little past the city, so this rough shape carries it on
# it follows the real shore toward Hamilton in the west and Oshawa in the east
FAR_LAKE = Polygon([(-79.6, 43.501), (-79.85, 43.3), (-79.85, 42.9), (-78.3, 42.9), (-78.3, 43.88), (-78.83, 43.86), (-79.001, 43.82), (-79.001, 43.501)])


# downloads json from a link
def download(url):
    # build the request with our own user agent
    request = urllib.request.Request(url, headers=HEADERS)
    # open the link and read it
    with urllib.request.urlopen(request, timeout=90, context=SECURE) as response:
        # turn it into python data
        return json.load(response)


# gets the shapes from one data set, using its newest link
def shapes(package):
    # the list of files in the data set
    files = download(API + package)["result"]["resources"]
    # the one with normal map coordinates, and not the old version of the neighbourhoods
    link = next(file["url"] for file in files if file["name"].endswith("- 4326.geojson") and "historical" not in file["name"])
    # read it and keep the shape and details of each item
    return [(make_valid(shape(item["geometry"])), item["properties"]) for item in download(link)["features"]]


# writes one ring as lat, lon, lat, lon and so on
def ring(line):
    # four decimals is about 10 metres
    return "[" + ",".join(f"{lat:.4f},{lon:.4f}" for lon, lat in line.coords) + "]"


# gives back all the separate parts of a shape
def parts(area):
    # one part is a polygon and many are a multi polygon
    return list(area.geoms) if hasattr(area, "geoms") else [area]


# makes the file
def main():
    # join all the neighbourhoods into the whole city, a tiny edge closes the gaps between them
    city = unary_union([area.buffer(0.00001) for area, _ in shapes("neighbourhoods")])
    # the biggest waters are Lake Ontario and then the harbour
    waters = sorted((area for area, _ in shapes("topographic-mapping-waterbodies-and-rivers")), key=lambda area: -area.area)[:2]
    # join them and carry the lake on past the city
    lake = unary_union([area.buffer(0.00001) for area in waters] + [FAR_LAKE])
    # drop the extra detail
    city, lake = city.simplify(DETAIL), lake.simplify(DETAIL)
    # the biggest part is the lake itself
    lake = max(parts(lake), key=lambda area: area.area)
    # the outside of the city
    city_rings = [ring(area.exterior) for area in parts(city)]
    # the shore, and then the islands
    lake_rings = [ring(lake.exterior)] + [ring(hole) for hole in lake.interiors if Polygon(hole).area > SMALL]
    # put the file together
    text = f"""/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * city_outline.ts
 * The shape of Toronto and Lake Ontario, made by tools/make_city_outline.py from Toronto Open Data
 */

// the outside of the city, each list is lat, lon, lat, lon and so on
export const CITY: number[][] = [
  {(","+chr(10)+"  ").join(city_rings)},
]

// the shore of the lake, and then each island in it
export const LAKE: number[][] = [
  {(","+chr(10)+"  ").join(lake_rings)},
]
"""
    # save it
    TARGET.write_text(text)
    # say what we made
    print(f"city {len(city_rings)} rings, lake 1 shore and {len(lake_rings) - 1} islands, {len(text) // 1024} KB")


# only run when started from the command line
if __name__ == "__main__":
    # start the program
    main()
