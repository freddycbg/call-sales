// Turns docs-src/*.txt into the PDFs in docs/ and writes docs/index.json (title, file, size in KB).
const fs=require('fs'),{chromium}=require('playwright');
const parse=f=>fs.readFileSync(__dirname+'/docs-src/'+f,'utf8').split(/^=== /m).slice(1).map(b=>{const i=b.indexOf('\n');return [b.slice(0,i).trim(),b.slice(i+1).trimEnd().split('\n')]});
const B=Object.fromEntries(parse('blocks.txt')),D=parse('scripts.txt');
const e=s=>s.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/\[([^\]]+)\]/g,'<mark>[$1]</mark>');
const cells=s=>s.slice(1).split('|').map(x=>x.trim());
function body(L){let h='',ul=0,cols=0;for(const l of L.flatMap(l=>l[0]=='@'?B[l.slice(2)]:[l])){
if(l[0]!='-'&&ul){h+='</ul>';ul=0}if(l[0]!='%'&&cols){h+='</table>';cols=0}
if(l.startsWith('## '))h+=`<h2>${e(l.slice(3))}</h2>`;
else if(l[0]=='>')h+=`<p class="say">${e(l.slice(2))}</p>`;
else if(l[0]=='-'){if(!ul){h+='<ul>';ul=1}h+=`<li>${e(l.slice(2))}</li>`}
else if(l[0]=='?'){const c=cells(l);h+=`<p class="qa"><b>${e(c[0])}</b><br>${e(c[1])}</p>`}
else if(l[0]=='*'){const c=cells(l);h+=`<p class="qa"><b>${e(c[0])}</b><br>${e(c[1])}</p>`}
else if(l[0]=='_')h+=`<div class="ln">${cells(l).map(c=>`<span>${e(c)}</span>`).join('')}</div>`;
else if(l[0]=='%'){const c=cells(l);if(!cols){cols=c.length;h+=`<table><tr>${c.map(x=>`<th>${e(x)}</th>`).join('')}</tr>`}else h+=`<tr>${[...Array(cols)].map((_,i)=>`<td>${e(c[i]||'')}</td>`).join('')}</tr>`}
else h+=`<p class="in">${e(l)}</p>`}
return h+(ul?'</ul>':'')+(cols?'</table>':'')}
const logo=fs.readFileSync(__dirname+'/src/logo.png').toString('base64');
const css='body{font:11.5pt/1.5 "Source Sans 3",sans-serif;color:#0f172a;margin:0}header{display:flex;align-items:center;gap:18px;border-bottom:3px solid #cd0200;padding-bottom:12px}header img{height:46px}h1{font-size:21pt;line-height:1.1;margin:0}h2{font-size:13pt;margin:17px 0 5px;color:#cd0200;break-after:avoid}p{margin:5px 0;break-inside:avoid}.in{color:#475569}.say{background:#f0f4f9;border-radius:7px;padding:8px 12px}ul{margin:4px 0;padding-left:20px}mark{background:#fef3c7;color:inherit}table{width:100%;border-collapse:collapse;margin:6px 0}th{background:#0f172a;color:#fff;text-align:left}th,td{border:1px solid #cbd5e1;padding:4px 8px;height:22px}td:first-child{width:28%}.ln{display:flex;gap:16px}.ln span{flex:1;border-bottom:1px solid #64748b;padding-top:20px;color:#475569;font-size:10pt}';
(async()=>{fs.mkdirSync(__dirname+'/docs',{recursive:true});const b=await chromium.launch(),ix=[];
await Promise.all([0,1,2,3].map(async w=>{const p=await b.newPage();for(let i=w;i<D.length;i+=4){const [t,L]=D[i],es=/Spanish/.test(t),f=t.toLowerCase().replace(/[^a-z0-9]+/g,'-').replace(/-$/,'')+'.pdf';
await p.setContent(`<html lang="${es?'es':'en'}"><title>${t}</title><link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Source+Sans+3:wght@400;700;800&display=swap"><style>${css}</style><header><img src="data:image/png;base64,${logo}"><h1>${e(t)}</h1></header>${body(L)}`,{waitUntil:'load'});await p.evaluate(()=>document.fonts.ready);
const foot=es?'Material de práctica. Revíselo con su agencia antes de usarlo.':'Training material. Review it with your agency before you use it.';
const x=await p.pdf({path:__dirname+'/docs/'+f,format:'Letter',printBackground:true,displayHeaderFooter:true,headerTemplate:'<i></i>',footerTemplate:`<div style="font:8pt sans-serif;color:#64748b;width:100%;padding:0 .7in;display:flex;justify-content:space-between"><span>${foot}</span><span><span class="pageNumber"></span>/<span class="totalPages"></span></span></div>`,margin:{top:'.6in',bottom:'.8in',left:'.7in',right:'.7in'}});
ix[i]=[t,f,Math.ceil(x.length/1024)]}}));
fs.writeFileSync(__dirname+'/docs/index.json',JSON.stringify(ix,null,0).replace(/\],/g,'],\n')+'\n');await b.close();console.log(ix.length,'docs')})();
