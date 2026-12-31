const {chromium}=require('playwright');(async()=>{
const b=await chromium.launch();const U='file://'+require('path').join(__dirname,'..','index.html');const errs=[];let bad=0;const ok=(n,c)=>{if(!c)bad++;console.log(c?'PASS':'FAIL',n)};
for(const w of [741,1440,390]){const p=await b.newPage({viewport:{width:w,height:w==390?844:980}});p.on('pageerror',e=>errs.push(w+' '+e.message));p.on('console',m=>m.type()=='error'&&errs.push(w+' '+m.text()));
await p.goto(U);await p.waitForTimeout(700);if(w==741){console.log('font',await p.evaluate(()=>document.fonts.check('16px "Source Sans 3"')+' '+[...document.fonts].filter(f=>f.status=='loaded').length));console.log('missing icons',await p.evaluate(()=>[...document.querySelectorAll('use')].map(u=>u.getAttribute('href')).filter(h=>!document.querySelector(h))))}
await p.screenshot({path:`test/shots/home-${w}.png`,fullPage:true});
for(const r of ['dashboard','profile','replacements','resources','orders','leads']){await p.goto(U+'#'+r);await p.waitForTimeout(150);await p.screenshot({path:`test/shots/${r}-${w}.png`,fullPage:true});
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
await p.click('[data-a=place]');await p.waitForTimeout(100);ok('order listed',await p.locator('text=Demo order #1').count()==1);
await p.goto(U+'#profile');ok('save disabled',await p.locator('.sv .r').first().isDisabled());await p.fill('#p-middle','Q');await p.locator('.sv .r').first().click();ok('saved',await p.inputValue('#p-middle')=='Q');
if(w==1440){await p.fill('#findQ','nora');await p.press('#findQ','Enter');ok('search filters',await p.locator('#main tbody tr:visible').count()==1);await p.goto(U+'#dashboard');await p.click('text=Widgets');await p.uncheck('[data-wid=ratios]');ok('widget hidden',await p.locator('#main .rt').count()==0)}await p.close()}
console.log('errors',errs);await b.close();if(bad||errs.length)process.exit(1)})()
