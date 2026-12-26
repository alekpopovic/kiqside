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
