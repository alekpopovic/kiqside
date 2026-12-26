const token = document.querySelector('meta[name="csrf-token"]').content;
const live = new LiveView.LiveSocket("/live", Phoenix.Socket, {hooks: {Designer}, params: () => {
  let theme, locale;
  try { theme = localStorage.getItem('kiqside.theme'); locale = localStorage.getItem('kiqside.locale'); } catch {}
  return {_csrf_token: token, theme, locale};
}});
live.connect();

document.addEventListener("dragstart", (event) => {
  if (event.target.id !== "priority-handle") return;
  const input = document.querySelector("#transfer [name=job_id]");
  event.dataTransfer.setData("application/x-kiqside", input.value.trim());
});
document.addEventListener("dragover", (event) => {
  if (event.target.closest("[data-drop-queue]") && event.dataTransfer.types.includes("application/x-kiqside")) event.preventDefault();
});
document.addEventListener("drop", (event) => {
  const row = event.target.closest("[data-drop-queue]");
  const ids = event.dataTransfer.getData("application/x-kiqside");
  const form = document.getElementById("transfer");
  if (!row || !ids || !form || ids !== form.elements.job_id.value.trim()) return;
  event.preventDefault();
  if (!confirm(kiqsideLabel("Move selected jobs to the front of ") + row.dataset.dropQueue + "?")) return;
  form.elements.queue.value = row.dataset.dropQueue;
  form.elements.position.value = "front";
  form.requestSubmit();
});

document.addEventListener('change', (event) => {
  if (event.target.matches('#ks select[name=locale]')) {
    try { localStorage.setItem('kiqside.locale', event.target.value); } catch {}
  }
  if (event.target.matches('#ks select[name=theme]')) {
    try { localStorage.setItem('kiqside.theme', event.target.value); } catch {}
  }
});

document.addEventListener('dragstart', e => {
  const item = e.target.closest('[data-step]');
  if (item) e.dataTransfer.setData('application/x-step',item.dataset.step);
});
document.addEventListener('dragover', e => {
  if (e.target.closest('[data-step]') && e.dataTransfer.types.includes('application/x-step')) e.preventDefault();
});
document.addEventListener('drop', e => {
  const target = e.target.closest('[data-step]');
  const parent = e.dataTransfer.getData('application/x-step');
  const form = document.getElementById('link-step');
  if (!target || !parent || !form) return;
  e.preventDefault();
  form.elements.parent.value = parent;
  form.elements.child.value = target.dataset.step;
  form.requestSubmit();
});

window.addEventListener('phx:clear-secrets', () => {
  document.querySelectorAll('#ks input[type=password]').forEach(el => { el.value = ''; });
});
function openCommands() {
  const links = Array.from(document.querySelectorAll('#ks nav a'));
  if (!links.length || document.querySelector('#ks-commands')) return;
  const dialog = document.createElement('dialog');
  dialog.id = 'ks-commands';
  dialog.setAttribute('aria-label', kiqsideLabel('Go to page or filter history'));
  const input = document.createElement('input');
  input.name = 'q';
  input.type = 'search';
  input.placeholder = kiqsideLabel('Page, queue:default, job ID…');
  input.setAttribute('aria-label', kiqsideLabel('Go to page or filter history'));
  const list = document.createElement('div');
  dialog.append(input, list);
  dialog.onclose = () => dialog.remove();
  function render() {
    list.replaceChildren();
    const query = input.value.trim();
    function option(label, action) {
      const button = document.createElement('button');
      button.textContent = label;
      button.onclick = () => { dialog.close(); action(); };
      list.append(button);
    }
    for (const link of links) {
      const name = link.textContent.trim();
      const view = new URL(link.href).searchParams.get('view');
      if (name.toLowerCase().includes(query.toLowerCase()) || view === query.toLowerCase()) {
        option(name, () => link.click());
      }
    }
    const history = links.find(link => link.href.endsWith('view=history'));
    const search = term => {
      const apply = () => {
        const field = document.querySelector('#ks[data-view=history] input[name=q]');
        if (!field) return;
        field.value = term;
        field.dispatchEvent(new Event('input', {bubbles:true}));
        field.focus();
      };
      if (history.hasAttribute('aria-current')) apply();
      else {
        window.addEventListener('phx:page-loading-stop', apply, {once:true});
        history.click();
      }
    };
    if(query && history){
      option(kiqsideLabel('Filter history · ') + query,()=>search(query));
      for(const key of ['id','worker','queue','workflow_id']){
        option(key+' · '+query,()=>search(key+':'+query));
      }
    }
  }
  input.oninput = render;
  dialog.onkeydown = event => {
    if (event.key === 'Enter' && event.target === input) list.firstElementChild?.click();
    if (['ArrowDown','ArrowUp'].includes(event.key)) {
      event.preventDefault();
      const items = [input, ...list.children];
      const offset = event.key === 'ArrowDown' ? 1 : -1;
      items[(items.indexOf(event.target) + offset + items.length) % items.length].focus();
    }
  };
  document.body.append(dialog);
  render();
  dialog.showModal();
  input.focus();
}
document.addEventListener('keydown', event => {
  if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 'k') {
    event.preventDefault();
    openCommands();
  }
});
document.addEventListener("input", event => {
  if (event.target.id !== "dag-zoom") return;
  const graph = document.querySelector("#ks .dag");
  if (graph) graph.style.zoom = Number(event.target.value) / 100;
});

// Explicit local preferences only. Never persist job arguments or credentials.
function preferenceKey(root, name) {
  return JSON.stringify(["kiqside", root.dataset.user, root.dataset.tenant, name]);
}
function applyLayout() {
  const root = document.querySelector("#ks");
  if (!root) return;
  try {
    const label = localStorage.getItem(preferenceKey(root, "widget")) || "Running";
    const picker = root.querySelector("#leading-widget");
    const hidden = JSON.parse(localStorage.getItem(preferenceKey(root, "hidden")) || "[]");
    const layout = JSON.parse(localStorage.getItem(preferenceKey(root, "layout")) || "{}");
    if (picker) picker.value = label;
    for(const row of root.querySelectorAll("[data-layout-row]")){
      const entry = layout[row.dataset.layoutRow];
      if(entry){row.querySelector("[data-order]").value=entry.order;row.querySelector("[data-span]").value=entry.span;}
    }
    for (const field of root.querySelectorAll("#layout-preference input")) field.checked = !hidden.includes(field.value);
    for (const item of root.querySelectorAll(".metrics article")) {
      item.hidden = hidden.includes(item.querySelector(".metric")?.dataset.label);
      const id=item.querySelector(".metric")?.dataset.label;
      item.style.order = id===label ? "-1" : layout[id]?.order || "";
      item.style.gridColumn = layout[id]?.span==="2" ? "span 2" : "";
    }
  } catch { /* Private browsing can disable persistence. */ }
}
document.addEventListener("click", event => {
  const action = event.target.closest("[data-preference]")?.dataset.preference;
  if (!action) return;
  const root = document.querySelector("#ks");
  const message = root.querySelector("#preference-status");
  const field = root.querySelector("input[name=q]");
  const key = preferenceKey(root, "filter:" + root.dataset.view);
  try {
    if (action === "widget") {
      const hidden = Array.from(root.querySelectorAll("#layout-preference input:not(:checked)"), el => el.value);
      if (hidden.length === 4) { message.textContent = kiqsideLabel("Keep at least one metric visible"); return; }
      const layout = {};
      for(const row of root.querySelectorAll("[data-layout-row]")){
        layout[row.dataset.layoutRow]={order:row.querySelector("[data-order]").value,span:row.querySelector("[data-span]").value};
      }
      localStorage.setItem(preferenceKey(root,"layout"),JSON.stringify(layout));
      localStorage.setItem(preferenceKey(root, "hidden"), JSON.stringify(hidden));
      localStorage.setItem(preferenceKey(root, "widget"), root.querySelector("#leading-widget").value);
      message.textContent = kiqsideLabel("Layout saved on this browser");
    } else if (action === "save") {
      localStorage.setItem(key, field.value);
      message.textContent = kiqsideLabel("Filter saved on this browser");
    } else if (action === "forget") {
      localStorage.removeItem(key);
      message.textContent = kiqsideLabel("Saved filter removed");
    } else if (action === "load") {
      const saved = localStorage.getItem(key);
      if (saved !== null) {
        field.value = saved;
        field.dispatchEvent(new Event("input", {bubbles:true}));
      }
      message.textContent = saved === null ? kiqsideLabel("No saved filter") : kiqsideLabel("Filter loaded");
    }
  } catch { message.textContent = kiqsideLabel("Browser storage unavailable"); }
});
window.addEventListener("phx:page-loading-stop", applyLayout);
window.addEventListener("pageshow", applyLayout);

const previousDead = new Map();
function checkDeadJobs() {
  const root = document.querySelector('#ks');
  const raw = root?.querySelector('aside[data-dead]')?.dataset.dead;
  if (raw == null) return;
  const key = preferenceKey(root, 'notify');
  const last = previousDead.get(key);
  const count = Number(raw);
  previousDead.set(key, count);
  try {
    const active = localStorage.getItem(key) === 'on' && window.Notification?.permission === 'granted';
    const button = root.querySelector('#notify-dead');
    if (button) {
      const label = active ? kiqsideLabel('Disable desktop alerts') : kiqsideLabel('Enable desktop alerts');
      if (button.textContent !== label) button.textContent = label;
    }
    if (active && count > last && document.hidden) {
      new Notification('Kiqside', {body: kiqsideLabel('Dead jobs increased to ') + count, tag: 'kiqside-dead'});
    }
  } catch {}
}
document.addEventListener('click', async event => {
  if (event.target.id !== 'notify-dead') return;
  const root = document.querySelector('#ks');
  const status = root.querySelector('#notify-state');
  const key = preferenceKey(root, 'notify');
  try {
    const enabled = localStorage.getItem(key) === 'on' && window.Notification?.permission === 'granted';
    if (!enabled && await Notification.requestPermission() !== 'granted') throw new Error();
    localStorage.setItem(key, enabled ? 'off' : 'on');
    status.textContent = enabled ? kiqsideLabel('Alerts off') : kiqsideLabel('Alerts on while this tab is hidden');
    checkDeadJobs();
  } catch { status.textContent = kiqsideLabel('Notifications unavailable or blocked'); }
});
window.setInterval(checkDeadJobs, 2000);

for (const type of ['focusin','pointerover','click']) {
  document.addEventListener(type, event => {
    const bar = event.target.closest('.trend-bars [data-value]');
    if (bar) document.getElementById('bar-info').textContent = bar.dataset.value;
    if (type === 'click' && event.target.id === 'print-analytics') window.print();
  });
}

if ('serviceWorker' in navigator && window.isSecureContext) {
  navigator.serviceWorker.register('/dashboard-sw.js').catch(()=>{});
}
function revealMobilePage() {
  if (innerWidth > 900) return;
  const nav = document.querySelector('#ks nav');
  const item = nav?.querySelector('[aria-current=page]');
  if (item) nav.scrollLeft += item.getBoundingClientRect().left - nav.getBoundingClientRect().left - 12;
}
window.addEventListener('phx:page-loading-stop', revealMobilePage);
window.addEventListener('resize', revealMobilePage);
