# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# extract_subway_schedule.py
# Pulls only the subway and LRT parts out of the big schedule zip into a small SQLite file

# lets us read csv rows
import csv
# lets us treat bytes from the zip as text
import io
# lets us use SQLite
import sqlite3
# lets us read inside the zip without unpacking it
import zipfile
# lets us build file paths
from pathlib import Path

# the full TTC schedule we downloaded
SOURCE = Path("schedule/completegtfs.zip")
# the small file we are making
TARGET = Path("schedule/subway.db")
# the subway and LRT lines
LINES = {"1", "2", "4", "5", "6"}


# turns a time like 25:10:00 into seconds after midnight
def seconds(text):
    # split it into hours, minutes and seconds
    hours, minutes, secs = text.split(":")
    # add them up, hours can be past 24
    return int(hours) * 3600 + int(minutes) * 60 + int(secs)


# opens a csv file inside the zip as rows with names
def rows(archive, name):
    # open the file as text and remove the hidden mark some files start with
    return csv.DictReader(io.TextIOWrapper(archive.open(name), encoding="utf-8-sig"))


# reads stop times one line at a time and keeps only the trips we want
def subway_stop_times(archive, trip_ids):
    # compare as bytes because it is much faster than text
    wanted = {trip_id.encode() for trip_id in trip_ids}
    # open the big file without loading it all
    with archive.open("stop_times.txt") as file:
        # the first line has the column names
        names = file.readline().decode("utf-8-sig").strip().split(",")
        # find where each column we need is
        columns = [names.index(name) for name in ("trip_id", "stop_sequence", "stop_id", "arrival_time", "departure_time")]
        # go through the rest of the file one line at a time
        for line in file:
            # skip lines for trips that are not on the subway
            if line.split(b",", 1)[0] not in wanted:
                # go to the next line
                continue
            # read this line properly as csv
            row = next(csv.reader([line.decode()]))
            # pick out the columns we need
            trip, order, stop, arrive, leave = (row[column] for column in columns)
            # hand back a clean row
            yield trip, int(order), stop, seconds(arrive), seconds(leave)


# makes the small database
def main():
    # start fresh each time
    TARGET.unlink(missing_ok=True)
    # open the new database and the zip
    with sqlite3.connect(TARGET) as db, zipfile.ZipFile(SOURCE) as archive:
        # make the tables
        db.executescript(
            """
            CREATE TABLE trips (trip_id TEXT PRIMARY KEY, line TEXT, service_id TEXT, direction INTEGER, headsign TEXT);
            CREATE TABLE stop_times (trip_id TEXT, stop_order INTEGER, stop_id TEXT, arrive INTEGER, leave INTEGER);
            CREATE TABLE stops (stop_id TEXT PRIMARY KEY, name TEXT, lat REAL, lon REAL, parent TEXT);
            CREATE TABLE calendar (service_id TEXT, weekday INTEGER, runs INTEGER, start_date TEXT, end_date TEXT);
            CREATE TABLE calendar_dates (service_id TEXT, date TEXT, change INTEGER);
            """
        )
        # keep only the trips on our lines
        trips = [
            (row["trip_id"], row["route_id"], row["service_id"], int(row["direction_id"]), row["trip_headsign"])
            for row in rows(archive, "trips.txt")
            if row["route_id"] in LINES
        ]
        # save the trips
        db.executemany("INSERT INTO trips VALUES (?,?,?,?,?)", trips)
        # save the stop times for those trips
        db.executemany("INSERT INTO stop_times VALUES (?,?,?,?,?)", subway_stop_times(archive, [trip[0] for trip in trips]))
        # save only the stops those trips use
        used = {row[0] for row in db.execute("SELECT DISTINCT stop_id FROM stop_times")}
        # save the name and place of each stop
        db.executemany(
            "INSERT INTO stops VALUES (?,?,?,?,?)",
            [
                (row["stop_id"], row["stop_name"], row["stop_lat"], row["stop_lon"], row["parent_station"])
                for row in rows(archive, "stops.txt")
                if row["stop_id"] in used
            ],
        )
        # the day names in the same order python counts them
        days = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
        # save which services run on which weekday
        db.executemany(
            "INSERT INTO calendar VALUES (?,?,?,?,?)",
            [
                (row["service_id"], number, int(row[day]), row["start_date"], row["end_date"])
                for row in rows(archive, "calendar.txt")
                for number, day in enumerate(days)
            ],
        )
        # save the special days like holidays
        db.executemany(
            "INSERT INTO calendar_dates VALUES (?,?,?)",
            [(row["service_id"], row["date"], int(row["exception_type"])) for row in rows(archive, "calendar_dates.txt")],
        )
        # make looking up a trip fast
        db.execute("CREATE INDEX by_trip ON stop_times (trip_id, stop_order)")
        # go through each table
        for table in ("trips", "stop_times", "stops"):
            # say how many rows we saved
            print(table, db.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0])


# only run when started from the command line
if __name__ == "__main__":
    # start the program
    main()
