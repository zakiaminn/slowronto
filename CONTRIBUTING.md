<!-- Code Created by: Zaki Amin Ahmad
December 28, 2026
CONTRIBUTING.md
How the code works, how to run it while you change it, and how to check it -->

# Work on Slowronto

## How it works

- **Server:** Elixir and Phoenix, in `server/`. One process asks each TTC feed for news every 30 seconds and sends it to every open browser. Browsers never talk to the TTC.
- **Schedule:** checked once a day and kept in SQLite. A new one is swapped in while the site keeps running.
- **Delays:** the feed never says that a train is late, so the server follows each train from platform to platform. It compares a short trip, wait included, with the schedule for that hour. The code is in `server/lib/slowronto/subway/`.
- **Map:** TypeScript and canvas, in `server/assets/`. The math that swells the city is in `js/warp.ts`, and `js/wordmark.ts` does the same to the name. The streets are the ones with a bus or streetcar route, taken from the TTC schedule.

## Run it and check it

You need Elixir 1.20 or newer, and Node 24 for the browser tests. Run these in `server/`. The first one is only needed once:

```bash
mix setup
```

```bash
mix phx.server
```

This runs every check, and the tests never use the real feeds:

```bash
mix precommit
```

`tools/` has the Python scripts that record the feeds, check how good they are, and make the city outline and the streets. They need the packages in `tools/requirements.txt`. This one plays a recording through the real delay code and lists every slow part it finds next to the alerts from that time. Run it in `server/` after the schedule is imported:

```bash
mix run --no-start ../tools/replay_subway.exs ../recordings/<folder>
```
