// Local arrangement only. The server owns step order and validates every link.
const Designer = {
  mounted() {
    this.points = new Map();
    this.source = null;
    const root = this.el;
    const board = root.querySelector('.board');
    const mini = root.querySelector('.mini');
    const viewport = board.parentNode;
    const svg = (tag, attrs) => {
      const el = document.createElementNS('http://www.w3.org/2000/svg',tag);
      for (const [name,value] of Object.entries(attrs)) el.setAttribute(name,value);
      return el;
    };
    let scale = 1;
    const draw = () => {
      const points = [...this.points.values()];
      const w = Math.max(900,...points.map(p=>p.x+210));
      const h = Math.max(430,...points.map(p=>p.y+104));
      board.style.width = w+'px';
      board.style.height = h+'px';
      const edges = svg('svg',{width:w,height:h,'aria-hidden':true});
      mini.setAttribute('viewBox','0 0 '+w+' '+h);
      mini.replaceChildren();
      for (const [id,p] of this.points) {
        p.button.style.transform='translate('+p.x+'px,'+p.y+'px)';
        p.button.setAttribute('aria-pressed', String(this.source===id));
        mini.append(svg('rect',{x:p.x,y:p.y,width:164,height:56,rx:8,fill:'currentColor'}));
        for (const parent of p.parents) {
          const a=this.points.get(parent);
          if (!a) continue;
          const x=a.x+164,y=a.y+28,end=p.y+28;
          edges.append(svg('path',{d:'M'+x+' '+y+' C'+(x+72)+' '+y+' '+(p.x-72)+' '+end+' '+p.x+' '+end,
            stroke:'currentColor','stroke-width':2,fill:'none'}));
          edges.append(svg('path',{d:'M'+p.x+' '+end+' l-10 -6 v12 z',fill:'currentColor'}));
        }
      }
      board.querySelector('svg')?.remove();
      board.prepend(edges);
      mini.append(svg('rect',{x:viewport.scrollLeft/scale,y:viewport.scrollTop/scale,
        width:viewport.clientWidth/scale,height:viewport.clientHeight/scale,fill:'none',stroke:'currentColor','stroke-width':6}));
    };
    this.refresh = () => {
      const nodes=JSON.parse(root.dataset.nodes);
      const ids=new Set(nodes.map(n=>n[0]));
      for (const [id,p] of this.points) if(!ids.has(id)){p.button.remove();this.points.delete(id);}
      if(!ids.has(this.source)) this.source=null;
      const rows=new Map();
      for(const [id,parents,column] of nodes){
        const row=rows.get(column)||0;
        rows.set(column,row+1);
        if(this.points.has(id)){this.points.get(id).parents=parents;continue;}
        const button=document.createElement('button');
        button.type='button';
        button.textContent=id;
        button.title=id;
        const p={button,parents,x:24+230*column,y:24+94*row};
        this.points.set(id,p);
        board.append(button);
        let start,drag;
        button.onpointerdown=e=>{
          if(e.button!==0)return;
          button.setPointerCapture(e.pointerId);
          start=[e.clientX,e.clientY,p.x,p.y];drag=false;
        };
        button.onpointermove=e=>{
          if(!start)return;
          const dx=(e.clientX-start[0])/scale,dy=(e.clientY-start[1])/scale;
          if(Math.abs(dx)+Math.abs(dy)<4)return;
          drag=true;p.x=Math.max(0,start[2]+dx);p.y=Math.max(0,start[3]+dy);draw();
        };
        button.onpointercancel=button.onpointerup=()=>{start=null;};
        button.onclick=e=>{
          if(drag && e.detail){drag=false;return;}
          const form=document.getElementById('link-step');
          if(this.source && this.source!==id && form){
            form.elements.parent.value=this.source;
            form.elements.child.value=id;
            form.requestSubmit();
            this.source=null;
          }else this.source=this.source===id?null:id;
          draw();
        };
      }
      draw();
    };
    mini.onclick=e=>{
      const point=new DOMPoint(e.clientX,e.clientY).matrixTransform(mini.getScreenCTM().inverse());
      viewport.scrollTo(point.x*scale-viewport.clientWidth/2,point.y*scale-viewport.clientHeight/2);
    };
    viewport.onscroll=draw;
    root.querySelector('input').oninput=e=>{scale=Number(e.target.value)/100;board.style.zoom=scale;draw();};
    root.querySelector('[data-reset]').onclick=()=>{
      board.replaceChildren();this.points.clear();this.source=null;this.refresh();
    };
    this.refresh();
  },
  updated(){this.refresh();}
};
