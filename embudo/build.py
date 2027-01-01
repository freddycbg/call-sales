# Builds the funnel page with its own key. The result goes outside the repo: FORM_KEY=... OUT=folder [VIDEO_CON=url VIDEO_SIN=url] python3 embudo/build.py
import base64,os
here=os.path.dirname(os.path.abspath(__file__));e=os.environ;h=open(here+'/index.html.tmpl').read()
for k,v in {'LOGO':base64.b64encode(open(here+'/../src/logo.png','rb').read()).decode(),'URL':e.get('FORM_URL','https://rczcxscvjujokoprcdna.supabase.co/functions/v1/lead-webhook'),'KEY':e['FORM_KEY'],'VIDEO_CON':e.get('VIDEO_CON',''),'VIDEO_SIN':e.get('VIDEO_SIN','')}.items():
    assert k=='LOGO' or not set(v)&set("'\\<"); h=h.replace(f'__{k}__',v)
open(os.path.join(e['OUT'],'index.html'),'w').write(h);print(len(h))
