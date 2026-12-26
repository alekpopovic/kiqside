#!/usr/bin/env bash
# Run from the checkout root with the web test dependencies installed.
set -euo pipefail
export PREVIEW_HTML=$(mktemp --suffix=.html)
trap 'rm -f "$PREVIEW_HTML"' EXIT
(cd kiqside_web; MIX_ENV=test mix run --no-start ../branding/preview.exs)
node <<'JS'
const { chromium } = require('./scripts/browser/node_modules/playwright-core');
(async()=>{
 const browser = await chromium.launch({executablePath:process.env.CHROMIUM_PATH});
 const page = await browser.newPage({viewport:{width:1360,height:920}});
 await page.goto('file://'+process.env.PREVIEW_HTML);
 await page.screenshot({path:'docs/assets/dashboard.png',fullPage:true});
 await browser.close()
})();
JS
zip -q -j docs/assets/kiqside-brand.zip branding/*.png branding/*.svg branding/README.md LICENSE
