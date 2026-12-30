const fs=require("fs"),vm=require("vm"),assert=require('assert');
const html=fs.readFileSync(require("path").join(__dirname,"..","Kiqside-Board.html"),"utf8");
const code=html.split('<script>')[1].split('</script>')[0];
const ids={};
class Element{
 constructor(tag){this.tag=tag;this.children=[];this.dataset={};this.style={};this.value="";this.attrs={};this.textContent=""}
 add(x){this.append(x)}
 append(...x){this.children.push(...x)}
 replaceChildren(){this.children=[]}
 setAttribute(k,v){this.attrs[k]=v}
 scrollIntoView(){}
}
for(const m of html.matchAll(/id="(\w+)"/g)) ids[m[1]]=new Element(m[1]);
const document={getElementById:id=>ids[id],createElement:t=>new Element(t),querySelectorAll:q=>ids.list.children,querySelector:q=>q==='article'?ids.content:ids.list.children.find(x=>x.attrs['aria-current'])};
const capture=[];
vm.runInNewContext(code,{document,location:{hash:''},Option:Element,navigator:{clipboard:{writeText:async t=>capture.push(t)}}});
(async()=>{
 assert.equal(ids.list.children.length,76);
 ids.phases.children[2].onclick();assert.equal(ids.list.children.length,13);
 ids.q.value="K073";ids.q.oninput();assert.equal(ids.list.children.length,1);
 await ids.copy.onclick();assert(capture[0].includes('# K073'));assert(capture[0].includes('operating agreement'));
 ids.next.onclick();assert.equal(ids.list.children.length,76);assert.equal(ids.info.children[0].textContent,'K001');
 ids.mode.value='local';ids.mode.oninput();assert.equal(ids.list.children.length,61);
 ids.status.value='ready';ids.status.oninput();assert.equal(ids.list.children.length,1);
 ids.reset.onclick();for(const b of ids.list.children){b.onclick();await ids.copy.onclick();assert(capture.at(-1).includes('# '+b.dataset.id))}
 console.log("Board controller smoke OK: 76 prompts, filters, navigation and copy via simulated DOM");
})().catch(e=>{console.error(e);process.exitCode=1});
