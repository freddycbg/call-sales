\set ON_ERROR_STOP 1
\set A '00000000-0000-0000-0000-00000000000a'
\set B '00000000-0000-0000-0000-00000000000b'
\set C '00000000-0000-0000-0000-00000000000c'
\set X '00000000-0000-0000-0000-00000000000d'
create schema t; create function t.ok(t text, b boolean) returns void language plpgsql as $$ begin if b is not true then raise exception 'FAIL %', t; end if; raise notice 'PASS %', t; end $$;
create function t.fails(t text, q text, m text) returns void language plpgsql as $$ begin execute q; raise exception 'NOFAIL'; exception when others then if sqlerrm ilike '%'||m||'%' then raise notice 'PASS %', t; else raise exception 'FAIL %: %', t, sqlerrm; end if; end $$;
grant usage on schema t to public;
select allow_account('Admin@example.com','Admin','admin'), allow_account('uno@example.com','Uno'), allow_account('dos@example.com','Dos'), allow_account('off@example.com','Apagado'), allow_account('tarde@example.com','Tarde');
insert into auth.users (id,email) values (:'A','admin@example.com'),(:'B','uno@example.com'),(:'C','dos@example.com'),(:'X','off@example.com');
update private.allowed_accounts set at = now() - interval '2 hours' where email = 'tarde@example.com';
update profiles set active = false where id = :'X';
select t.ok('allowed accounts get their role', (select string_agg(role,',' order by email)='admin,agent,agent,agent' from profiles));
select t.fails('sign-up closed','insert into auth.users (id,email) values (gen_random_uuid(),''intruso@example.com'')','Registro cerrado');
select t.fails('expired permission','insert into auth.users (id,email) values (gen_random_uuid(),''tarde@example.com'')','Registro cerrado');
select vault.create_secret('clave-de-prueba','lead_webhook');
select t.ok('secret check', check_secret('lead_webhook','clave-de-prueba') and not check_secret('lead_webhook','otra') and not check_secret('otro','clave-de-prueba') and not check_secret('lead_webhook',null));
set role service_role;
select t.ok('webhook new', ingest_lead('{"name":"Ana Prueba","phone":"(305) 555-0101","state":"Florida","zip":"33101","lang":"es","legal_status":"sí","source":"Meta Vida","test":"true"}')->>'result'='new');
select t.ok('webhook duplicate', ingest_lead('{"phone":"+1 305 555 0101"}')->>'result'='duplicate');
select t.ok('webhook bad phone', ingest_lead('{"phone":"123"}')->>'result'='invalid');
reset role;
select t.ok('fields saved', (select state='FL' and legal_status and tzs='{America/New_York}' and status='nuevo' and lane=1 from leads));
select t.ok('duplicate leaves note', (select count(*)=1 from notes));
set role anon;
select t.fails('anon cannot read','select * from leads','permission denied');
select t.fails('anon cannot ingest','select ingest_lead(''{}'')','permission denied');
select t.fails('anon cannot read the mail key','select mail_setup()','permission denied');
select t.fails('anon cannot allow accounts','select allow_account(''a@b.c'',''x'',''admin'')','permission denied');
select t.fails('anon cannot test secrets','select check_secret(''lead_webhook'',''x'')','permission denied');
reset role; set role authenticated;
select set_config('request.uid', :'X', false);
select t.ok('inactive user sees nothing', (select count(*)=0 from leads));
select t.fails('inactive cannot add','select add_lead(''{"phone":"3055550199"}'')','No autorizado');
select set_config('request.uid', :'B', false);
select t.ok('agent does not see unassigned', (select count(*)=0 from leads));
select t.fails('agent cannot write table','update leads set assigned_to=auth.uid()','permission denied');
select t.fails('agent cannot promote self','update profiles set role=''admin''','permission denied');
select t.fails('agent cannot assign','select assign_leads(array[1],array[auth.uid()])','No autorizado');
select t.fails('agent cannot import','select import_leads(''[{}]'',''x'',''y'')','No autorizado');
select t.fails('agent cannot call private writer','select private.put_lead(''{}'',''x'',null,null,null,null,false)','permission denied');
select set_config('request.uid', :'A', false);
select import_leads('[{"name":"a","phone":"2125550001","state":"NY"},{"name":"b","phone":"3125550002","state":"IL"},{"name":"c","phone":"212-555-0001"},{"name":"d","phone":"55"},{"name":"e","phone":"9155550003","state":"TX","zip":"79901"},{"name":"f","phone":"6155550004","state":"TN"}]','Lote 1','GOAT',true) r \gset
select t.ok('import without dates: one batch with its own name', :'r'::jsonb->'batches'->0->>'name'='Lote 1' and jsonb_array_length(:'r'::jsonb->'batches')=1);
select t.ok('report: 4 new, 1 duplicate with its phone, 1 invalid', (:'r'::jsonb) - 'batches' = '{"new":4,"duplicate":1,"invalid":1,"phones":["+12125550001"]}');
select t.ok('import leaves everything unassigned', (select count(*)=5 from leads where assigned_to is null));
select import_leads((select jsonb_agg(jsonb_build_object('phone',(7135550100+g)::text,'received_at',case when g<9 then to_char((now() at time zone 'UTC')::date-(array[44,45,90,91,120,121,180,181])[g],'YYYY-MM-DD')||'T12:00:00Z' end)) from generate_series(1,9) g),'x','GOAT',true,null,100) r \gset
select t.ok('ages at every edge', (select string_agg(b.name||'='||(select count(*) from leads where batch_id=b.id),', ' order by b.id)='GOAT · 0–44 días=1, GOAT · 45–90 días=2, GOAT · 91–120 días=2, GOAT · 121–180 días=2, GOAT · 181+ días=1, GOAT · sin fecha=1' from batches b where b.name<>'Lote 1'));
select t.ok('cost shared adds up', (select sum(cost)=100 from batches));
select import_leads('[{"phone":"7135550101"}]','solo repetidos','GOAT',true,null,50) r \gset
select t.ok('only duplicates leaves no empty batch', :'r'::jsonb->'batches'='[]' and not exists (select 1 from batches where name='solo repetidos'));
select t.ok('notices: 1 fresh, 3 duplicate', (select count(*) filter (where kind='fresh')=1 and count(*) filter (where kind='duplicate')=3 from notices));
select read_notices((select max(id) from notices)); select t.ok('notices read', (select count(*)=0 from notices where read_at is null));
select assign_leads(array_agg(id),array[:'B']::uuid[]) from leads where phone in ('+12125550001','+19155550003');
select t.ok('El Paso is mountain, TN without ZIP keeps both', (select bool_and(case state when 'TX' then tzs='{America/Denver}' when 'TN' then cardinality(tzs)=2 else true end) from leads));
select t.ok('assign webhook lead', assign_leads(array[1],array[:'B']::uuid[])=1);
select set_config('request.uid', :'C', false);
select t.fails('other agent cannot touch it','select add_note(1,''x'')','no disponible');
select t.ok('agents never see notices', (select count(*)=0 from notices));
select t.fails('agent cannot clear notices','select read_notices(99)','No autorizado');
select t.ok('other agent cannot read its notes', (select count(*)=0 from notes where lead_id=1));
select set_config('request.uid', :'B', false);
select t.ok('agent sees own 3', (select count(*)=3 from leads));
select t.ok('first call asks for message', (log_attempt(1,'call','No contestó')->>'send_message')::boolean);
select t.ok('NUEVO becomes LLAMADO', (select status='llamado' from leads where id=1));
select t.fails('a call needs a result','select log_attempt(1,''call'')','resultado');
select log_attempt(1,'call','Buzón'), log_attempt(1,'call','No contestó'), log_attempt(1,'sms');
select t.fails('4th call same day blocked','select log_attempt(1,''call'',''Buzón'')','3 intentos hoy');
reset role; update attempts set at = at - interval '3 days' where kind='call';
insert into attempts(lead_id,kind,n,by_user,at) select 1,'call',3+g,:'B',now()-interval '2 days' from generate_series(1,5) g; set role authenticated;
select t.fails('9th call blocked','select log_attempt(1,''call'',''Buzón'')','8 intentos');
select set_next_call(1, now()+interval '1 day');
select t.fails('sold needs a sale','select set_status(1,''vendido'')','Registra la venta');
select t.fails('appointment needs a date','select set_status(1,''cita'')','fecha');
select set_status(1,'cita',now()+interval '2 days');
select set_appt_result(1,'no_show'); select t.ok('no-show returns to follow-up', (select status='seguimiento' and appt_result='no_show' and appt_at is null from leads where id=1)); select set_status(1,'cita',now()+interval '2 days');
select t.ok('AP is monthly x 12', register_sale(1,'Whole Life',85.50,current_date)=1026);
select t.ok('sold clears next call, history has author', (select status='vendido' and next_call_at is null from leads where id=1) and (select count(*)=5 from status_history where lead_id=1 and by_user=:'B'));
select set_status(1,'no_vendido');
select t.ok('leaving VENDIDO voids sale', (select voided_at is not null from sales));
select id a from leads where phone='+12125550001' \gset
select id e from leads where phone='+19155550003' \gset
select t.fails('callback needs a future date','select log_attempt('||:a||',''call'',''Callback'',null,now()-interval ''1 hour'')','futura');
select t.ok('nothing saved by a refused result', (select count(*)=0 from attempts where lead_id=:a));
select log_attempt(:a,'call','Callback',60,now()+interval '1 day'); select t.ok('callback books the call', (select status='llamado' and next_call_at>now()+interval '23 hours' from leads where id=:a));
select log_attempt(:a,'call','No interesado'); select t.ok('not interested closes with its reason', (select status='no_vendido' and close_reason='No interesado' and next_call_at is null from leads where id=:a));
select log_attempt(:a,'inbound','Callback',null,now()+interval '1 day'); select t.ok('callback reopens a closed lead', (select status='seguimiento' and close_reason is null from leads where id=:a));
select log_attempt(:e,'call','Número malo'); select t.ok('bad number closes with its reason', (select status='no_vendido' and close_reason='Número malo' from leads where id=:e));
select log_attempt(:e,'call','Cita',null,now()+interval '2 days'); select t.ok('appointment result books it', (select status='cita' and appt_at>now() from leads where id=:e));
select t.fails('sold without a sale is refused','select log_attempt('||:e||',''call'',''Vendido'')','Fecha de venta');
select log_attempt(:e,'call','Vendido',null,null,'Whole Life',100,current_date); select t.ok('sold result records the sale', (select status='vendido' from leads where id=:e) and (select ap=1200 from sales where lead_id=:e and voided_at is null));
select t.fails('a later result cannot void the sale','select log_attempt('||:e||',''inbound'',''No interesado'')','VENDIDO');
select set_config('request.uid', :'A', false); select id p from leads where phone='+13125550002' \gset
select log_attempt(:p,'call','Vendido',null,null,'Term',50,current_date); select t.ok('a pool lead sold by the admin leaves the pool', (select assigned_to=:'A' from leads where id=:p));
reset role; set role service_role; select ingest_lead('{"name":"Emb","phone":"3055550188","legal_status":"no","best_time":"Tarde","video":"sin_estatus","consent":"si","test":"si"}');
select t.ok('20 an hour per connection', (select bool_and(form_allowed('1.1.1.1')) from generate_series(1,20)) and not form_allowed('1.1.1.1') and form_allowed('2.2.2.2'));
reset role; select t.ok('funnel fields saved, unassigned', (select assigned_to is null and not legal_status and best_time='Tarde' and video_seen='sin_estatus' and consent_at is not null from leads where phone='+13055550188'));
select t.ok('hours', private.in_hours('{America/New_York}','2026-07-01 12:00Z') and not private.in_hours('{America/New_York}','2026-07-01 11:59Z') and not private.in_hours('{America/New_York}','2026-07-02 01:00Z') and private.in_hours('{}',now()) is null and not private.in_hours('{America/New_York,America/Chicago}','2026-07-01 12:30Z'));
set role authenticated; select set_config('request.uid', :'A', false);
select t.ok('everyone starts in Spanish', (select bool_and(lang='es') from profiles));
select set_config('request.uid', :'B', false); select set_lang('en'); select t.fails('unknown language refused','select set_lang(''fr'')','lang');
select set_config('request.uid', :'A', false); select t.ok('language changes only on the own profile', (select count(*) from profiles where lang='en')=1 and (select lang='en' from profiles where id=:'B'));
select set_active(:'B',false); select set_config('request.uid', :'B', false);
select t.fails('deactivated agent cannot change the language','select set_lang(''es'')','No autorizado');
select t.ok('deactivated agent loses access', (select count(*)=0 from leads)); select set_config('request.uid', :'A', false);
select t.ok('test data removed', delete_test_data()=15);
select t.ok('no leads left', (select count(*)=0 from leads));
select t.ok('no notices or test batches left', (select count(*)=0 from notices) and (select count(*)=0 from batches));
