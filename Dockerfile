FROM elixir:1.20-alpine@sha256:fe198b3efe7cd206a4489d1ec043d6691bf4b95f59993714343dedf32b8bb86c AS builder
ENV MIX_ENV=prod MIX_REBAR3=/usr/local/bin/rebar3 ERL_FLAGS="+S 4:4"
WORKDIR /src/deploy/host
RUN apk upgrade --no-cache && mix local.hex --force
COPY mix.exs /src/
COPY kiqside_web/mix.exs /src/kiqside_web/
COPY deploy/host/mix.exs deploy/host/mix.lock ./
COPY deploy/host/config ./config
RUN mix deps.get --only prod --check-locked
RUN mix deps.compile --skip-local-deps
COPY lib /src/lib
COPY priv /src/priv
COPY kiqside_web/lib /src/kiqside_web/lib
COPY kiqside_web/priv /src/kiqside_web/priv
RUN mix deps.compile
COPY deploy/host/lib ./lib
COPY deploy/host/priv ./priv
RUN mix compile --warnings-as-errors && mix release

# Keep the release and matching Alpine libraries, excluding Mix, build tools
# and the second Erlang runtime from /usr/local.
FROM scratch
COPY --from=builder /bin /bin
COPY --from=builder /lib /lib
COPY --from=builder /usr/lib /usr/lib
COPY --from=builder /usr/bin /usr/bin
COPY --from=builder /etc/ssl /etc/ssl
COPY --from=builder /etc/passwd /etc/group /etc/
WORKDIR /app
COPY --from=builder /src/deploy/host/_build/prod/rel/kiqside_host ./
USER 65534:65534
ENV HOME=/tmp RELEASE_TMP=/tmp RELEASE_DISTRIBUTION=none ERL_FLAGS="+S 4:4"
EXPOSE 4000
CMD ["bin/kiqside_host", "start"]
