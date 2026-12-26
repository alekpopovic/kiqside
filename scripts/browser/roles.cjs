// Only use the disposable verification stack. Creates temporary test accounts.
const { chromium } = require('playwright-core');
const { randomBytes } = require('node:crypto');
const assert = require('node:assert/strict');
const baseURL = process.env.KIQSIDE_URL;
assert(/^http:\/\/localhost:1\d{4}$/.test(baseURL) && /^(ksverify|k7ui)/.test(process.env.COMPOSE_PROJECT_NAME));
(async () => {
  const browser = await chromium.launch({executablePath:process.env.CHROMIUM_PATH});
  const login = async (name,password) => {
    const page = await browser.newPage({baseURL});
    page.on('dialog',d=>d.accept());
    await page.goto('/login');
    await page.getByLabel('Username').fill(name);
    await page.getByLabel('Password').fill(password);
    await page.locator('form button').click();
    await page.waitForSelector('.phx-connected');
    return page;
  };
  try {
    const admin = await login('admin',process.env.ADMIN_PASSWORD);
    await admin.locator('nav a[href$="view=users"]').click();
    const pass = randomBytes(20).toString('hex');
    for(const role of ['viewer','operator']){
      const name = role + randomBytes(5).toString('hex');
      const form=admin.locator('#user-form');
      await form.locator('[name=name]').fill(name);
      await form.locator('[name=password]').fill(pass);
      await form.locator('select').selectOption(role);
      await form.locator('button').click();
      const row=admin.locator('p').filter({hasText:name}).filter({hasText:'Remove'});
      await row.waitFor();
      const pages=await Promise.all([login(name,pass),login(name,pass)]);
      for(const page of pages){
        assert.equal(await page.locator('nav a[href$="view=users"]').count(),0);
        await page.locator('nav a[href$="view=queues"]').click();
        await page.waitForSelector('nav a[aria-current][href$="view=queues"]');
        assert.equal(await page.locator('form#transfer').count(),role==='viewer'?0:1);
        assert.equal(await page.locator('form[phx-submit=scale]').count(),0);
      }
      await row.locator('button').click();
      for (const page of pages) await page.waitForURL('**/login');
    }
    const token = () => randomBytes(32).toString('hex');
    const form=admin.locator('#key-form');
    const name='check'+token().slice(0,8);
    const status=async key => (await admin.request.get('/stats',{headers:{Authorization:'Bearer '+key,'X-Kiqside-Client':'api'}})).status();
    let previous;
    for(let i=0;i<2;i++){
      const key=token();
      await form.locator('[name=name]').fill(name);
      await form.locator('[name=token]').fill(key);
      await form.locator('button').click();
      await admin.waitForFunction(()=>document.querySelector('#key-form input[type=password]').value==='');
      assert.equal(await status(key),200);
      if(previous)assert.equal(await status(previous),401);
      previous=key;
    }
    await admin.locator('p').filter({hasText:name}).locator('button').click();
    await admin.locator('p').filter({hasText:name}).waitFor({state:'detached'});
    assert.equal(await status(previous),401);
    console.log('Concurrent viewer and operator sessions, revocation and API key rotation passed');
  } finally {await browser.close()}
})().catch(err=>{console.error(err);process.exitCode=1});
