"""Check Compose ports, disk and backup age without printing environment values."""
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import time


def compose(*args):
    return subprocess.check_output(["docker", "compose", *args], text=True)


def inspect():
    config = json.loads(compose("config", "--format", "json"))
    running = [json.loads(line) for line in compose("ps", "--format", "json").splitlines()]
    own = {(row["Service"], p["PublishedPort"], p["TargetPort"])
           for row in running for p in row.get("Publishers") or []}
    failed = False
    ports = set()
    for service, spec in config["services"].items():
        for p in spec.get("ports", []):
            port = int(p.get("published") or 0)
            if not port:
                continue
            host = p.get("host_ip", "0.0.0.0")
            try:
                if (host, port) in ports:
                    raise OSError("repeated port")
                ports.add((host, port))
                if (service, port, p["target"]) in own:
                    continue
                with socket.socket(socket.AF_INET6 if ":" in host else socket.AF_INET) as sock:
                    sock.bind((host, port))
            except OSError:
                print(f"Port {port} unavailable for {service}")
                failed = True
    base = Path(os.environ.get("XDG_DATA_HOME") or Path.home()/".local/share")/"kiqside/daily"
    verified = sorted(base.glob("*/verified"))
    if verified:
        age = (time.time() - verified[-1].stat().st_mtime) / 3600
        print(f"Last verified backup {age:.1f} hours ago")
        if age > 36:
            print("Warning: backup overdue")
    else:
        print("No verified daily backup yet")
    root = subprocess.check_output(["docker","info","--format","{{.DockerRootDir}}"], text=True).strip()
    for label,path in [("Checkout", Path.cwd()), ("Docker", Path(root)), ("Backup", base)]:
        if not path.exists():
            continue
        space = shutil.disk_usage(path)
        print(f"{label} free space {space.free/2**30:.2f} GiB")
        if space.free < 3 * 2**30:
            print("Below the 3 GiB reserve")
            failed = True
        elif space.free < space.total / 10:
            print("Warning: less than 10% free")
    return int(failed)


if __name__ == "__main__":
    sys.exit(inspect())
