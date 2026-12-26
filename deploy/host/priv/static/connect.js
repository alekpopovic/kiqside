const token = document.querySelector('meta[name="csrf-token"]').content;
const live = new LiveView.LiveSocket("/live", Phoenix.Socket, {params: () => {
  let theme;
  try { theme = localStorage.getItem('kiqside.theme'); } catch {}
  return {_csrf_token: token, theme};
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
  if (!confirm("Move selected jobs to the front of " + row.dataset.dropQueue + "?")) return;
  form.elements.queue.value = row.dataset.dropQueue;
  form.elements.position.value = "front";
  form.requestSubmit();
});

document.addEventListener('change', (event) => {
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
let focusSearch = false;
document.addEventListener('keydown', e => {
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
    e.preventDefault();
    const input = document.querySelector('#ks input[name=q]');
    if (input) input.focus();
    else { focusSearch = true; document.querySelector('#search-jobs')?.click(); }
  }
});
window.addEventListener('phx:page-loading-stop', () => {
  if (focusSearch) document.querySelector('#ks input[name=q]')?.focus();
  focusSearch = false;
});

document.addEventListener("input", event => {
  if (event.target.id !== "dag-zoom") return;
  const graph = document.querySelector("#ks .dag");
  if (graph) graph.style.zoom = Number(event.target.value) / 100;
});
