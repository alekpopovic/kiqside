const query = document.querySelector('#query');
const cards = [...document.querySelectorAll('article')];
function filterPlugins() {
  const term = query.value.trim().toLowerCase();
  for (const card of cards) card.hidden = !card.textContent.toLowerCase().includes(term);
  const count = cards.filter(card => !card.hidden).length;
  document.querySelector('#count').textContent = count ? count + ' of ' + cards.length + ' plugins' : 'No matches. Try a shorter search.';
}
query.addEventListener('input', filterPlugins);
filterPlugins();
