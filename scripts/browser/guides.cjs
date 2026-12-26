const {chromium} = require("playwright-core");
const assert = require("node:assert/strict");
const {pathToFileURL} = require("node:url");
(async () => {
  const browser = await chromium.launch({executablePath:process.env.CHROMIUM_PATH});
  try {
    const page = await browser.newPage();
    const errors = [];
    page.on("pageerror", error => errors.push(error.message));
    for(const width of [360,1280]) {
      await page.setViewportSize({width,height:900});
      for (const file of ["index","demo","guide"]) {
        await page.goto(pathToFileURL(require("node:path").resolve(__dirname, "../../docs", file+".html")).href);
        assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth && [...document.images].every(img=>img.naturalWidth)),file);
      }
      for (const metric of ["commands","throughput","wait","cpu"]) {
        await page.selectOption("#metric",metric);
        assert.equal(await page.locator("#bars li").count(),9);
        assert(!/NaN|undefined/.test(await page.textContent("#bars")));
      }
      await page.emulateMedia({colorScheme:"dark"});
      assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
      await page.fill("#query","backup");
      assert(await page.locator("#matches a").count());
      await page.selectOption("#endpoint","GET /jobs/{id}");
      await page.fill("#parameters input","demo id");
      assert.match(await page.textContent("#command"),/jobs\/demo%20id/);
    }
    assert.deepEqual(errors,[]);
    console.log("All public pages, search and request previews passed");
  } finally { await browser.close(); }
})();
