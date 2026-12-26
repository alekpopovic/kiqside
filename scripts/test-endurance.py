import json
import subprocess
import sys
import tempfile
from pathlib import Path


def check(mode, n, passed, *options):
    with tempfile.TemporaryDirectory() as tmp:
        log = Path(tmp) / "run.log"
        with log.open("w") as out:
            print("Revision", "a"*40, "·", mode, file=out)
            for i in range(1, n+1):
                print(json.dumps(dict(completed=i*250, at=i, beam_bytes=42, p95_us=1)), file=out)
            print(f"Verified jobs: {n*250}\nDrained", file=out)
        result = subprocess.run([sys.executable, Path(__file__).with_name("endurance-report.py"),
                                 *options, log], capture_output=True)
        assert (result.returncode == 0) == passed, (mode, result)


check("smoke", 4, True, "--revision", "a"*40)
check("smoke", 4, False, "--revision", "b"*40)
check("smoke", 4, False, "--release", "--revision", "a"*40)
check("smoke", 3, False)
check("stress", 1, False)
check("week", 1, False)
