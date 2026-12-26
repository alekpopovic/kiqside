// Run from the repository root after npm ci in scripts/browser.
const fs = require('node:fs');
const { chromium } = require('../scripts/browser/node_modules/playwright-core');
const mark = `<rect width="64" height="64" rx="17" fill="#6846ed"/>
<path fill="white" d="M14 15h10v34H14zM27 32l13-17h12L39 32l13 17H40z"/>
<path fill="#67efd4" d="M27 32l13-17h12L39 32z"/>`;
const word = (color) => mark + `<text x="78" y="48" font-family="Lato,Arial,sans-serif" font-weight="900" font-size="46" letter-spacing="-2" fill="${color}">Kiqside</text>`;
function svg(w,h,body) {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" role="img" aria-label="Kiqside">${body}</svg>\n`;
}
const lines = Array.from({length:13},(_,i)=>`<path d="M630 ${670-i*20}h125l245 -340h300" stroke="${i===5?'#67efd4':'#927bff'}" stroke-width="${i===5?16:5}" opacity="${i===5?1:0.18+i*.045}" fill="none"/>`).join('');
const files = {
  mark: svg(64,64,mark),
  wordmark: svg(240,64,word('#15162b')),
  inverse: svg(240,64,word('white')),
  social: svg(1280,640,`<rect width="1280" height="640" fill="#131429"/>${lines}
  <g transform="translate(84 82) scale(1.35)">${word('white')}</g>
  <g font-family="Lato,Arial,sans-serif" fill="white" font-size="80" font-weight="900" letter-spacing="-3">
  <text x="84" y="312">Background jobs</text><text x="84" y="407">for <tspan fill="#67efd4">Elixir.</tspan></text></g>
  <text x="86" y="548" font-family="Lato,Arial,sans-serif" font-size="30" fill="#c5c6e6">Queues   ·   Workflows   ·   Live monitoring</text>`)
};
(async()=>{
  const browser = await chromium.launch({executablePath:process.env.CHROMIUM_PATH});
  try {
    for (const [name,source] of Object.entries(files)) {
      fs.writeFileSync('branding/'+name+'.svg',source);
      const page=await browser.newPage({deviceScaleFactor:name==='mark'?8:name==='social'?1:3});
      await page.setContent('<style>body{margin:0}</style>'+source);
      await page.locator('svg').screenshot({path:'branding/'+name+'.png',omitBackground:true});
      await page.close();
    }
    fs.writeFileSync('kiqside_web/priv/mark.svg',files.mark);
    for(const file of ['mark.svg','inverse.svg','social.png']) fs.copyFileSync('branding/'+file,'docs/assets/'+file);
  } finally {await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
