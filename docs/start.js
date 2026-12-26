const steps = {
  demo:[
    ['Open the simulator','Experiment with a private queue in this browser.','','demo.html'],
    ['Add work','Increase the arrival rate and watch queue depth change.','','demo.html'],
    ['Drain the queue','Stop arrivals, resume processing and watch pending work return to zero.','','demo.html']
  ],
  compose:[
    ['Get the code','Use a development machine with Docker Compose.','git clone https://github.com/alekpopovic/kiqside.git\ncd kiqside','https://github.com/alekpopovic/kiqside'],
    ['Start the stack','Wait for the local services to report healthy. Keep development credentials local.','make dev\ndocker compose ps','https://github.com/alekpopovic/kiqside/blob/main/deploy/COMPOSE.md'],
    ['Verify a probe','Submit a test job and verify its result and monitoring targets.','bash scripts/compose-smoke.sh','http://localhost:4000/']
  ],
  library:[
    ['Add the dependency','Copy the matching dependency into mix.exs and install it.','mix deps.get','https://github.com/alekpopovic/kiqside#installation'],
    ['Generate a worker','Choose a queue and copy the generated module into lib/.','mix compile','guide.html#worker'],
    ['Run a job','Start the configured backend and use the enqueue example in IEx.','iex -S mix','https://github.com/alekpopovic/kiqside#example']
  ]
};
const byId = id => document.getElementById(id);
let index = 0;
function show(){
  const [action,hint,command,url] = steps[byId('path').value][index] ||
    ['First run complete','Explore the API or design your first workflow.','','guide.html'];
  byId('action').textContent = action;
  byId('hint').textContent = hint;
  byId('snippet').textContent = command;
  byId('snippet').hidden = !command;
  byId('resource').href = url;
  byId('resource').textContent = 'Open '+action.toLowerCase()+' resource ↗';
  byId('resource').target = '_blank';
  byId('resource').rel = 'noopener';
  byId('count').textContent = index+' of 3 completed';
  document.querySelector('progress').value = index;
  byId('back').disabled = index===0;
  byId('next').disabled = index===3;
}
byId('path').onchange=()=>{index=0;show();};
byId('next').onclick=()=>{index++;show();};
byId('back').onclick=()=>{index--;show();};
show();
