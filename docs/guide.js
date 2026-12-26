const el = id => document.getElementById(id);
const choices = ['8.0.0-rc.4', '8.0.0-rc.3', '8.0.0-rc.2'];
const version = new URLSearchParams(location.search).get('version');
const archive = choices.includes(version);
const revision = archive ? 'v'+version : 'main';
el('edition').value = archive ? version : 'main';
el('edition').onchange = () => { location.search = '?version='+el('edition').value; };
if (archive) {
  const script = document.createElement('script');
  script.src = 'versions/'+version+'.js';
  script.onload = () => {
    el('spec-download').href = 'versions/'+version+'.json';
    initGuide();
  };
  script.onerror = () => { el('matches').textContent = 'Unable to load the archived guide.'; };
  document.head.append(script);
} else initGuide();

function initGuide() {
el('query').oninput = () => {
  const query = el('query').value.trim().toLowerCase();
  const results = window.guides.filter(g => query.split(/\s+/).every(q => g.text.toLowerCase().includes(q)));
  const links = results.slice(0,12).map(g => {
    const a = document.createElement('a');
    a.href = 'https://github.com/alekpopovic/kiqside/blob/' + revision + '/' + g.file + '#' + g.anchor;
    a.textContent = g.title + ' · ' + g.file;
    return a;
  });
  el('matches').replaceChildren(...(query ? links.length ? links : ['No matching guides'] : []));
};
const endpoint = el('endpoint');
function render() {
  const [method, route] = endpoint.value.split(' ');
  const op = window.api.paths[route][method.toLowerCase()];
  el('summary').textContent = op.summary;
  const status = el('response-status');
  status.replaceChildren(...Object.entries(op.responses).map(([code,response])=>new Option(code+' · '+response.description,code)));
  status.onchange = () => {
    const response = op.responses[status.value];
    const content = Object.values(response.content || {})[0];
    const example = content?.example ?? response.description;
    el('example-response').textContent = typeof example === 'string' ? example : JSON.stringify(example,null,2);
    const schema = content?.schema || {};
    el('response-schema').textContent = JSON.stringify(schema.$ref ? window.api.components.schemas[schema.$ref.split('/').pop()] : schema,null,2);
  };
  status.onchange();
  el('parameters').replaceChildren();
  for (const param of op.parameters || []) {
    const label = document.createElement('label');
    const field = document.createElement('input');
    field.name = param.name;
    field.placeholder = param.name;
    field.oninput = preview;
    label.append(param.name, field);
    el('parameters').append(label);
  }
  function preview() {
    let path = route;
    for (const field of el('parameters').querySelectorAll('input')) {
      path = path.replace('{' + field.name + '}', encodeURIComponent(field.value || field.name).replaceAll("'",'%27'));
    }
    const auth = (op.security || window.api.security).length ? ' -u admin -H "X-Kiqside-Client: api"' : '';
    el('command').textContent = "curl -fsS -X " + method + auth + " 'http://localhost:4000" + path + "'";
    el('copy').textContent = 'Copy command';
  }
  preview();
}
for (const [path, methods] of Object.entries(window.api.paths)) {
  for (const method of Object.keys(methods)) {
    endpoint.add(new Option(method.toUpperCase() + ' ' + path));
  }
}
endpoint.value = 'GET /stats';
endpoint.onchange = render;
render();
el('copy').onclick = async () => {
  try {
    await navigator.clipboard.writeText(el('command').textContent);
    el('copy').textContent = 'Copied';
  } catch {
    el('copy').textContent = 'Select and copy the command above';
  }
};

function compareRuns() {
  const read = {
    commands: row => row.redis_commands_per_job,
    throughput: row => row.jobs_per_second,
    wait: row => row.queue_latency_us['95'] / 1000,
    cpu: row => row.redis_cpu_percent
  }[el('metric').value];
  const max = Math.max(...window.benchmarks.map(read));
  const names = ['Original', 'Batched ACKs', 'Both · 1', 'Both · 2', 'Both · 3', 'Both · 4', 'Bulk · 1', 'Bulk · 2', 'Bulk · 3'];
  el('bars').replaceChildren(...window.benchmarks.map((row, index) => {
    const item = document.createElement('li');
    const link = document.createElement('a');
    link.href = 'https://github.com/alekpopovic/kiqside/commit/' + row.revision;
    link.textContent = names[index];
    const bar = document.createElement('i');
    bar.style.width = (100 * read(row) / max) + '%';
    item.append(link, bar, read(row).toLocaleString('en-US', {maximumFractionDigits:2}));
    return item;
  }));
}
el('metric').onchange = compareRuns;
compareRuns();

el('api-version').textContent = window.api.info.version;
function example() {
  const queue = el('worker-queue').value;
  const retries = el('attempts').value;
  el('example').textContent = `defmodule Example.Count do
  use Kiqside.Worker, queue: :${queue}, max_retries: ${retries}

  def perform([text]), do: {:ok, String.length(text)}
end

Example.Count.enqueue(["hello"])`;
  el('copy-worker').textContent = 'Copy example';
}
el('worker-queue').onchange = example;
el('attempts').onchange = example;
el('copy-worker').onclick = async () => {
  try {
    await navigator.clipboard.writeText(el('example').textContent);
    el('copy-worker').textContent = 'Copied';
  } catch {
    el('copy-worker').textContent = 'Select and copy the example above';
  }
};
example();
}
