<!-- Code Created by: Zaki Amin Ahmad
December 28, 2026
docs/guide.md
How to run Slowronto yourself, how to put it on a server, and what it cannot tell -->

# Guide

- [What the map shows](#what-the-map-shows)
- [Run it with Docker](#run-it-with-docker)
- [Put it on a server](#put-it-on-a-server)
- [What it cannot tell yet](#what-it-cannot-tell-yet)
- [Licences](#licences)

## What the map shows

The real map shows live buses, streetcars, alerts and the next trains at each station. It also measures how much slower than normal each part of the subway is, and swells the city when a trip takes at least 10 minutes longer. The name stretches too.

The [demo](https://slowronto.com/?demo=line1) shows what that looks like with a made-up delay. This is the demo on a phone:

<img src="demo.jpg" alt="The map on a phone. The city swells around Line 1 between Eglinton and Union, with a label that says +39 min and a note that the delay is made up." width="260">

## Run it with Docker

You need Docker on an ARM64 computer, like a new Mac. Get the code first:

```bash
git clone https://github.com/zakiaminn/slowronto.git
cd slowronto
```

This makes a `.env` file with a new secret in it:

```bash
sed "s|^SECRET_KEY_BASE=.*|SECRET_KEY_BASE=$(openssl rand -base64 48)|" .env.example > .env
```

Build it and start it, then open http://localhost:4000:

```bash
docker compose up -d --build
```

The first start downloads the schedule, so the map takes a few seconds to show up. `docker compose logs -f` shows what it is doing and `docker compose down` stops it. The database is kept.

Every running copy asks the TTC for data, so stop the ones you do not need.

## Put it on a server

1. Follow the steps above on the server, with `PHX_HOST` in `.env` set to the web address, like `slowronto.example.com`.
2. If port 4000 is taken, change `SLOWRONTO_PORT` in `.env`.
3. Make a tunnel in the Cloudflare dashboard with your address, and let it send visitors to `http://slowronto:4000`. Put its token in `.env`, and take the `#` away before `COMPOSE_PROFILES=tunnel`. The tunnel then starts with the site.
4. If you already run a tunnel on the server itself, leave that part out and point it at `http://localhost:4000`.

Only the server itself can open that port, so the tunnel is the only way in. To update, run `git pull` and then the `docker compose up` command again. The site is gone for a few seconds.

## What it cannot tell yet

- Line 5 is only in the subway feed some of the time. When it is, the site measures it like the other lines, but that was only looked at on one Sunday morning, December 27, 2026. Line 6 has nothing useful in the feed. When there is nothing, the site shows what the TTC alerts say, and otherwise says it cannot tell how the line is doing.
- Parts with no service were checked with real alerts on Lines 2 and 5. Slow parts were checked with one real problem on Line 2, at Pape station on December 23, 2026. The site showed it two minutes before the TTC announced a closure. Lines 1 and 4 were only tested with made-up delays.
- A delay shows up about 10 minutes after it starts and stays for 10 to 20 minutes after it ends, because a train has to finish a trip before we know how long it took.

The site explains [how it measures a delay](https://slowronto.com/how-it-works).

## Licences

The code is under the [MIT licence](../LICENSE), so you can use it as long as you keep the copyright notice. The transit and map data is not part of that. It comes from the TTC and the City of Toronto, and contains information licensed under the Open Government Licence – Toronto.

The name is drawn with the shapes of [Anybody](https://github.com/Etcetera-Type-Co/Anybody), and the words are in [Overpass](https://github.com/RedHatOfficial/Overpass). Both are under the SIL Open Font License, see the [licence of Anybody](../server/priv/static/fonts/anybody-OFL.txt) and the [licence of Overpass](../server/priv/static/fonts/overpass-OFL.txt).
