"""Forecast Docker free space from the last week of hourly samples."""
import json
import os
from pathlib import Path
import sys
import time


def forecast(samples):
    if len(samples) < 6 or samples[-1][0] - samples[0][0] < 5 * 3600:
        return None
    mean = sum(x for x, _ in samples) / len(samples)
    slope = sum((x - mean) * y for x, y in samples) / sum((x - mean)**2 for x, _ in samples)
    if slope >= 0:
        return None
    return samples[-1][1] / -slope / 86400


if __name__ == "__main__":
    base = Path(os.environ.get("XDG_STATE_HOME") or Path.home()/".local/state") / "kiqside"
    base.mkdir(parents=True, exist_ok=True)
    path = base/"docker-free.json"
    now = int(time.time())
    old = json.loads(path.read_text()) if path.exists() else []
    samples = [[x, y] for x, y in old if 1800 <= now - x <= 604800]
    samples.append([now, int(sys.argv[1])])
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(samples))
    tmp.replace(path)
    days = forecast(samples)
    if days is not None:
        print(f"Estimated days until full at current trend: {days:.1f}")
        if days < 7:
            sys.exit(2)
