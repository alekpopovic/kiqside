// Never cache private dashboard pages or API data.
self.addEventListener('fetch', event => {
  if (event.request.method !== 'GET' || event.request.mode !== 'navigate') return;
  const path = new URL(event.request.url).pathname;
  if (!['/', '/login'].includes(path)) return;
  event.respondWith(fetch(event.request).catch(() => {
    const lang = (self.navigator.language || 'en').split('-')[0];
    const [text, retry] = ({
      sr:['Veza je prekinuta','Pokušaj ponovo'],
      hr:['Veza je prekinuta','Pokušaj ponovno']
    })[lang] || ['Connection lost','Try again'];
    return new Response(`<!doctype html><meta name="viewport" content="width=device-width"><title>Kiqside</title>
      <main style="font:18px system-ui;margin:15vh auto;max-width:22em;padding:24px"><b>Kiqside</b><h1>${text}</h1><a href="/">${retry}</a></main>`,
      {status:503,headers:{'Content-Type':'text/html;charset=utf-8','Cache-Control':'no-store'}});
  }));
});
