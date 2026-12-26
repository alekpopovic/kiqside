#!/usr/bin/env bash
# Add the project's discovery terms without removing manually curated topics.
set -euo pipefail
repo=alekpopovic/kiqside
description='Background jobs and workflows for Elixir with Redis, PostgreSQL or ETS. Schedule jobs, manage retries and monitor queues in a Phoenix LiveView dashboard.'
topics=(elixir erlang-otp phoenix phoenix-liveview background-jobs job-queue distributed-systems workflow-engine scheduling redis postgresql ets dashboard tailwindcss prometheus grafana docker-compose)
args=()
for topic in "${topics[@]}"; do args+=(--add-topic "$topic"); done
gh repo edit "$repo" --description "$description" "${args[@]}"
gh api "repos/$repo" --jq '{description,topics,homepage}'
