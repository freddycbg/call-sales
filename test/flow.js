const {chromium}=require('playwright');(async()=>{
const b=await chromium.launch();const U='file://'+require('path').join(__dirname,'..','index.html');const errs=[];let bad=0;const ok=(n,c)=>{if(!c)bad++;console.log(c?'PASS':'FAIL',n)};
await Promise.all([741,1440,390].map(async w=>{const p=await b.newPage({viewport:{width:w,height:w==390?844:980}});p.on('pageerror',e=>errs.push(w+' '+e.message));p.on('console',m=>m.type()=='error'&&errs.push(w+' '+m.text()));
await p.goto(U);await p.waitForTimeout(700);if(w==741){console.log('font',await p.evaluate(()=>document.fonts.check('16px "Source Sans 3"')+' '+[...document.fonts].filter(f=>f.status=='loaded').length));console.log('missing icons',await p.evaluate(()=>[...document.querySelectorAll('use')].map(u=>u.getAttribute('href')).filter(h=>!document.querySelector(h))))}
await p.screenshot({path:`test/shots/home-${w}.png`,fullPage:true});
for(const r of ['dashboard','profile','replacements','resources','orders','leads','pipeline','conversations','calendar','tasks']){await p.goto(U+'#'+r);await p.waitForTimeout(150);await p.screenshot({path:`test/shots/${r}-${w}.png`,fullPage:true});
const o=await p.evaluate(()=>[document.documentElement.scrollWidth-innerWidth,[...document.querySelectorAll('use')].map(u=>u.getAttribute('href')).filter(h=>!document.querySelector(h))]);if(o[0]>0||o[1].length)console.log('ISSUE',r,w,JSON.stringify(o))}
await p.goto(U+'#dashboard');await p.click('.bar .menu .btn');ok('store menu 6 '+w,await p.locator('.bar .pop button:visible').count()==6);await p.screenshot({path:`test/shots/menu-${w}.png`});
await p.click('text=Aged Leads >> visible=true');await p.screenshot({path:`test/shots/s1-${w}.png`});ok('menu closed',await p.locator('.bar .pop:visible').count()==0);
ok('step2 locked',await p.locator('.in2 [data-step="2"]').isDisabled());
await p.click('[data-type="8"]');await p.click('.in2 [data-step="2"]');await p.screenshot({path:`test/shots/s2-${w}.png`});
await p.click('[data-age="0"]');await p.click('.in2 [data-step="3"]');await p.screenshot({path:`test/shots/s3-${w}.png`});
ok('total 824',(await p.locator('.in2 .pill.sl').first().innerText())=='824');
await p.fill('#q-AZ','24');ok('over stock blocked',await p.locator('[data-add=AZ]').isDisabled());
await p.fill('#q-AZ','23');await p.click('[data-add=AZ]');ok('AZ now 0',(await p.locator('.sr').nth(1).locator('.av2').innerText()).startsWith('0'));
await p.click('[data-a=only]');ok('AZ hidden',await p.locator('#q-AZ').count()==0);
await p.click('.dfoot [data-step="4"]');ok('24- blocked',await p.locator('[data-a=place]').isDisabled());
await p.click('.in2 [data-step="3"]');await p.fill('#q-CA','2');await p.click('[data-add=CA]');await p.screenshot({path:`test/shots/s3b-${w}.png`});await p.click('.dfoot [data-step="4"]');
ok('total $150',(await p.locator('[data-a=place]').innerText()).includes('$150.00'));await p.screenshot({path:`test/shots/cart-${w}.png`});
await p.click('[data-a=place]');await p.waitForTimeout(100);ok('order listed',(await p.locator('#rep tbody tr').first().innerText()).includes('$150.00'));
await p.goto(U+'#profile');ok('save disabled',await p.locator('.sv .r').first().isDisabled());await p.fill('#p-middle','Q');await p.locator('.sv .r').first().click();ok('saved',await p.inputValue('#p-middle')=='Q');
for(const [r,s] of [['dashboard','[data-a=bell]'],['profile','[data-a=nipr]']])if(w>560||r=='profile'){await p.goto(U+'#'+r);await p.click(s);ok('info opens: '+r,await p.locator('#info').isVisible());await p.click('[data-a=infox]')}
await p.goto(U+'#resources');const L=p.locator('.docs [data-doc-dl]');ok('26 documents',await L.count()==26);
for(const i of [0,25]){const [dw]=await Promise.all([p.waitForEvent('download'),L.nth(i).click()]);ok('download '+dw.suggestedFilename(),require('fs').readFileSync(await dw.path()).subarray(0,4).toString()=='%PDF')}
ok('every file exists',(await L.evaluateAll(a=>a.map(x=>x.getAttribute('href')))).every(h=>require('fs').existsSync(require('path').join(__dirname,'..',h))));
await p.fill('#docQ','terminology');ok('document search',await p.locator('[data-doc]:visible').count()==2);
await p.click('.bar .menu .btn');await p.click('.bar .pop button:has-text("Policy")');ok('policy',(await p.locator('#info').innerText()).includes('72 hours'));await p.screenshot({path:`test/shots/pol-${w}.png`});await p.click('[data-a=infox]');
ok('ids unique',await p.evaluate(()=>{const a=[...document.querySelectorAll('[id]')].map(e=>e.id);return a.length==new Set(a).size}));
const go=async n=>{await p.click('.bar .menu .btn');await p.click(`.bar .pop button:has-text("${n}")`)};
await p.goto(U+'#leads');for(const n of ['Nora Bell','<b>Leo</b>']){await p.click('[data-a=addlead]');await p.fill('#nl-n',n);await p.fill('#nl-p','5550100');await p.click('#info .btn.r')}
ok('leads added, text escaped',await p.locator('#rep tbody tr').count()==2&&await p.locator('#rep td b').count()==0);await p.fill('#lq','nora');ok('lead search',await p.locator('#rep tbody tr:visible').count()==1);await p.click('[data-a=board1]');ok('board',await p.locator('.kan article').count()==2);await p.click('[data-a=board0]');
await p.goto(U+'#tasks');await p.click('[data-a=addtask]');await p.fill('#nt-n','Call Nora');await p.click('#info .btn.r');ok('task open',await p.locator('#rep tbody tr').count()==1);await p.click('[data-done]');ok('done task leaves Open',await p.locator('#rep tbody tr').count()==0);
await p.goto(U+'#calendar');await p.click('[data-a=addappt]');await p.fill('#na-n','Review');await p.click('#info .btn.r');ok('appointment on calendar',await p.locator('.cg em').count()==1&&await p.locator('.cal .ny:has-text("Review")').count()==1);await p.screenshot({path:`test/shots/cal2-${w}.png`});await p.click('[data-cm="1"]');ok('next month',await p.locator('.cg .td').count()<=1&&!(await p.locator('.cal h2').first().innerText()).includes(new Date().toLocaleString('en-US',{month:'long'})));await p.click('[data-cv=Week]');ok('week view',await p.locator('.cg>div').count()==7);
await go('Real-Time');await p.screenshot({path:`test/shots/rt-${w}.png`});ok('rt locked',await p.locator('#rgo').isDisabled());await p.click('[data-rt="8"]');await p.fill('#rq','19');ok('rt min 20',await p.locator('#rgo').isDisabled());await p.fill('#rq','20');await p.click('#rgo');ok('rt total 240',(await p.locator('#st').innerText()).includes('$240.00'));await p.click('[data-a=rplace]');ok('rt order listed',(await p.locator('#rep tbody tr').first().innerText()).includes('$240.00'));
await go('CRM');await p.screenshot({path:`test/shots/crm-${w}.png`});await p.click('[data-stab=Features]');await p.click('#st [data-a=stx] >> nth=0');
await go('Blue');await p.screenshot({path:`test/shots/sms-${w}.png`});ok('sms not sold',await p.locator('#st .dfoot .btn').last().isDisabled());await p.click('#st [data-a=stx] >> nth=0');
await go('Voucher');await p.screenshot({path:`test/shots/vou-${w}.png`});await p.fill('#vn','Sam');await p.fill('#ve','sam@example.com');await p.fill('#vamt','19');ok('voucher min',await p.locator('#vgo').isDisabled());await p.click('[data-va="250"]');ok('voucher ready',await p.locator('#vgo').isEnabled());await p.click('#st .lk >> nth=1');ok('voucher links to aged',await p.locator('#dlg').isVisible()&&!await p.locator('#st').isVisible());
if(w==1440){await p.goto(U+'#dashboard');await p.click('text=Widgets');await p.uncheck('[data-wid=ratios]');ok('widget hidden',await p.locator('#main .rt').count()==0)}await p.close()}))
console.log('errors',errs);await b.close();if(bad||errs.length)process.exit(1)})()
