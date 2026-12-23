# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# record_feeds.py
# Saves the raw TTC live feeds to disk every 30 seconds so we can study them later

# lets us read options from the command line
import argparse
# lets us write rows to a csv file
import csv
# lets us shrink the files before saving them
import gzip
# lets us check that websites are who they say they are
import ssl
# lets us run one loop per feed at the same time
import threading
# lets us read the clock
import time
# lets us download from the web
import urllib.request
# lets us work with dates
from datetime import datetime
# lets us build file paths
from pathlib import Path
# lets us use Toronto time
from zoneinfo import ZoneInfo

# gives us a list of trusted website certificates
import certifi

# the time zone for everything in this project
TORONTO = ZoneInfo("America/Toronto")
# how many seconds to wait between downloads of the same feed
POLL_SECONDS = 30
# the longest we ever wait after errors, in seconds
MAX_WAIT_SECONDS = 300
# tells the TTC who is asking, the default python one gets blocked
USER_AGENT = "Slowronto/0.1 (student transit map project)"
# checks websites using the trusted certificate list
SECURE = ssl.create_default_context(cafile=certifi.where())
# the name we use for each feed and where to get it
FEEDS = {
    # predicted arrivals for the subway and LRT
    "subway_trips": "https://gtfsrt.ttc.ca/trips/subway?format=binary",
    # alerts for the subway
    "subway_alerts": "https://gtfsrt.ttc.ca/alerts/subway?format=binary",
    # where each bus and streetcar is
    "surface_vehicles": "https://bustime.ttc.ca/gtfsrt/vehicles",
    # predicted arrivals for buses and streetcars
    "surface_trips": "https://bustime.ttc.ca/gtfsrt/trips",
}
# makes sure only one loop writes to the log at a time
log_lock = threading.Lock()


# downloads one feed and gives back the raw bytes
def download(url):
    # build the request with our own user agent
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    # open the link and give up after 20 seconds
    with urllib.request.urlopen(request, timeout=20, context=SECURE) as response:
        # hand back everything we got
        return response.read()


# saves one download as a small gzip file
def save(folder, now, data):
    # make the folder if it is not there yet
    folder.mkdir(parents=True, exist_ok=True)
    # name the file after the date and time it was downloaded
    path = folder / f"{now:%Y%m%d-%H%M%S}.pb.gz"
    # write to a temporary name first so nobody reads half a file
    temporary = path.with_suffix(".tmp")
    # shrink the bytes and write them
    temporary.write_bytes(gzip.compress(data))
    # switch to the real name now that the file is complete
    temporary.rename(path)


# adds one line to the log so we know what worked and what did not
def write_log(root, now, feed, result, size):
    # wait for our turn to write
    with log_lock:
        # open the log and add to the end
        with open(root / "log.csv", "a", newline="") as file:
            # write the row
            csv.writer(file).writerow([now.isoformat(), feed, result, size])


# keeps downloading one feed until it is time to stop
def record(feed, url, root, first_wait, stop_at):
    # when the next download should happen
    next_time = time.time() + first_wait
    # how many errors we have had in a row
    errors = 0
    # keep going until the end time
    while next_time < stop_at:
        # sleep until it is time, or not at all if we are late
        time.sleep(max(0, next_time - time.time()))
        # note the time of this download
        now = datetime.now(TORONTO)
        # try the download, it can fail
        try:
            # get the bytes
            data = download(url)
            # put them on disk
            save(root / feed, now, data)
            # write down that it worked
            write_log(root, now, feed, "ok", len(data))
            # it worked so start the error count again
            errors = 0
        # if anything goes wrong we land here and keep going
        except Exception as error:
            # count the error
            errors += 1
            # write down what went wrong
            write_log(root, now, feed, f"error: {error}", 0)
        # wait twice as long after each error in a row, up to the limit
        wait = min(POLL_SECONDS * 2**errors, MAX_WAIT_SECONDS)
        # plan the next download, and never plan one in the past
        next_time = max(next_time + wait, time.time())


# starts one loop per feed and waits for them all to finish
def main():
    # set up the command line options
    parser = argparse.ArgumentParser()
    # how long to record for
    parser.add_argument("--hours", type=float, default=1.0)
    # where to put the files
    parser.add_argument("--out", type=Path, default=Path("recordings"))
    # read what the user typed
    options = parser.parse_args()
    # name this recording after the time it started
    root = options.out / f"{datetime.now(TORONTO):%Y-%m-%d-%H%M}"
    # make the folder for this recording
    root.mkdir(parents=True, exist_ok=True)
    # work out when to stop
    stop_at = time.time() + options.hours * 3600
    # we keep the loops here so we can wait for them
    threads = []
    # go through the feeds, counting from zero
    for number, (feed, url) in enumerate(FEEDS.items()):
        # start each feed 2 seconds apart so they do not all hit at once
        thread = threading.Thread(target=record, args=(feed, url, root, number * 2, stop_at))
        # start the loop
        thread.start()
        # remember it
        threads.append(thread)
    # say where the files are going
    print(f"recording to {root} until {datetime.fromtimestamp(stop_at, TORONTO):%H:%M}", flush=True)
    # go through the loops
    for thread in threads:
        # wait for this one to end
        thread.join()
    # say we are finished
    print("done", flush=True)


# only run when started from the command line
if __name__ == "__main__":
    # start the program
    main()
