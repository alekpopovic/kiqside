const byId = id => document.getElementById(id);
let pending, done, paused, samples;
function render(){
  samples.push(pending);
  samples = samples.slice(-24);
  const peak = Math.max(48,...samples);
  byId('bars').replaceChildren(...samples.map(count => {
    const bar = document.createElement('i');
    bar.title = count + ' pending';
    bar.style.height = Math.max(2,count * 100 / peak) + '%';
    return bar;
  }));
  byId('stats').textContent = pending + ' pending · ' + done + ' completed · ' + (paused?'Paused':'Ready');
  byId('toggle').textContent = paused?'Resume':'Pause';
}
function reset(){ pending=36; done=0; paused=false; samples=[]; byId('workers').value='4'; render(); }
byId('reset').onclick=reset;
byId('step').onclick=()=>{
  const n = paused ? 0 : Math.min(pending,Number(byId('workers').value));
  done+=n; pending-=n; render();
};
byId('toggle').onclick=()=>{ paused=!paused; render(); };
byId('add').onclick=()=>{ pending+=24; render(); };
reset();
function search(){
  const words=byId('query').value.trim().toLowerCase().split(/\s+/);
  const links=window.guides.filter(g=>words.every(w=>g.text.toLowerCase().includes(w))).slice(0,10).map(g=>{
    const a=document.createElement('a');
    a.href='https://github.com/alekpopovic/kiqside/blob/main/'+g.file+'#'+g.anchor;
    a.textContent=g.title+' · '+g.file;
    return a;
  });
  byId('results').replaceChildren(...(links.length?links:['No matching guides']));
}
byId('query').oninput=search;
search();
