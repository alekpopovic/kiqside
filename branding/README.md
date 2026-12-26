# Kiqside identity

Use the K mark for the favicon and avatar, the dark wordmark on white,
and the inverse wordmark on ink. Keep at least a quarter of the symbol
width clear on each side. Preserve proportions and use the mark alone
below 120 px. The two strokes represent a queue and a branching workflow.

| Token | Hex | Use |
|---|---|---|
| Ink | #131429 | Navigation and presentation backgrounds |
| Violet | #6846ED | Actions and mark |
| Mint | #67EFD4 | Highlights on ink |
| Cloud | #F6F7FB | Dashboard canvas |

Use Lato Black for the wordmark and system sans for the interface.
The 1280 × 640 social PNG fits GitHub social previews. The 512 × 512
mark PNG fits avatars. SVG files are editable. PNGs preserve the typeface.

To regenerate, install Lato, run `npm ci --prefix scripts/browser`, set
`CHROMIUM_PATH` to a Chromium executable and run `node branding/build.cjs`
from the project root. This also syncs the web package and Pages assets.

Run `bash branding/preview.sh` after installing the web test dependencies
and zip. It renders the dashboard with sample data and refreshes the public
preview and brand archive. The static GitHub Pages source is `main:/docs`.
It has no connection to a running Kiqside installation.
