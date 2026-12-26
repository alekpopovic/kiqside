const {chromium} = require("playwright-core");
const assert = require("node:assert/strict");
const {pathToFileURL} = require("node:url");
(async () => {
  const {kiqside} = await import('../../docs/kiqside.mjs');
  const request = kiqside('http://localhost:4000','test-only');
  assert.throws(() => kiqside('http://example.org'));
  await assert.rejects(request('GET /jobs/{id}', {id:'..'}));
  await assert.rejects(request('DELETE /stats'));
  const previous = global.fetch;
  global.fetch = async (url, opts) => {
    assert.equal(url.pathname,'/jobs/example%20id');
    assert.equal(opts.headers.Authorization,'Bearer test-only');
    assert.equal(opts.redirect,'error');
    return Response.json({ok:true});
  };
  assert.deepEqual(await request('GET /jobs/{id}',{id:'example id'}),{ok:true});
  global.fetch = previous;
  const browser = await chromium.launch({executablePath:process.env.CHROMIUM_PATH});
  try {
    const page = await browser.newPage();
    const errors = [];
    page.on("pageerror", error => errors.push(error.message));
    for(const width of [360,1280]) {
      await page.setViewportSize({width,height:900});
      for (const file of ["index","demo","status","start","plugins","guide"]) {
        await page.goto(pathToFileURL(require("node:path").resolve(__dirname, "../../docs", file+".html")).href);
        assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth && [...document.images].every(img=>img.naturalWidth)),file);
        if(file === "status"){
          await page.selectOption("#measure","wait");
          assert.equal(await page.locator("#samples meter").count(),5);
          assert.equal(await page.locator("#storage meter").count(),3);
        }
        if(file === "start"){
          await page.selectOption("#path","compose");
          await page.click("#next");
          assert.match(await page.textContent("#snippet"),/make dev/);
        }
        if (file === "plugins") {
          await page.fill("#query", "counters");
          assert.equal(await page.locator("article:visible").count(), 1);
          assert.equal(await page.locator("article:visible a").getAttribute("href"), "plugins/job_totals.ex");
        }
      }
      for (const metric of ["commands","throughput","wait","cpu"]) {
        await page.selectOption("#metric",metric);
        assert.equal(await page.locator("#bars li").count(),9);
        assert(!/NaN|undefined/.test(await page.textContent("#bars")));
      }
      await page.emulateMedia({colorScheme:"dark"});
      assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
      await page.selectOption("#worker-queue","low");
      await page.selectOption("#attempts","5");
      assert.match(await page.textContent("#example"),/queue: :low, max_retries: 5/);
      await page.fill("#query","backup");
      assert(await page.locator("#matches a").count());
      await page.selectOption("#endpoint","GET /jobs/{id}");
      await page.fill("#parameters input","demo id");
      await page.selectOption("#response-status","404");
      assert.match(await page.textContent("#example-response"),/Unknown ID/);
      assert.match(await page.textContent("#command"),/jobs\/demo%20id/);
    }
    for(const id of ['8.0.0-rc.2','8.0.0-rc.3','8.0.0-rc.4']){
      await page.selectOption('#edition',id);
      await page.waitForFunction(id=>document.querySelector('#api-version')?.textContent===id,id);
      await page.fill('#query','backup');
      assert((await page.locator('#matches a').first().getAttribute('href')).includes('/v'+id+'/'));
    }
    assert.deepEqual(errors,[]);
    console.log("All public pages, search and request previews passed");
  } finally { await browser.close(); }
})();
