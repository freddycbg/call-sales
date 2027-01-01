-- Phase 2: public funnel form, common pool, imports by age, fixed call results and notices for the admin.
alter table public.leads add column best_time text, add column video_seen text check (video_seen in ('con_estatus','sin_estatus')),
  add column consent_at timestamptz, add column close_reason text;

-- ---------- notices: only the admin reads them ----------
create table public.notices (
  id bigint generated always as identity primary key,
  kind text not null check (kind in ('fresh','duplicate')),
  lead_id bigint references public.leads on delete cascade,
  body text not null, phones text[] not null default '{}',
  email text,                          -- what happened with the e-mail: sent, no_key or failed
  is_test boolean not null default false, read_at timestamptz, created_at timestamptz not null default now()
);
create index on public.notices (lead_id);
alter table public.notices enable row level security;
create policy read on public.notices for select to authenticated using ((select private.is_admin()));
revoke all on public.notices from anon, authenticated;
grant select on public.notices to authenticated;
create function public.read_notices(p_to bigint) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'No autorizado' using errcode = '42501'; end if;
  update public.notices set read_at = now() where id <= p_to and read_at is null;
end $$;

-- ---------- public form ----------
create or replace function public.check_secret(p_name text, p_value text) returns boolean language plpgsql security definer set search_path = '' as $$
declare ok boolean;
begin
  if p_name not in ('lead_webhook','funnel_form','crm_setup') or coalesce(p_value,'') = '' then return false; end if;
  select exists (select 1 from vault.decrypted_secrets where name = p_name and sha256(convert_to(decrypted_secret,'UTF8')) = sha256(convert_to(p_value,'UTF8'))) into ok;
  return ok;
end $$;
-- 20 submissions an hour from one connection. Only a hash of the address is kept, for an hour.
create table private.form_hits (ip text not null, at timestamptz not null default now());
create index on private.form_hits (ip, at);
create function public.form_allowed(p_ip text) returns boolean language plpgsql security definer set search_path = '' as $$
declare h text := encode(sha256(convert_to(coalesce(p_ip,''),'UTF8')),'hex');
begin
  delete from private.form_hits where at < now() - interval '1 hour';
  if (select count(*) from private.form_hits where ip = h) >= 20 then return false; end if;
  insert into private.form_hits (ip) values (h); return true;
end $$;
-- The first admin receives the e-mails. Without a resend_key in Vault no e-mail is sent.
create function public.mail_setup() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('to', (select email from public.profiles where role = 'admin' and active order by created_at limit 1),
    'key', (select decrypted_secret from vault.decrypted_secrets where name = 'resend_key' limit 1)) $$;
create function public.notice_emailed(p_id bigint, p_result text) returns void language sql security definer set search_path = '' as
$$ update public.notices set email = p_result where id = p_id $$;

-- ---------- lead entry ----------
create or replace function private.yes_no(p text) returns boolean language sql immutable set search_path = '' as $$
  select case when lower(trim(p)) in ('si','sí','yes','y','s','true','1','con estatus','con') then true when lower(trim(p)) in ('no','n','false','0','sin estatus','sin') then false end $$;
create function private.at(p text) returns timestamptz language plpgsql stable set search_path = '' as $$
begin return nullif(trim(p),'')::timestamptz; exception when others then return null; end $$;
create or replace function private.put_lead(r jsonb, p_source text, p_lane smallint, p_batch bigint, p_agent uuid, p_by uuid, p_test boolean,
  out result text, out lead_id bigint) language plpgsql security definer set search_path = '' as $$
declare v_phone text := private.phone(r->>'phone'); v_state text;
begin
  if v_phone is null then result := 'invalid'; return; end if;
  select code into v_state from private.states where code = upper(trim(r->>'state')) or lower(name) = lower(trim(r->>'state'));
  insert into public.leads (name, phone, email, city, state, zip, lang, legal_status, source, lead_type, lane, batch_id, received_at, assigned_to, is_test, best_time, video_seen, consent_at)
  values (left(trim(coalesce(r->>'name','')),200), v_phone, nullif(left(lower(trim(r->>'email')),200),''), nullif(left(trim(r->>'city'),100),''), v_state,
    substring(r->>'zip' from '[0-9]{5}'), nullif(left(lower(trim(r->>'lang')),20),''), private.yes_no(r->>'legal_status'),
    p_source, nullif(left(trim(r->>'lead_type'),50),''), p_lane, p_batch, least(coalesce(private.at(r->>'received_at'), now()), now()), p_agent, p_test,
    nullif(left(trim(r->>'best_time'),60),''), case when r->>'video' in ('con_estatus','sin_estatus') then r->>'video' end, case when private.yes_no(r->>'consent') then now() end)
  on conflict (phone) do nothing returning id into lead_id;
  if lead_id is null then
    result := 'duplicate'; select id into lead_id from public.leads where phone = v_phone; return;
  end if;
  insert into public.status_history (lead_id, to_status, by_user) values (put_lead.lead_id, 'nuevo', p_by);
  result := 'new';
end $$;

-- A new lead stays unassigned. A repeated phone is refused, leaves a note on the lead and a notice for the admin.
create or replace function public.ingest_lead(p jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare x record; n bigint; src text := coalesce(nullif(left(trim(p->>'source'),100),''),'Meta'); test boolean := coalesce(private.yes_no(p->>'test'),false); who text := coalesce(nullif(left(trim(p->>'name'),200),''),'Sin nombre');
begin
  select * into x from private.put_lead(p, src, 1::smallint, null, null, null, test);
  if x.result = 'new' then
    insert into public.notices (kind, lead_id, body, is_test) values ('fresh', x.lead_id, who||' · '||src, test) returning id into n;
  elsif x.result = 'duplicate' then
    insert into public.notes (lead_id, body) values (x.lead_id, 'Volvió a enviar el formulario. Fuente: '||src);
    insert into public.notices (kind, lead_id, body, phones, is_test) values ('duplicate', x.lead_id, who||' · '||src, array[private.phone(p->>'phone')], test);
  end if;
  return jsonb_build_object('result', x.result, 'lead_id', x.lead_id, 'notice_id', n);
end $$;

create or replace function public.add_lead(p jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare x record; test boolean := coalesce(private.yes_no(p->>'test'),false);
begin
  if not private.is_active() then raise exception 'No autorizado' using errcode = '42501'; end if;
  select * into x from private.put_lead(p, coalesce(nullif(left(trim(p->>'source'),100),''),'Manual'), null, null,
    case when private.is_admin() then null else auth.uid() end, auth.uid(), test);
  if x.result = 'duplicate' then
    insert into public.notices (kind, lead_id, body, phones, is_test) select 'duplicate', x.lead_id, 'Alta manual de '||name, array[private.phone(p->>'phone')], test from public.profiles where id = auth.uid();
    if not private.sees(x.lead_id) then x.lead_id := null; end if;
  end if;
  return jsonb_build_object('result', x.result, 'lead_id', x.lead_id);
end $$;

-- One file, one batch per age range. Without any date it is one batch with the name of the purchase. Nothing is assigned.
create function private.age_band(p_days int) returns text language sql immutable set search_path = '' as $$
  select case when p_days is null then 'sin fecha' when p_days < 45 then '0–44 días' when p_days <= 90 then '45–90 días' when p_days <= 120 then '91–120 días' when p_days <= 180 then '121–180 días' else '181+ días' end $$;
drop function public.import_leads(jsonb,text,text,uuid[],boolean,text,numeric);
create function public.import_leads(p_rows jsonb, p_name text, p_source text, p_test boolean default false, p_type text default null, p_cost numeric default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; x record; b bigint; n int := 0; bad int := 0; dup text[] := '{}'; ids jsonb := '{}'; label text; dated boolean; d date; src text := trim(p_source);
begin
  if not private.is_admin() then raise exception 'No autorizado' using errcode = '42501'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) not between 1 and 5000 then raise exception 'Entre 1 y 5000 filas por archivo'; end if;
  if coalesce(src,'') = '' then raise exception 'Falta la fuente'; end if;
  select exists (select 1 from jsonb_array_elements(p_rows) e where private.at(e->>'received_at') is not null) into dated;
  for r in select * from jsonb_array_elements(p_rows) loop
    d := (private.at(r->>'received_at') at time zone 'UTC')::date;
    label := case when dated then src||' · '||private.age_band((now() at time zone 'UTC')::date - d) else coalesce(nullif(trim(p_name),''),src) end;
    b := (ids->>label)::bigint;
    if b is null then
      insert into public.batches (name, source, is_test, created_by) values (label, src, p_test, auth.uid()) returning id into b;
      ids := ids || jsonb_build_object(label, b);
    end if;
    select * into x from private.put_lead(r || jsonb_build_object('lead_type', p_type), src, 2::smallint, b, null, auth.uid(), p_test);
    if x.result = 'new' then n := n + 1; elsif x.result = 'duplicate' then dup := dup || private.phone(r->>'phone'); else bad := bad + 1; end if;
  end loop;
  delete from public.batches t where t.id in (select value::bigint from jsonb_each_text(ids)) and not exists (select 1 from public.leads where batch_id = t.id);
  -- The price of the purchase is shared by the number of leads; the cents left over go to the last batch.
  if p_cost is not null and n > 0 then
    update public.batches t set cost = trunc(p_cost * (select count(*) from public.leads where batch_id = t.id) / n, 2) where t.id in (select value::bigint from jsonb_each_text(ids));
    update public.batches t set cost = cost + p_cost - (select sum(cost) from public.batches where id in (select value::bigint from jsonb_each_text(ids)))
      where t.id = (select max(id) from public.batches where id in (select value::bigint from jsonb_each_text(ids)));
  end if;
  if cardinality(dup) > 0 then insert into public.notices (kind, body, phones, is_test) values ('duplicate', 'Importación '||src, dup, p_test); end if;
  return jsonb_build_object('new', n, 'duplicate', cardinality(dup), 'invalid', bad, 'phones', to_jsonb(dup), 'batches',
    (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'n', (select count(*) from public.leads where batch_id = t.id)) order by t.id), '[]') from public.batches t where t.id in (select value::bigint from jsonb_each_text(ids))));
end $$;

-- ---------- daily work ----------
create or replace function private.move(l public.leads, p_to public.lead_status) returns void language plpgsql security definer set search_path = '' as $$
begin
  if l.status = p_to then return; end if;
  update public.leads set status = p_to, status_at = now(), close_reason = null,
    next_call_at = case when p_to in ('vendido','no_vendido') then null else next_call_at end,
    appt_at = case when p_to = 'cita' then appt_at end where id = l.id;
  insert into public.status_history (lead_id, from_status, to_status, by_user) values (l.id, l.status, p_to, auth.uid());
  if l.status = 'vendido' then update public.sales set voided_at = now() where lead_id = l.id and voided_at is null; end if;
end $$;

-- A lead sold from the common pool leaves it: it now belongs to whoever sold it.
create or replace function public.register_sale(p_lead bigint, p_product text, p_monthly numeric, p_sold_on date) returns numeric language plpgsql security definer set search_path = '' as $$
declare l public.leads := private.lock_lead(p_lead); v numeric;
begin
  if l.status = 'vendido' then raise exception 'Este lead ya tiene una venta'; end if;
  if p_sold_on is null or p_sold_on > (now() at time zone 'Pacific/Kiritimati')::date then raise exception 'Fecha de venta no válida'; end if;
  insert into public.sales (lead_id, agent_id, product, monthly, sold_on, by_user)
  values (p_lead, coalesce(l.assigned_to, auth.uid()), trim(p_product), p_monthly, p_sold_on, auth.uid()) returning ap into v;
  update public.leads set assigned_to = coalesce(assigned_to, auth.uid()) where id = p_lead;
  perform private.move(l, 'vendido'); return v;
end $$;

-- Each call ends in one of seven results, and the result moves the lead. All or nothing.
drop function public.log_attempt(bigint,text,text,int);
create function public.log_attempt(p_lead bigint, p_kind text, p_result text default '', p_seconds int default null, p_at timestamptz default null,
  p_product text default null, p_monthly numeric default null, p_sold_on date default null) returns jsonb language plpgsql security definer set search_path = '' as $$
declare l public.leads := private.lock_lead(p_lead); tz text := coalesce(l.tzs[1],'America/New_York'); total int; today int; inh boolean := private.in_hours(l.tzs, now());
  spoke boolean := p_result in ('No interesado','Callback','Cita','Vendido'); is_call boolean := p_kind in ('call','inbound');
begin
  if is_call and coalesce(p_result,'') not in ('No contestó','Buzón','Número malo','No interesado','Callback','Cita','Vendido') then raise exception 'Elige el resultado de la llamada'; end if;
  if p_result = 'Callback' and (p_at is null or p_at <= now()) then raise exception 'Indica una fecha futura para volver a llamar'; end if;
  if l.status = 'vendido' and is_call and p_result not in ('No contestó','Buzón','Callback') then raise exception 'Este lead ya está VENDIDO. Cambia primero su estado.'; end if;
  select count(*), count(*) filter (where (at at time zone tz)::date = (now() at time zone tz)::date) into total, today
  from public.attempts where lead_id = p_lead and kind = 'call';
  if p_kind = 'call' and total >= 8 then raise exception 'Este lead ya tiene 8 intentos'; end if;
  if p_kind = 'call' and today >= 3 then raise exception 'Este lead ya tiene 3 intentos hoy'; end if;
  insert into public.attempts (lead_id, kind, n, result, seconds, out_of_hours, by_user)
  values (p_lead, p_kind, case when p_kind = 'call' then total + 1 end, case when is_call then p_result else '' end, p_seconds, not inh, auth.uid());
  if l.status = 'nuevo' and (p_kind = 'call' or is_call and spoke) then perform private.move(l, 'llamado'); end if;
  if is_call then
    if p_result in ('Número malo','No interesado') then
      perform public.set_status(p_lead, 'no_vendido'); update public.leads set close_reason = p_result where id = p_lead;
    elsif p_result = 'Cita' then
      if p_at is null then raise exception 'Falta la fecha de la cita'; end if;
      perform public.set_status(p_lead, 'cita', p_at); update public.leads set next_call_at = null where id = p_lead;
    elsif p_result = 'Vendido' then perform public.register_sale(p_lead, p_product, p_monthly, p_sold_on);
    elsif p_result = 'Callback' then
      if l.status = 'no_vendido' then perform public.set_status(p_lead, 'seguimiento'); end if;
      update public.leads set next_call_at = p_at where id = p_lead;
    end if;
  end if;
  return jsonb_build_object('n', total + 1, 'out_of_hours', not inh, 'send_message', p_kind = 'call' and total + 1 in (1,3,5));
end $$;

create or replace function public.delete_test_data() returns int language plpgsql security definer set search_path = '' as $$
declare c int;
begin
  if not private.is_admin() then raise exception 'No autorizado' using errcode = '42501'; end if;
  delete from public.notices where is_test;
  delete from public.leads where is_test; get diagnostics c = row_count;
  delete from public.batches b where is_test and not exists (select 1 from public.leads where batch_id = b.id); return c;
end $$;

revoke execute on all functions in schema private from public, anon;
revoke execute on function public.read_notices(bigint), public.form_allowed(text), public.mail_setup(), public.notice_emailed(bigint,text), public.import_leads(jsonb,text,text,boolean,text,numeric),
  public.log_attempt(bigint,text,text,int,timestamptz,text,numeric,date) from public, anon, authenticated;
grant execute on function public.form_allowed(text), public.mail_setup(), public.notice_emailed(bigint,text) to service_role;
grant execute on function public.read_notices(bigint), public.import_leads(jsonb,text,text,boolean,text,numeric), public.log_attempt(bigint,text,text,int,timestamptz,text,numeric,date) to authenticated;

-- The admin's board and notices change without reloading. Realtime applies the same read rules.
do $$ begin if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then alter publication supabase_realtime add table public.notices, public.attempts, public.sales; end if; end $$;
