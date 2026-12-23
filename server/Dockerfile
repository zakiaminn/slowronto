# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# Dockerfile
# Builds the site in one image and copies only the finished result into a small one

# the image for building, with the same Elixir and Erlang we develop with
FROM hexpm/elixir:1.20.5-erlang-29.2.1-debian-trixie-20261218-slim AS build

# everything happens in this folder
WORKDIR /app

# lets downloads check that websites are who they say they are
RUN apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates \
  && rm -rf /var/lib/apt/lists/*

# the tools that download and build packages
RUN mix local.hex --force && mix local.rebar --force

# build for the real site
ENV MIX_ENV=prod

# get the packages first, so Docker can reuse this step when only our code changes
COPY mix.exs mix.lock ./
RUN mix deps.get --only prod --check-locked

# the packages also depend on these settings
COPY config/config.exs config/prod.exs config/
RUN mix deps.compile

# gets the tool that builds the browser files
RUN mix assets.setup

# our own code
COPY priv priv
COPY lib lib
COPY assets assets

# build the server and then the browser files
RUN mix compile --warnings-as-errors && mix assets.deploy

# this one is read when the site starts, so changing it does not build everything again
COPY config/runtime.exs config/

# put everything the site needs in one folder
RUN mix release

# the image that really runs, it has no source code and no build tools
# it has to be the same Debian as the one above
FROM debian:trixie-20261218-slim

# what Erlang needs, trusted website certificates, and curl for the health check
RUN apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates curl libncurses6 libstdc++6 openssl \
  && rm -rf /var/lib/apt/lists/*

# a user that is not root, and a folder for the database that it owns
RUN useradd --system --home-dir /app slowronto \
  && install -d -o slowronto -g slowronto /app /data

# everything happens in this folder
WORKDIR /app

# the finished site
COPY --from=build --chown=slowronto:slowronto /app/_build/prod/rel/slowronto ./

# stop being root
USER slowronto

# use UTF-8 text, turn the web server on, and keep the database in the data folder
ENV LANG=C.UTF-8 PHX_SERVER=true DATABASE_PATH=/data/slowronto.db

# the port inside the container
EXPOSE 4000

# start the site, it makes the database tables by itself
CMD ["bin/slowronto", "start"]
