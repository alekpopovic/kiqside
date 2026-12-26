const assert = require('node:assert/strict');
const { chromium } = require('playwright-core');

async function check() {
  const baseURL = process.env.KIQSIDE_URL || 'http://localhost:4000';
  const password = process.env.ADMIN_PASSWORD || 'local-example-only';
  const browser = await chromium.launch({executablePath: process.env.CHROMIUM_PATH});
  try {
    const page = await browser.newPage({baseURL, ignoreHTTPSErrors: process.env.LOCAL_TLS === '1'});
    const errors = [];
    page.on('pageerror', e => errors.push(e.message));
    page.setDefaultTimeout(15000);
    await page.goto('/login');
    await page.selectOption('#login-language', 'sr');
    await page.getByRole('heading', {name:'Prijava na kontrolnu tablu'}).waitFor();
    await page.reload();
    await page.getByLabel('Korisničko ime').waitFor();
    await page.selectOption('#login-language', 'hr');
    await page.getByRole('heading', {name:'Prijava na nadzornu ploču'}).waitFor();
    await page.selectOption('#login-language', 'en');
    await page.getByLabel('Username').fill('admin');
    await page.getByLabel('Password').fill(password);
    await page.getByText('Sign in', {exact:true}).click();
    await page.locator('.phx-connected').first().waitFor();
    const navigate = async (view) => {
      await page.locator('nav a[href$="view=' + view + '"]').click();
      await page.locator('nav a[aria-current=page][href$="view=' + view + '"]').waitFor();
    };
    assert.equal((await page.request.get('/assets/mark.svg')).status(),200);
    for (const view of ['queues','history','analytics','nodes','overview','workflows']) {
      await navigate(view);
      await page.setViewportSize({width:390,height:850});
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth),view);
      await page.setViewportSize({width:1360,height:900});
    }
    await page.reload();
    await page.locator('.phx-connected #workflows').waitFor();
    await navigate('history');
    await navigate('workflows');
    await page.locator('.phx-connected #workflows').waitFor();
    await page.getByLabel('Theme').selectOption('dark');
    await page.locator('#ks[data-theme=dark]').waitFor();
    await page.locator('[name=name]').first().fill('browser-probe');
    await page.locator('[name=args]').fill('["browser"]');
    await page.getByText('Add step',{exact:true}).click();
    await page.getByText('Stage 1',{exact:true}).waitFor();
    await page.locator('#workflow-board summary').click();
    await page.locator('.board button').first().waitFor();
    assert(await page.locator('#design-map rect').count() >= 2);
    await page.getByText('Undo last',{exact:true}).click();
    await page.getByText('Stage 1',{exact:true}).waitFor({state:'hidden'});
    await page.getByText('Redo',{exact:true}).click();
    await page.getByText('Stage 1',{exact:true}).waitFor();
    await navigate('overview');
    await page.goBack();
    await page.getByText('Stage 1',{exact:true}).waitFor();
    await page.locator('#ks[data-theme=dark]').waitFor();
    page.on('dialog',dialog => dialog.accept());
    await page.getByText('Run workflow',{exact:true}).click();
    await page.getByText(/Submitted /).first().waitFor();
    const id = await page.locator('[name=workflow_id]').first().inputValue();
    const headers = {
      authorization: 'Basic ' + Buffer.from('admin:' + password).toString('base64'),
      'X-Kiqside-Client':'api'
    };
    let status;
    for (let i = 0; i < 30 && status !== 'ack'; i++) {
      await page.waitForTimeout(300);
      const response = await page.request.get('/workflows/' + id,{headers});
      assert.equal(response.status(),200);
      status = (await response.json()).steps[0].status;
    }
    assert.equal(status,'ack');
    await page.setViewportSize({width:390,height:850});
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));
    await page.reload();
    await page.locator('.phx-connected #ks[data-theme=dark]').waitFor();
    await page.getByText('Sign out',{exact:true}).click();
    await page.waitForURL('**/login');
    assert.equal((await page.request.get('/')).status(),401);
    assert.deepEqual(errors,[]);
    console.log('Sign-in, LiveView, workflow, mobile layout and logout passed');
  } finally {
    await browser.close();
  }
}

check().catch(error => { console.error(error); process.exitCode = 1; });
