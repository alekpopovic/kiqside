#!/usr/bin/env bash
set -euo pipefail
opts=(--set image=kiqside-host:local --set autoscaling.enabled=true --set queueScaling.enabled=true)
helm lint deploy/kiqside "${opts[@]}"
helm template test deploy/kiqside "${opts[@]}" --set queueScaling.headAgeSeconds=30 |
python3 -c 'import sys,yaml
hpa=next(x["spec"] for x in yaml.safe_load_all(sys.stdin) if x and x["kind"]=="HorizontalPodAutoscaler")
cpu,depth,age=hpa["metrics"]
assert cpu["resource"]["name"]=="cpu"
assert depth["external"]["metric"]["name"]=="kiqside_queue_depth"
assert age["external"]["target"]==dict(type="Value",value="30")'
