"""Render self-contained, accessible SVG charts from the recorded Redis samples."""
import json
from pathlib import Path
from xml.etree import ElementTree

assets = Path("docs/assets")
mint = "#68efcf"
lavender = "#b9acff"
muted = "#bbc0db"
icons = {
    "queues": "M3 4h18v6H3zM3 14h18v6H3zM7 7h2M7 17h2",
    "metrics": "M3 20h18M6 16v-5M12 16V4M18 16V8",
    "workflow": "M3 3h6v6H3zM15 15h6v6h-6zM15 3h6v6h-6zM9 6h6M6 9v6q0 3 3 3h6",
    "worker": "M4 4h16v16H4zM2 12h6l2-4 4 8 2-4h6",
    "receipt": "M4 3h16v18H4zM8 8h8M8 14l3 3 5-6",
}


def icon(key, color="#6846ed"):
    return f'<path d="{icons[key]}" stroke="{color}" stroke-width="1.8" fill="none" stroke-linecap="round" stroke-linejoin="round"/>'


def write(name, title, width, height, body):
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}" role="img" aria-labelledby="title">
<title id="title">{title}</title>
<g font-family="system-ui, sans-serif" fill="#ffffff">{body}</g></svg>'''
    ElementTree.fromstring(svg)
    (assets / f"{name}.svg").write_text(svg + "\n")


def label(x, y, text, size=18, color="white", weight=600):
    return f'<text x="{x}" y="{y}" font-size="{size}" font-weight="{weight}" fill="{color}">{text}</text>\n'


def box(x, y, w, h, color, r=12):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{color}"/>\n'


for key in icons:
    write(key, key.title(), 24, 24, icon(key))

flow = box(0, 0, 1080, 222, "#14152d", 20)
for i, (key, title, caption) in enumerate([
    ("workflow", "Submit", "Validate payload"),
    ("queues", "Queue", "Wait for capacity"),
    ("worker", "Execute", "Renew the lease"),
    ("receipt", "Acknowledge", "Release children"),
]):
    x = 34 + i * 266
    flow += box(x, 28, 46, 46, "#303155")
    flow += f'<g transform="translate({x+11},39)">{icon(key, mint)}</g>'
    if i < 3:
        flow += f'<path d="M{x+65} 51h172l-7-7m7 7-7 7" stroke="#8e7dfa" stroke-width="2" fill="none"/>'
    flow += label(x, 111, title, 24) + label(x, 140, caption, 17, muted)
flow += label(34, 193, "Lease expired?", 17, mint) + label(192, 193, "Recovery returns unfinished work to the queue. Make side effects idempotent.", 17, muted, 400)
write("lifecycle", "Submission, queue, lease and acknowledgement. Expired leases return to the queue.", 1080, 222, flow)

chart = box(0, 0, 1080, 375, "#14152d", 20)
chart += label(36, 47, "Queue wait by percentile", 27) + label(739, 45, "REDIS    /    5,000 JOBS PER RUN", 16, mint)
for i, name in enumerate(["paced", "burst"]):
    data = json.loads((assets / "runs" / f"{name}.json").read_text())
    x = 34 + 518 * i
    color = [mint, lavender][i]
    chart += box(x, 75, 494, 237, "#222442", 15)
    chart += label(x + 22, 113, ["Paced input", "Bulk burst"][i], 22)
    chart += label(x + 270, 112, f'{data["jobs_per_second"]:,} jobs/sec', 21, color)
    scale = [2, 1000][i]
    for j, (p, us) in enumerate(data["queue_latency_us"].items()):
        y = 156 + j * 45
        assert us <= scale * 1000
        chart += label(x + 22, y, f"P{p}", 16, muted)
        chart += box(x + 75, y-13, 270, 14, "#393c60")
        chart += box(x + 75, y-13, 270 * us / (scale * 1000), 14, color)
        chart += label(x + 355, y, f"{us/1000:.2f} ms", 17)
    chart += label(x+22, 288, f"Scale   0 – {scale:,} ms", 16, muted)
chart += label(34, 350, "32 workers   /   Batch limit 32   /   Local runs on a shared machine   /   Each panel has its own scale", 17, muted)
write("latency", "P95 queue wait was 1.399 ms at 200 jobs per second and 876.302 ms for a bulk burst.", 1080, 375, chart)
