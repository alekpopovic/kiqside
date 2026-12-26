const { chromium } = require('playwright-core');
const {randomBytes}=require('node:crypto');
const assert=require('node:assert/strict');
const baseURL=process.env.KIQSIDE_URL;
assert(/^http:\/\/localhost:1\d{4}$/.test(baseURL) && /^ksverify/.test(process.env.COMPOSE_PROJECT_NAME));
(async()=>{
  const browser=await chromium.launch({executablePath:process.env.CHROMIUM_PATH});
  try {
    const context=await browser.newContext({baseURL});
    const page=await context.newPage();
    page.setDefaultTimeout(12000);
    page.on('dialog',d=>d.accept());
    page.on('response',r=>{if(r.url().includes('/passkeys/')) console.log(new URL(r.url()).pathname,r.status())});
    const client=await context.newCDPSession(page);
    await client.send('WebAuthn.enable');
    await client.send('WebAuthn.addVirtualAuthenticator',{options:{protocol:'ctap2',transport:'internal',hasResidentKey:true,hasUserVerification:true,isUserVerified:true,automaticPresenceSimulation:true}});
    const name='passkey'+randomBytes(6).toString('hex');
    const password=randomBytes(24).toString('hex');
    const credentials=async(user,pass)=>{
      await page.goto('/login');
      await page.getByLabel('Username').fill(user);
      await page.getByLabel('Password').fill(pass);
    };
    await credentials('admin',process.env.ADMIN_PASSWORD);
    await page.locator('form button').click();
    await page.waitForSelector('.phx-connected');
    await page.locator('nav a[href$="view=users"]').click();
    const form=page.locator('#user-form');
    await form.locator('[name=name]').fill(name);
    await form.locator('[name=password]').fill(password);
    await form.locator('select').selectOption('viewer');
    await form.locator('button').click();
    await page.locator('p').filter({hasText:name}).filter({hasText:'Remove'}).waitFor();
    await context.clearCookies();
    await credentials(name,password);
    await page.locator('[data-passkey=register]').click();
    await page.waitForSelector('.phx-connected');
    await context.clearCookies();
    await page.goto('/login');
    await page.locator('[data-passkey=login]').click();
    await page.waitForSelector('.phx-connected');
    assert.equal(await page.locator('nav a[href$="view=users"]').count(),0);
    assert.equal(await page.locator('#ks').getAttribute('data-user'),name);
    console.log('Verified discoverable passkey registration and fresh sign-in');
  }finally{await browser.close()}
})();
