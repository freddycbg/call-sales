/* ---- language ----
   Screens are written once. Text nodes and labels are matched against words.txt ("English = Español") and shown in the chosen language.
   Everything inside <x-d> or translate="no" is data and stays as it is. Stored values never change. */
let lang='es';
/* es-PR writes month first, like the rest of the United States, so a date reads the same in both languages. */
const LC=()=>lang=='es'?'es-PR':'en-US',dx=v=>`<x-d>${esc(v)}</x-d>`;
const NUM=/\$?\d+(?:[.,:/]\d+)*%?/g,HOLE='\u0001',norm=s=>s.replace(NUM,HOLE);
const WORDS=new Map,PAT=[];
{const L=`/*WORDS*/`.split('\n').filter(x=>x.includes(' = ')).map(x=>x.split(' = ').map(y=>norm(y.trim())));
for(const i of[0,1])for(const w of L)if(w[i].includes('{}')){const e=w[i].split('{}').map(x=>x.replace(/[.*+?^${}()|[\]\\]/g,'\\$&')).join('(.+?)');PAT.push([new RegExp('^'+e+'$'),w])}else if(!WORDS.has(w[i]))WORDS.set(w[i],w)}
function one(c,to){const nums=[],k=c.replace(NUM,m=>(nums.push(m),HOLE)),n=to=='es'?1:0;let o=WORDS.get(k)?.[n];if(o===undefined)for(const[re,w]of PAT){const m=re.exec(k);if(m){let i=1;o=w[n].replace(/\{\}/g,()=>m[i++]);break}}
return o===undefined?o:o.replace(new RegExp(HOLE,'g'),()=>nums.shift()??'')}
/* A whole phrase first; if it is not in the list, its parts between separators. Tests set window.noWords to collect what is not in the list. */
function tr(s,to=lang){if(!/[A-Za-zÀ-ÿ]/.test(s))return s;const[,a,c0,z]=/^([\s·→]*)([\s\S]*?)([\s·→]*)$/.exec(s),c=c0.replace(/\s+/g,' '),o=one(c,to);if(o!==undefined)return a+o+z;
const p=c.split(/( · | → | – | ÷ |: |, )/);return a+p.map((x,i)=>{if(i%2)return x;const y=one(x,to);if(y===undefined&&window.noWords&&/[A-Za-zÀ-ÿ]{2}/.test(x))noWords.add(x==c?x:x+'  «'+c+'»');return y??x}).join('')+z}
const seen=new WeakMap,ATTR=['aria-label','placeholder','title','alt'],SKIP='x-d,[translate=no],script,style,textarea,svg';
function node(n){const p=n.parentElement;if(!p||p.closest(SKIP))return;let e=seen.get(n);if(!e||e.out!==n.data)seen.set(n,e={src:n.data});
if(p.tagName=='OPTION'&&!p.hasAttribute('value'))p.setAttribute('value',p.value);e.out=tr(e.src);if(n.data!==e.out)n.data=e.out}
function attrs(el){if(el.closest('[translate=no]'))return;let m=seen.get(el);if(!m)seen.set(el,m={});for(const a of ATTR){const v=el.getAttribute(a);if(v===null)continue;if(!m[a]||m[a].out!==v)m[a]={src:v};const o=m[a].out=tr(m[a].src);if(o!==v)el.setAttribute(a,o)}}
function walk(r){if(r.nodeType==3)return node(r);if(r.nodeType!=1&&r.nodeType!=9)return;if(r.nodeType==1)attrs(r);const w=document.createTreeWalker(r,5);for(let n;n=w.nextNode();)n.nodeType==3?node(n):attrs(n)}
const langs=()=>`<span class="seg lng" role="group" aria-label="Language" translate="no">${[['es','ES','Español'],['en','EN','English']].map(x=>`<button type="button" data-lang="${x[0]}" aria-pressed="${lang==x[0]}" aria-label="${x[2]}" title="${x[2]}">${x[1]}</button>`).join('')}</span>`;
const keepLang=l=>{try{sessionStorage.setItem('lang',l)}catch{}};
function setLang(l){if(l!='en')l='es';keepLang(l);if(l==lang)return false;lang=l;document.documentElement.lang=l;walk(document);$$('[data-lang]').forEach(b=>b.setAttribute('aria-pressed',b.dataset.lang==l));return true}
/* A signed-in person's choice is kept in their profile; a visitor's lasts for the visit. */
async function pickLang(l){if(!setLang(l))return;redraw();if(D.me){D.me.lang=l;if(sb){const{error}=await sb.rpc('set_lang',{p_lang:l});if(error)toast('No se pudo guardar el idioma')}}}
/* Dates are written by the browser, so the screen is drawn again, unless something is being typed. */
function redraw(){if(calm()){render();if(cur&&$('#st').open&&!$('#lNote')?.value)drawL()}else topbar()}
function i18n(){try{if(sessionStorage.getItem('lang')=='en'){lang='en';document.documentElement.lang='en'}}catch{}$$('.lang0').forEach(e=>e.innerHTML=langs());walk(document.body);
new MutationObserver(l=>{for(const m of l)if(m.type=='characterData')node(m.target);else if(m.type=='attributes')attrs(m.target);else m.addedNodes.forEach(walk)}).observe(document.body,{childList:true,subtree:true,characterData:true,attributes:true,attributeFilter:ATTR})}
