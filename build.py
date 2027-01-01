import re,base64,os,json
P=os.environ.get('NODE_MODULES','node_modules')+'/@phosphor-icons/core/assets/'
css,js,b=[open('src/'+f).read() for f in('style.css','app.js','body.html')]
b=b.replace('{{links}}',''.join(f'<a href="#pricing">{n} Leads</a>' for n in 'Final Expense,Veteran,Widow,IUL,Mortgage Protection,Trucker,Health,General Life,Spanish,Aged'.split(',')))
use=lambda m:f'<svg class="i" aria-hidden="true"><use href="#i-{m[1]}"/></svg>'
js=js.replace('/*CRM*/',open('src/crm.js').read())
js=js.replace('/*I18N*/',open('src/i18n.js').read().replace('/*WORDS*/',open('src/words.txt').read().replace('\\','\\\\').replace('`','\\`').replace('${','\\${')))
js=js.replace('/*DOCS*/[]',open('docs/index.json').read().strip())
names=set(re.findall(r'\{\{([a-z-]+)\}\}',b));b=re.sub(r'\{\{([a-z-]+)\}\}',use,b)
avail={}
for w in('regular','fill','duotone'):
    for f in os.listdir(P+w): avail[f[:-4]]=P+w+'/'+f
names|={x for x in re.findall(r"'([a-z]+(?:-[a-z]+)*)'",js) if x in avail}|{x+'-duotone' for x in re.findall(r"\],?\['[^']+','[^']+','([a-z-]+)','#|\[\['Final Expense','[^']+','([a-z-]+)'",js) for x in x if x}
print(len(names),sorted(n for n in names if n not in avail))
sp=''
for n in sorted(names):
    s=open(avail[n]).read();sp+=f'<symbol id="i-{n}" viewBox="0 0 256 256">'+re.search(r'<svg[^>]*>(.*)</svg>',s,re.S)[1]+'</symbol>'
lib=''
if os.environ.get('SUPABASE_URL') and os.environ.get('SUPABASE_KEY'):
    if not os.environ['SUPABASE_KEY'].startswith('sb_publishable_') and '"role":"anon"' not in base64.urlsafe_b64decode(os.environ['SUPABASE_KEY'].split('.')[1]+'==').decode().replace(' ',''): raise SystemExit('SUPABASE_KEY must be the publishable key')
    js=js.replace('/*CFG*/null',json.dumps(dict(url=os.environ['SUPABASE_URL'],key=os.environ['SUPABASE_KEY'])))
    lib='<script>'+open(P.split('/@phosphor')[0]+'/@supabase/supabase-js/dist/umd/supabase.js').read().replace('</script','<\\/script')+'</script>'
logo=base64.b64encode(open('src/logo.png','rb').read()).decode()
h=f'''<!DOCTYPE html>
<html lang="es"><head><meta charset="utf-8"><meta name="robots" content="noindex"><meta name="viewport" content="width=device-width,initial-scale=1"><title>$10K Month</title>
<meta name="claude:search" content="Interactive demo of a lead store and agent dashboard for life insurance agents, branded $10K Month. Visitors browse a landing page with pricing, open a dashboard, and order aged leads in three steps with a cart. Also has profile, replacements and resources pages. Black, burgundy, red, gold and navy. Also called lead marketplace, insurance CRM mockup.">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Source+Sans+3:wght@400..900&display=swap">
<style>
:root{{--logo:url(data:image/png;base64,{logo})}}
{css}</style></head><body>
<svg width="0" height="0" style="position:absolute" aria-hidden="true">{sp}</svg>
{b}{lib}<script>
{js}</script></body></html>'''
open(os.path.join(os.environ.get('OUT','.'),'index.html'),'w').write(h);print(len(h))
