"""Build a local full-text index of public guides, separated at Markdown headings."""
import json
from pathlib import Path
import re

guides = []
for file in ["README.md", "ROADMAP.md", "ARCHITECTURE.md", "MIGRATION.md", "BENCHMARKS.md", "OPERATIONS.md", "UPGRADING.md", "kiqside_web/README.md", "deploy/COMPOSE.md", "sdk/README.md"]:
    source = re.sub(r"```.*?```", "", Path(file).read_text(), flags=re.S)
    parts = re.split(r"^#{1,3} (.+)$", source, flags=re.M)
    for title, body in zip(parts[1::2], parts[2::2]):
        anchor = re.sub(r"[^\w -]", "", title.lower()).replace(" ", "-")
        guides.append(dict(file=file, title=title, anchor=anchor, text=title+" "+body.strip()))
Path("docs/guides.js").write_text("window.guides="+json.dumps(guides)+";\n")
spec = Path("deploy/host/priv/openapi.json").read_text()
Path("docs/openapi.json").write_text(spec)
with Path("docs/guides.js").open("a") as file:
    file.write("window.api=" + json.dumps(json.loads(spec)) + ";\n")

# Keep the downloadable Node client restricted to operations in this spec.
operations = {method.upper()+" "+path: bool(op.get("security", json.loads(spec)["security"]))
              for path, methods in json.loads(spec)["paths"].items() for method, op in methods.items()}
template = Path("scripts/client.mjs.in").read_text()
Path("docs/kiqside.mjs").write_text(template.replace("__OPERATIONS__",json.dumps(operations,indent=2)))

samples = {k: json.loads(Path(f"docs/{k}.json").read_text()) for k in ("concurrency","stores")}
Path("docs/status-data.js").write_text("window.samples="+json.dumps(samples)+";\n")
