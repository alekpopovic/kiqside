"""Validate workload, revision, contiguous windows and the final drain marker."""

import argparse
import json
import re
from pathlib import Path

# window size, required job count or duration in seconds
MODES = {"smoke": (250, 1000, 0), "volume": (10000, 10_000_000, 0),
         "stress": (10000, 100_000_000, 0), "soak": (100, 0, 259200),
         "week": (100, 0, 604800)}
RELEASE = {"volume", "stress", "soak", "week"}


def summarize(path):
    first = last = verified = elapsed = None
    peak = 0
    drained = False
    with path.open() as stream:
        header = re.fullmatch(r"Revision ([a-f0-9]{40}) · (\w+)\n", stream.readline())
        if not header or header[2] not in MODES:
            raise ValueError(f"Missing or invalid run header in {path}")
        revision, mode = header.groups()
        window, target, seconds = MODES[mode]
        for line in stream:
            if not line.endswith("\n"):
                drained = False
                break
            if not line.strip():
                continue
            if drained:
                raise ValueError(f"Unexpected output after drain in {path}")
            if line.startswith("{"):
                row = json.loads(line)
                if "completed" not in row:
                    continue
                if verified is not None or elapsed is not None:
                    raise ValueError(f"Unexpected window after completion in {path}")
                if any(type(row[k]) is not int or row[k] < 0
                       for k in ("at", "completed", "beam_bytes", "p95_us")):
                    raise ValueError(f"Invalid window in {path}")
                expected = (last["completed"] if last else 0) + window
                if row["completed"] != expected or (last and row["at"] < last["at"]):
                    raise ValueError(f"Discontinuous windows in {path}")
                first = first or row
                last = row
                peak = max(peak, row["beam_bytes"])
            elif line.startswith("Elapsed seconds: "):
                if elapsed is not None or verified is not None:
                    raise ValueError(f"Duplicate or late duration in {path}")
                elapsed = int(line.removeprefix("Elapsed seconds: "))
            elif line.startswith("Verified jobs: "):
                if verified is not None:
                    raise ValueError(f"Duplicate completion in {path}")
                verified = int(line.removeprefix("Verified jobs: "))
            elif line.strip() == "Drained":
                drained = bool(last and verified == last["completed"])

    span = last["at"] - first["at"] if last else 0
    # Legacy timed runs have a five-second sleep after the last window.
    duration = elapsed if elapsed is not None else span + 6
    passed = drained and (verified == target if target else
                          duration >= seconds and span >= seconds - 10)
    return dict(log=str(path), revision=revision, mode=mode, drained=drained, passed=passed,
                completed=last["completed"] if last else 0,
                last_window_at=last["at"] if last else None, window_span_seconds=span,
                peak_sampled_beam_bytes=peak, last_p95_us=last["p95_us"] if last else None)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", type=Path, nargs="+")
    parser.add_argument("--revision", help="require the full tested commit SHA")
    parser.add_argument("--release", action="store_true", help="require all four long runs")
    args = parser.parse_args()
    try:
        reports = [summarize(path) for path in args.logs]
    except (ValueError, KeyError, TypeError, OSError) as exc:
        parser.error(str(exc))
    for report in reports:
        print(json.dumps(report))
    if args.release and (not args.revision or len(reports) != len(RELEASE) or
                         {r["mode"] for r in reports} != RELEASE):
        parser.error("Stable release needs --revision and one volume, stress, soak and week log")
    return int(not all(r["passed"] and (not args.revision or r["revision"] == args.revision)
                       for r in reports))


if __name__ == "__main__":
    raise SystemExit(main())
