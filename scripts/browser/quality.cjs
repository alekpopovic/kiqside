const {chromium}=require('playwright-core');
const assert=require('node:assert/strict');
const {PNG}=require('pngjs');
const fs=require('node:fs');
const path=require('node:path');
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROMIUM_PATH});
 try{
  const page=await browser.newPage({baseURL:process.env.KIQSIDE_URL || 'http://localhost:4000',viewport:{width:1360,height:920}});
  page.setDefaultTimeout(45000);
  await page.goto('/login');
  await page.getByLabel('Username').fill('admin');
  await page.getByLabel('Password').fill(process.env.ADMIN_PASSWORD||'local-example-only');
  await page.locator('form button').click();
  await page.waitForSelector('.phx-connected');
  await page.addScriptTag({path:require.resolve('axe-core/axe.min.js')});
  const failures=[];
  for(const key of ['overview','queues','jobs','failed','scheduled','analytics','workers','history','workflows','nodes','logs','audit','cron','settings','alerts','users']){
    const link='nav a[href$="view='+key+'"]';
    await page.locator(link).click();
    await page.locator(link+'[aria-current]').waitFor();
    const violations=await page.evaluate(async()=> (await axe.run('#ks',{runOnly:['wcag2a','wcag2aa'],resultTypes:['violations']})).violations.filter(v=>['serious','critical'].includes(v.impact)).map(v=>[v.id,v.nodes[0].target]));
    if(violations.length) failures.push([key,violations]);
    await page.setViewportSize({width:360,height:800});
    assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),key);
    await page.setViewportSize({width:1360,height:920});
  }
  const navigate = async view => {
    const link = page.locator('nav a[href$="view=' + view + '"]');
    await link.click();
    await page.locator('nav a[href$="view=' + view + '"][aria-current]').waitFor();
  };
  if (process.env.KIQSIDE_TENANTS === 'east,west' && process.env.KIQSIDE_TENANT_QUOTAS) {
    await navigate('overview');
    await page.selectOption('select[name=tenant]', 'east');
    await page.getByRole('heading', {name:'Tenant usage'}).waitFor();
    const quota = JSON.parse(process.env.KIQSIDE_TENANT_QUOTAS).east;
    assert.deepEqual(await page.locator('meter').evaluateAll(all => all.map(m => m.max)),
      [quota.outstanding, quota.concurrency]);
    await page.selectOption('select[name=tenant]', '');
    await page.locator('#ks:not([data-tenant])').waitFor();
    assert.equal(await page.locator('meter').count(), 0);
  }
  await navigate('queues');
  await page.locator('[data-drop-queue] a').first().click();
  await page.locator('#queue-detail a').last().click();
  await page.locator('#ks[data-view=history] input[name=q][value^="queue:"]').waitFor();
  await navigate('analytics');
  await page.selectOption('select[name=days]', '90');
  await page.locator('.trend-bars button').nth(89).waitFor();
  assert.equal(await page.locator('.heat td').count(), 168);
  await page.selectOption('select[name=range]', '3600');
  await page.getByText(/previous period/).waitFor();
  await navigate('settings');
  for (const [locale, title] of [['sr','Podešavanja'], ['hr','Postavke'], ['en','Settings']]) {
    await page.selectOption('select[name=locale]', locale);
    const save = {sr:'Sačuvaj raspored',hr:'Spremi raspored',en:'Save layout'};
    await page.getByRole('button', {name: save[locale], exact:true}).waitFor();
    await page.getByRole('heading', {name:title, exact:true}).waitFor();
  }
  await navigate('logs');
  const query = page.getByLabel('Filter logs');
  await query.fill('queue:default');
  await page.getByText('Save filter',{exact:true}).click();
  await query.fill('');
  await page.getByText('Load filter',{exact:true}).click();
  assert.equal(await query.inputValue(),'queue:default');
  await page.getByText('Forget filter',{exact:true}).click();
  await navigate('settings');
  await page.selectOption('#leading-widget','Dead');
  await page.selectOption('[data-layout-row=Dead] [data-span]','2');
  await page.getByText('Save layout',{exact:true}).click();
  await navigate('overview');
  await page.waitForFunction(() => document.querySelector('[data-label="Dead"]')?.closest('article')?.style.order === '-1');
  await page.waitForFunction(() => document.querySelector('[data-label="Dead"]')?.closest('article')?.style.gridColumn.startsWith('span 2'));
  await page.keyboard.press('Control+k');
  await page.locator('input[name=q]:focus').waitFor();
  await page.locator('#ks-commands input').fill('nodes');
  await page.keyboard.press('Enter');
  await page.locator('#ks[data-view=nodes]').waitFor();
  assert.deepEqual(failures,[]);
  if(process.env.PREVIEW_HTML){
    await page.goto('file://'+process.env.PREVIEW_HTML);
    const png=PNG.sync.read(await page.screenshot({fullPage:true}));
    const reference=PNG.sync.read(fs.readFileSync(path.resolve(__dirname,'../../docs/assets/dashboard.png')));
    assert.equal(png.width,reference.width);
    assert.equal(png.height,reference.height);
    let changed=0;
    for(let i=0;i<png.data.length;i++) if(Math.abs(png.data[i]-reference.data[i])>32)changed++;
    assert(changed/png.data.length < 0.01,'Dashboard changed by more than 1%');
  }
  console.log('16 routes passed accessibility, responsive layout and keyboard navigation checks');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
