"""List disposable Kiqside host build cache. Use --apply to remove listed records."""
import json
import re
import subprocess
import sys

def usage(*filters):
    lines = subprocess.check_output(["docker","buildx","du","--format","{{json .}}",*filters],text=True)
    return {r["ID"]:r for r in map(json.loads,lines.splitlines())}

records = usage()
releases = sorted((r for r in records.values() if r["Description"].endswith("mix compile --warnings-as-errors && mix release")),key=lambda r:r["CreatedAt"], reverse=True)
selected = set()
for release in releases[2:]:
    row = release
    chain = []
    for _ in range(6):
        if not row or row["Shared"] or not row["Reclaimable"] or row["Type"]!="regular":
            break
        chain.append(row["ID"])
        if "COPY kiqside_web/priv /src/kiqside_web/priv" in row["Description"]:
            selected.update(chain)
            break
        row = records.get(next(iter(row["Parents"]), None))
print(len(selected),"unused records in old Kiqside builds")
if selected:
    assert all(re.fullmatch("[a-z0-9]+", k) for k in selected)
    filters = ["--filter", "id~=^("+"|".join(sorted(selected))+")$"]
    matching = usage(*filters)
    if set(matching) != selected:
        sys.exit("Builder filter mismatch. Refusing cleanup.")
    for key, row in matching.items():
        print(key, row["Size"], row["Description"])
    if sys.argv[1:] == ["--apply"]:
        subprocess.run(["docker","buildx","prune","--force",*filters],check=True)
