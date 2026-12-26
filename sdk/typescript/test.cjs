const assert = require('node:assert/strict');
const {Client} = require(process.argv[2]);
(async () => {
  const client = new Client('https://example.org','fixture');
  assert.throws(()=>client.job('..'));
  assert.throws(()=>new Client('http://example.org'));
  global.fetch = async (url,opts) => {
    assert.equal(opts.redirect,'error');
    if (url.endsWith('/health')) {
      assert.equal(opts.headers.has('authorization'),false);
      return new Response('',{status:401});
    }
    if (url.endsWith("/openapi.json")) return Response.json({info:{version:"fixture"}});
    assert.equal(url,'https://example.org/workflows/a%20b/signals/done');
    assert.equal(opts.headers.get('authorization'),'Bearer fixture');
    assert.equal(opts.method,'POST');
    return Response.json({status:'ok'});
  };
  await assert.rejects(client.health(),/401/);
  assert.equal((await client.openapi()).info.version,"fixture");
  assert.equal((await client.signal('a b','done')).status,'ok');
})();
