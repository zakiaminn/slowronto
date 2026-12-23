# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# check_subway_feed.py
# Reads a recording and reports whether the subway predictions are good enough to use

# lets us read options from the command line
import argparse
# lets us open the gzip files
import gzip
# lets us use SQLite
import sqlite3
# gives us dictionaries that fill themselves in, and counters
from collections import Counter, defaultdict
# lets us work with dates
from datetime import datetime
# lets us build file paths
from pathlib import Path
# lets us find medians and quarters
from statistics import median, quantiles
# lets us use Toronto time
from zoneinfo import ZoneInfo

# reads the live feed format
from google.transit import gtfs_realtime_pb2

# the time zone for everything in this project
TORONTO = ZoneInfo("America/Toronto")
# predictions older than this many seconds are thrown out
TOO_OLD = 120
# how many seconds of history go into one slowness number
WINDOW = 300


# opens one saved feed file
def read_feed(path):
    # make an empty message to fill in
    message = gtfs_realtime_pb2.FeedMessage()
    # unzip the bytes and read them into the message
    message.ParseFromString(gzip.decompress(path.read_bytes()))
    # hand it back
    return message


# gets the download time out of a file name
def file_time(path):
    # the name looks like 20261223-061700.pb.gz
    return datetime.strptime(path.name[:15], "%Y%m%d-%H%M%S").replace(tzinfo=TORONTO).timestamp()


# writes a time as hours and minutes
def clock(stamp):
    # use Toronto time
    return datetime.fromtimestamp(stamp, TORONTO).strftime("%H:%M")


# writes the lowest quarter, middle and highest quarter of a list
def spread(values, digits=2):
    # we need a few values to do this
    if len(values) < 4:
        # say there is not enough
        return "not enough data"
    # find the three cut points
    low, middle, high = quantiles(values, n=4)
    # put them in one line
    return f"{middle:.{digits}f} (middle half {low:.{digits}f} to {high:.{digits}f}, n={len(values)})"


# reads what the schedule says for the day of the recording
def read_schedule(db, day):
    # the date the way the schedule writes it
    date = day.strftime("%Y%m%d")
    # services that normally run on this weekday
    services = {
        row[0]
        for row in db.execute(
            "SELECT service_id FROM calendar WHERE weekday=? AND runs=1 AND start_date<=? AND end_date>=?",
            (day.weekday(), date, date),
        )
    }
    # go through the special changes for this date
    for service, change in db.execute("SELECT service_id, change FROM calendar_dates WHERE date=?", (date,)):
        # 1 means added and 2 means removed
        services.add(service) if change == 1 else services.discard(service)
    # scheduled ride times for each pair of stops and hour
    rides = defaultdict(list)
    # scheduled times a train leaves for the next stop, for each pair
    visits = defaultdict(list)
    # the stop before the current one
    previous = None
    # go through every stop of every trip in order
    for trip, line, service, stop, arrive in db.execute(
        "SELECT t.trip_id, t.line, t.service_id, s.stop_id, s.arrive FROM trips t JOIN stop_times s USING (trip_id) ORDER BY t.trip_id, s.stop_order"
    ):
        # skip trips that do not run on this day
        if service not in services:
            # go to the next row
            continue
        # check that the last row was the same trip
        if previous and previous[0] == trip:
            # name the pair of stops
            pair = (line, previous[1], stop)
            # save the ride time under the hour it started
            rides[pair, previous[2] // 3600].append(arrive - previous[2])
            # save when the train was at the first stop
            visits[pair].append(previous[2])
        # remember this row for next time
        previous = (trip, stop, arrive)
    # scheduled gaps between trains for each pair and hour
    gaps = defaultdict(list)
    # go through each pair
    for pair, times in visits.items():
        # put the times in order
        times.sort()
        # look at each train and the one after it
        for first, second in zip(times, times[1:]):
            # save the gap under the hour of the first train
            gaps[pair, first // 3600].append(second - first)
    # use the middle value for each pair and hour
    normal_rides = {key: median(values) for key, values in rides.items()}
    # do the same for the gaps
    normal_gaps = {key: median(values) for key, values in gaps.items()}
    # hand back everything we need
    return normal_rides, normal_gaps, set(visits)


# reads every subway snapshot and cleans it
def read_snapshots(folder):
    # the clean snapshots go here
    snapshots = []
    # counts of what we threw out for each line
    dropped = Counter()
    # go through the files in time order
    for path in sorted(folder.glob("*.pb.gz")):
        # open the file
        message = read_feed(path)
        # when we downloaded it
        now = file_time(path)
        # the good predictions, by train and then by stop
        trains = defaultdict(dict)
        # go through each train in the file
        for entity in message.entity:
            # the prediction part
            update = entity.trip_update
            # which line it is on
            line = update.trip.route_id
            # a name for this train on this trip
            train = (line, update.trip.trip_id, update.vehicle.id)
            # go through its next stops
            for stop in update.stop_time_update:
                # some have only a departure time
                when = stop.arrival.time or stop.departure.time
                # count every prediction we see
                dropped[line, "all"] += 1
                # check for predictions that are too old
                if when < now - TOO_OLD:
                    # count it and leave it out
                    dropped[line, "old"] += 1
                # check for a stop this train already has
                elif stop.stop_id in trains[train]:
                    # count it and leave it out
                    dropped[line, "repeat"] += 1
                # everything else is good
                else:
                    # save the time and the place in the trip
                    trains[train][stop.stop_id] = (when, stop.stop_sequence)
        # keep trains that still have at least one good prediction
        trains = {train: stops for train, stops in trains.items() if stops}
        # save this snapshot
        snapshots.append((now, message.header.timestamp, trains))
    # hand back both
    return snapshots, dropped


# splits a train's stops into pairs of neighbours
def neighbours(stops):
    # put the stops in trip order
    ordered = sorted((order, stop, when) for stop, (when, order) in stops.items())
    # look at each stop and the one after it
    for (order_a, stop_a, when_a), (order_b, stop_b, when_b) in zip(ordered, ordered[1:]):
        # only use stops that are right beside each other
        if order_b == order_a + 1:
            # hand back the two stops and their times
            yield stop_a, stop_b, when_a, when_b


# works out when trains really arrived, using the last prediction before each stop vanished
def real_arrivals(snapshots):
    # the last time and prediction we saw for each train and stop
    last_seen = {}
    # every prediction we saw, so we can check them later
    history = defaultdict(list)
    # go through the snapshots in order
    for now, _, trains in snapshots:
        # go through each train
        for train, stops in trains.items():
            # go through each stop
            for stop, (when, order) in stops.items():
                # keep the newest one
                last_seen[train, stop] = (now, when, order)
                # keep all of them too
                history[train, stop].append((now, when))
    # the time of the last snapshot
    end = snapshots[-1][0]
    # only trust a stop if the train was about to arrive and the stop then vanished
    arrivals = {
        key: (when, order)
        for key, (now, when, order) in last_seen.items()
        if abs(when - now) <= 60 and now < end - 60
    }
    # hand back both
    return arrivals, history


# works out slowness for every pair in one snapshot, the way the brief describes it
def snapshot_slowness(now, trains, normal_rides, normal_gaps):
    # when each train reaches the first stop, and how long the ride is
    found = defaultdict(list)
    # go through each train
    for (line, _, _), stops in trains.items():
        # go through its neighbouring stops
        for stop_a, stop_b, when_a, when_b in neighbours(stops):
            # save it under the pair
            found[line, stop_a, stop_b].append((when_a, when_b - when_a))
    # the hour of the day right now
    hour = datetime.fromtimestamp(now, TORONTO).hour
    # the answers go here
    answers = {}
    # go through each pair
    for pair, visits in found.items():
        # what the schedule says for this hour
        normal_ride, normal_gap = normal_rides.get((pair, hour)), normal_gaps.get((pair, hour))
        # we need two trains and a normal time to compare with
        if len(visits) < 2 or not normal_ride or not normal_gap:
            # skip this pair
            continue
        # put the trains in order
        visits.sort()
        # the gap between the next two trains
        gap = visits[1][0] - visits[0][0]
        # the middle ride time
        ride = median(ride for _, ride in visits)
        # half the gap plus the ride, now and normally
        live, normal = gap / 2 + ride, normal_gap / 2 + normal_ride
        # slowness kept between 1 and 5, plus the extra seconds
        answers[pair] = (min(5, max(1, live / normal)), live - normal)
    # hand them back
    return answers


# prints the whole report
def main():
    # set up the command line options
    parser = argparse.ArgumentParser()
    # which recording to read
    parser.add_argument("recording", type=Path)
    # where the small schedule is
    parser.add_argument("--schedule", type=Path, default=Path("schedule/subway.db"))
    # read what the user typed
    options = parser.parse_args()
    # open the schedule
    db = sqlite3.connect(options.schedule)
    # look up stop names
    names = dict(db.execute("SELECT stop_id, name FROM stops"))
    # read the snapshots
    snapshots, dropped = read_snapshots(options.recording / "subway_trips")
    # read the schedule for that day
    normal_rides, normal_gaps, pairs = read_schedule(db, datetime.fromtimestamp(snapshots[0][0], TORONTO))
    # every stop the schedule uses on each line
    scheduled_stops = defaultdict(set)
    # go through each pair of stops
    for line, stop_a, stop_b in pairs:
        # both stops belong to the line
        scheduled_stops[line] |= {stop_a, stop_b}

    # say what we are looking at
    print(f"{len(snapshots)} subway snapshots from {clock(snapshots[0][0])} to {clock(snapshots[-1][0])}")
    # how old the data was each time we got it
    print("feed age in seconds:", spread([now - header for now, header, _ in snapshots], 0))
    # how often the feed had something new
    print("snapshots with a new feed time:", len({header for _, header, _ in snapshots}))
    # times when the feed answered but had no usable trains in it
    empty = [clock(now) for now, _, trains in snapshots if not trains]
    # say how often that happened and when
    print(f"snapshots with no usable trains: {len(empty)} of {len(snapshots)}", *empty)

    # start the coverage part
    print("\nCOVERAGE (platforms with a fresh prediction, one platform per direction)")
    # go through each line
    for line in sorted(scheduled_stops):
        # how many platforms had at least one and at least two trains coming, in each snapshot
        one, two, train_counts = [], [], []
        # how many snapshots each platform showed up in
        seen = Counter()
        # go through the snapshots
        for _, _, trains in snapshots:
            # count trains coming to each platform
            coming = Counter(stop for (route, _, _), stops in trains.items() if route == line for stop in stops)
            # platforms with at least one
            one.append(len(coming))
            # platforms with at least two, which we need to work out a gap
            two.append(sum(count >= 2 for count in coming.values()))
            # how many trains the line had
            train_counts.append(sum(route == line for route, _, _ in trains))
            # remember which platforms showed up
            seen.update(coming.keys())
        # platforms on the schedule that never once had a prediction
        never = scheduled_stops[line] - set(seen)
        # how many predictions there were before cleaning
        total = dropped[line, "all"]
        # print the line
        print(
            f"line {line}: {median(one):.0f} of {len(scheduled_stops[line])} platforms, "
            f"{median(two):.0f} with two or more trains, {median(train_counts):.0f} trains, "
            f"{len(never)} never seen, dropped {dropped[line, 'old']} old and {dropped[line, 'repeat']} repeats of {total}"
        )

    # start the ride time part
    print("\nRIDE TIMES BETWEEN NEIGHBOURS (1.00 means the same as the schedule)")
    # work out real arrivals
    arrivals, history = real_arrivals(snapshots)
    # predicted ride times for each pair
    predicted = defaultdict(list)
    # go through the snapshots
    for now, _, trains in snapshots:
        # go through each train
        for (line, _, _), stops in trains.items():
            # go through each pair of neighbours
            for stop_a, stop_b, when_a, when_b in neighbours(stops):
                # save the ride time and when we saw it
                predicted[line, stop_a, stop_b].append((now, when_b - when_a))
    # real arrivals grouped by train
    by_train = defaultdict(dict)
    # go through the arrivals
    for (train, stop), value in arrivals.items():
        # put the stop under its train
        by_train[train][stop] = value
    # real ride times for each pair
    real = defaultdict(list)
    # go through each train
    for train, stops in by_train.items():
        # go through each pair of neighbours
        for stop_a, stop_b, when_a, when_b in neighbours(stops):
            # save the ride time and when it started
            real[train[0], stop_a, stop_b].append((when_a, when_b - when_a))
    # go through each line
    for line in sorted(scheduled_stops):
        # do the same sums for predicted and real rides
        for label, source in (("predicted", predicted), ("real", real)):
            # compare each ride to the schedule for its hour
            ratios = [
                ride / normal_rides[pair, datetime.fromtimestamp(when, TORONTO).hour]
                for pair, values in source.items()
                if pair[0] == line
                for when, ride in values
                if normal_rides.get((pair, datetime.fromtimestamp(when, TORONTO).hour))
            ]
            # print how they compare
            print(f"line {line} {label}: {spread(ratios)}")
        # how many different predicted ride times each pair had
        kinds = [len({ride for _, ride in values}) for pair, values in predicted.items() if pair[0] == line]
        # a pair that never changes means the ride time is just a fixed number
        if kinds:
            # print how many never changed
            print(f"line {line}: {sum(kind == 1 for kind in kinds)} of {len(kinds)} pairs never changed their predicted ride time")

    # start the accuracy part
    print("\nHOW GOOD PREDICTIONS WERE (seconds later than predicted 4 to 6 minutes before)")
    # go through each line
    for line in sorted(scheduled_stops):
        # how far off each prediction was
        misses = [
            arrivals[key][0] - when
            for key, values in history.items()
            if key[0][0] == line and key in arrivals
            for now, when in values
            if 240 <= arrivals[key][0] - now <= 360
        ]
        # print the spread
        print(f"line {line}: {spread(misses, 0)}")

    # start the gaps part
    print("\nGAPS BETWEEN TRAINS IN MINUTES (real trains at each platform)")
    # go through each line
    for line in sorted(scheduled_stops):
        # real arrival times at the first stop of each pair
        visits = defaultdict(list)
        # go through each pair
        for pair, values in real.items():
            # keep only this line
            if pair[0] == line:
                # save the times
                visits[pair] = sorted(when for when, _ in values)
        # the real gaps
        live = [(b - a) / 60 for times in visits.values() for a, b in zip(times, times[1:])]
        # the normal gaps for the same pairs and hours
        normal = [
            normal_gaps[pair, datetime.fromtimestamp(a, TORONTO).hour] / 60
            for pair, times in visits.items()
            for a in times[:-1]
            if (pair, datetime.fromtimestamp(a, TORONTO).hour) in normal_gaps
        ]
        # print both
        print(f"line {line}: real {spread(live, 1)}, schedule {spread(normal, 1)}")

    # start the slowness part
    print("\nSLOWNESS (5 minute medians)")
    # slowness numbers for each 5 minute block and pair
    blocks = defaultdict(lambda: defaultdict(list))
    # go through the snapshots
    for now, _, trains in snapshots:
        # work out this snapshot
        for pair, answer in snapshot_slowness(now, trains, normal_rides, normal_gaps).items():
            # save it in its block
            blocks[int(now // WINDOW) * WINDOW][pair].append(answer)
    # go through the blocks in order
    for start in sorted(blocks):
        # the middle slowness and extra time for each pair with enough snapshots
        middle = {
            pair: (median(slow for slow, _ in values), median(extra for _, extra in values))
            for pair, values in blocks[start].items()
            if len(values) >= 4
        }
        # one piece of text per line
        parts = []
        # go through each line
        for line in sorted(scheduled_stops):
            # the pairs on this line
            on_line = {pair: value for pair, value in middle.items() if pair[0] == line}
            # skip lines with nothing
            if not on_line:
                # say there is no data
                parts.append(f"L{line} no data")
                # go to the next line
                continue
            # the worst pair
            worst = max(on_line, key=lambda pair: on_line[pair][0])
            # shorten the station name
            place = names[worst[1]].split(" - ")[0]
            # typical slowness, worst slowness and where it was
            parts.append(f"L{line} {median(slow for slow, _ in on_line.values()):.2f} worst {on_line[worst][0]:.1f} {place}")
        # print the block
        print(clock(start), " | ".join(parts))

    # start the alerts part
    print("\nALERTS")
    # the first time, last time and words for each alert
    alerts = {}
    # go through the alert files
    for path in sorted((options.recording / "subway_alerts").glob("*.pb.gz")):
        # when we got it
        now = file_time(path)
        # go through each alert
        for entity in read_feed(path).entity:
            # the words of the alert
            text = " ".join(part.text for part in entity.alert.header_text.translation)
            # what kind of alert it is
            effect = gtfs_realtime_pb2.Alert.Effect.Name(entity.alert.effect)
            # keep the first time and move the last time
            alerts[entity.id, text] = (alerts.get((entity.id, text), (now,))[0], now, effect)
    # go through each alert
    for (number, text), (first, last, effect) in alerts.items():
        # print it
        print(f"{clock(first)} to {clock(last)} {effect}: {text}")


# only run when started from the command line
if __name__ == "__main__":
    # start the program
    main()
