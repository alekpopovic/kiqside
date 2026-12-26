const select=document.querySelector('#measure');
function bars(target,rows){
  const max=Math.max(...rows.map(([,n])=>n),1);
  document.querySelector(target).replaceChildren(...rows.map(([label,n])=>{
    const row=document.createElement('p');
    const bar=document.createElement('meter');
    bar.max=max;bar.value=n;bar.setAttribute('aria-label',label);
    bar.style.cssText='display:block;width:100%;height:24px';
    row.append(label+' · '+n.toLocaleString('en',{maximumFractionDigits:1}),bar);
    return row;
  }));
}
select.onchange=()=>bars('#samples',window.samples.concurrency.map(row=>[row.workers+' workers',
  select.value==='wait'?row.queue_latency_us['95']/1000:select.value==='beam_bytes'?row.beam_bytes/1048576:row[select.value]]));
select.onchange();
bars('#storage',window.samples.stores.map(row=>[row.backend+' jobs/s',row.jobs_per_second]));
