// The calling window on screen, at its exact edges, for the eight licensed states. Winter time.
(async()=>{const b=await require('playwright').chromium.launch();let bad=0;
await Promise.all([['12:59',0],['13:00',1],['01:59',1],['02:00',0]].map(async([t,ny])=>{ // UTC; in New York 7:59, 8:00, 20:59, 21:00
const p=await b.newPage();await p.clock.setFixedTime(new Date(`2027-01-15T${t}:00Z`));await p.goto('file://'+require('path').join(__dirname,'../index.html')+'#leads');
const Z={NJ:0,OH:0,VA:0,MI:0,TX:1,CO:2,UT:2,CA:3},ZIP={NJ:'07030',OH:'44101',VA:'23218',MI:'48201',TX:'77001',CO:'80201',UT:'84101',CA:'90001'};let i=0;
for(const s in Z){await p.click('[data-a=addlead]');await p.fill('#nl-n','L '+s);await p.fill('#nl-p','214555011'+i++);await p.selectOption('#nl-s',s);await p.fill('#nl-z',ZIP[s]);await p.click('#info .btn.r')}
for(const s in Z){const h=(+t.slice(0,2)+24-5-Z[s])%24,want=h>=8&&h<21,x=await p.locator(`#rep tr:has-text("L ${s}") [data-tz]`).innerText(),two=(s=='TX'||s=='MI')&&!x.includes('M');const out=x.includes('Fuera');
// Without the database, Texas and Michigan keep both possible zones, so they may only be stricter.
const good=(s=='TX'||s=='MI')?(want||out):out!=want;if(!good)bad++;console.log(good?'PASS':'FAIL',t,s,x.replace(/\s+/g,' '))}}));
await b.close();process.exit(bad?1:0)})();
