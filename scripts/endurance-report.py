"""Print one JSON summary per endurance log. Exit zero only for drained runs."""

import argparse
import json
from pathlib import Path


def summarize(path):
    first = last = verified = None
    peak = 0
    drained = False
    with path.open() as stream:
        for line in stream:
            if not line.endswith("\n"):
                break  # The worker may still be writing the next row.
            if line.startswith("{"):
                row = json.loads(line)
                if "completed" not in row:
                    continue
                if last and row["completed"] <= last["completed"]:
                    raise ValueError(f"Non-increasing window count in {path}")
                first = first or row
                last = row
                peak = max(peak, row["beam_bytes"])
                drained = False
            elif line.startswith("Verified jobs: "):
                verified = int(line.split()[-1])
            elif line.strip() == "Drained":
                drained = bool(last and verified == last["completed"])

    return {
        "log": str(path),
        "drained": drained,
        "completed": last["completed"] if last else 0,
        "last_window_at": last["at"] if last else None,
        "window_span_seconds": last["at"] - first["at"] if last else 0,
        "peak_sampled_beam_bytes": peak,
        "last_p95_us": last["p95_us"] if last else None,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", type=Path, nargs="+")
    reports = [summarize(path) for path in parser.parse_args().logs]
    for report in reports:
        print(json.dumps(report))
    raise SystemExit(0 if all(r["drained"] for r in reports) else 1)
