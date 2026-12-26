const {chromium} = require('playwright-core');
const {GIFEncoder,quantize,applyPalette} = require('gifenc');
const {PNG} = require('pngjs');
const fs = require('node:fs');
const assert = require('node:assert/strict');
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROMIUM_PATH});
 try{
  const p=await browser.newPage({viewport:{width:1024,height:720}});
  await p.goto('file://'+process.cwd()+'/docs/demo.html');
  const gif=GIFEncoder();
  for(const action of [null,'step','step','add','step','toggle','step','toggle','step','step','step']){
    if(action)await p.click('#'+action);
    const {data,width,height}=PNG.sync.read(await p.screenshot());
    const palette=quantize(data,128);
    gif.writeFrame(applyPalette(data,palette),width,height,{palette,delay:650});
  }
  assert.match(await p.innerText('#stats'),/36 pending · 24 completed/);
  await p.fill('#query','cron');
  assert(await p.locator('#results a').count());
  await p.setViewportSize({width:360,height:750});
  assert(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
  gif.finish();
  fs.writeFileSync('docs/assets/demo.gif',gif.bytes());
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
