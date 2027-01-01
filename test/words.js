// Every visible text in the sources must be in src/words.txt. Needs acorn and acorn-walk. LIST=1 prints all texts instead.
const fs=require('fs'),path=require('path'),ac=require('acorn'),wk=require('acorn-walk');
const R=path.join(__dirname,'..'),rd=f=>fs.readFileSync(path.join(R,f),'utf8'),H='\u0002',W=/[A-Za-zÀ-ÿ]{2}/;
const out=new Set,add=s=>{s=s.replace(/&amp;/g,'&').replace(/\s+/g,' ').trim();if(W.test(s))out.add(s)};
const html=t=>{t=t.replace(/<svg[\s\S]*?<\/svg>/g,'').replace(/\{\{[a-z-]+\}\}/g,'');for(const m of t.matchAll(/(?:aria-label|placeholder|title)="([^"]*)"/g))add(m[1]);t.split(/<[^>]*>/).forEach(add)};
html(rd('src/body.html').replace('{{links}}',''));
const js=rd('src/app.js').replace('/*CRM*/',()=>rd('src/crm.js')).replace('/*DOCS*/[]',()=>rd('docs/index.json'));
wk.full(ac.parse(js,{ecmaVersion:2024}),n=>{if(n.type=='TemplateLiteral')html(n.quasis.map(q=>q.value.cooked).join(H));else if(n.type=='Literal'&&typeof n.value=='string'){if(/</.test(n.value))html(n.value);else if(/[ À-ÿ]|^[A-Z]/.test(n.value))add(n.value)}});
for(const f of fs.readdirSync(path.join(R,'supabase/migrations')))for(const m of rd('supabase/migrations/'+f).matchAll(/raise exception '([^']*)'/g))add(m[1]);
const all=[...out].sort(),show=s=>s.replaceAll(H,'§');
if(process.env.LIST){all.forEach(s=>console.log(show(s)));process.exit()}
const words=rd('src/words.txt').split('\n').filter(x=>x.includes(' = ')).map(x=>x.split(' = '));
const esc=s=>s.replace(/\\/g,'\\\\').replace(/`/g,'\\`').replace(/\$\{/g,'\\${');
const{one}=new Function('esc',rd('src/i18n.js').replace('/*WORDS*/',()=>esc(rd('src/words.txt'))).split('const seen')[0]+';return{one}')(x=>x);
const ok=s=>{s=s.trim().replace(/^[\s·→]+|[\s·→]+$/g,'');if(!W.test(s)||one(s,'es')!==undefined)return true;const p=s.split(/ · | → | – | ÷ |: |, /);return p.length>1&&p.every(ok)};
const fine=rd('test/words-skip.txt').split('\n').filter(Boolean).map(x=>RegExp('^(?:'+x+')$'));
// Pieces of longer phrases, code and sample names: the browser test checks the finished phrases.
const parts=new Set(rd('test/words-parts.txt').split('\n'));const miss=all.filter(s=>!parts.has(show(s))&&!ok(s)&&!ok(s.replaceAll(H,'7'))&&!ok(s.replaceAll(H,'Zq'))&&!(s.includes(H)&&s.split(H).every(ok))&&!fine.some(r=>r.test(show(s))));
const nums=s=>(s.match(/\$?\d+(?:[.,:/]\d+)*%?/g)||[]).join(),seen=new Map,bad=[];
for(const[e,s]of words){if(nums(e)!=nums(s))bad.push('numbers differ: '+e);if(e.split('{}').length!=s.split('{}').length)bad.push('holes differ: '+e);if(seen.has(e)&&seen.get(e)!=s)bad.push('two meanings: '+e);seen.set(e,s)}
miss.forEach(s=>console.log('FAIL not translated: '+show(s)));bad.forEach(s=>console.log('FAIL '+s));
if(!miss.length&&!bad.length)console.log(`PASS ${all.length} texts covered by ${words.length} entries`);process.exit(miss.length||bad.length?1:0);
