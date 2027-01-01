-- $10K Month CRM. Browsers can only read (row level security); every write goes through a checked function.
create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to authenticated, service_role;

create type public.lead_status as enum ('nuevo','llamado','seguimiento','cita','vendido','no_vendido');

create table public.profiles (
  id uuid primary key references auth.users on delete cascade,
  name text not null default '', email text,
  role text not null default 'agent' check (role in ('admin','agent')),
  active boolean not null default false,
  details jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create table public.batches (
  id bigint generated always as identity primary key,
  name text not null, source text not null,
  cost numeric(10,2) check (cost >= 0),
  is_test boolean not null default false,
  created_by uuid references public.profiles, created_at timestamptz not null default now()
);
create table public.leads (
  id bigint generated always as identity primary key,
  name text not null default '', phone text not null unique check (phone ~ '^\+1[2-9][0-9]{9}$'),
  email text, city text, state text, zip text, lang text,
  legal_status boolean,
  source text not null, lead_type text, lane smallint check (lane in (1,2)),
  batch_id bigint references public.batches,
  received_at timestamptz not null default now(), created_at timestamptz not null default now(),
  assigned_to uuid references public.profiles,
  status public.lead_status not null default 'nuevo', status_at timestamptz not null default now(),
  next_call_at timestamptz, appt_at timestamptz,
  appt_result text check (appt_result in ('shown','no_show')),
  tzs text[] not null default '{}',   -- every time zone the lead may be in; usually one
  is_test boolean not null default false
);
create index on public.leads (assigned_to, status);
create index on public.leads (next_call_at) where next_call_at is not null;
create index on public.leads (batch_id);
create table public.status_history (
  id bigint generated always as identity primary key,
  lead_id bigint not null references public.leads on delete cascade,
  from_status public.lead_status, to_status public.lead_status not null,
  by_user uuid references public.profiles, at timestamptz not null default now()
);
create table public.attempts (
  id bigint generated always as identity primary key,
  lead_id bigint not null references public.leads on delete cascade,
  kind text not null check (kind in ('call','inbound','sms','whatsapp')),
  n smallint,                          -- 1 to 8, outgoing calls only
  result text not null default '', seconds int check (seconds >= 0),
  out_of_hours boolean,                -- null when the lead has no known time zone
  by_user uuid not null references public.profiles, at timestamptz not null default now()
);
create table public.notes (
  id bigint generated always as identity primary key,
  lead_id bigint not null references public.leads on delete cascade,
  body text not null check (length(body) between 1 and 5000),
  by_user uuid references public.profiles, at timestamptz not null default now()
);
create table public.sales (
  id bigint generated always as identity primary key,
  lead_id bigint not null references public.leads on delete cascade,
  agent_id uuid not null references public.profiles,
  product text not null check (length(trim(product)) > 0),
  monthly numeric(10,2) not null check (monthly > 0),
  ap numeric(12,2) generated always as (monthly * 12) stored,
  sold_on date not null, voided_at timestamptz,
  by_user uuid not null references public.profiles, created_at timestamptz not null default now()
);
create unique index one_live_sale on public.sales (lead_id) where voided_at is null;
create index on public.sales (agent_id, sold_on);
create index on public.status_history (lead_id);
create index on public.attempts (lead_id, at);
create index on public.notes (lead_id);

-- ---------- who is asking ----------
create function private.is_active() returns boolean language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.profiles where id = auth.uid() and active) $$;
create function private.is_admin() returns boolean language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.profiles where id = auth.uid() and active and role = 'admin') $$;
create function private.sees(p_lead bigint) returns boolean language sql stable security definer set search_path = '' as
$$ select private.is_admin() or (private.is_active() and exists (select 1 from public.leads where id = p_lead and assigned_to = auth.uid())) $$;

-- Closed sign-up: an account is accepted only if the server allowed that email in the last hour.
create table private.allowed_accounts (email text primary key, name text not null, role text not null check (role in ('admin','agent')), at timestamptz not null default now());
create function public.allow_account(p_email text, p_name text, p_role text default 'agent') returns void language sql security definer set search_path = '' as $$
  insert into private.allowed_accounts (email, name, role) values (lower(trim(p_email)), trim(p_name), p_role)
  on conflict (email) do update set name = excluded.name, role = excluded.role, at = now() $$;
create function private.new_user() returns trigger language plpgsql security definer set search_path = '' as $$
declare a private.allowed_accounts;
begin
  delete from private.allowed_accounts where email = lower(new.email) and at > now() - interval '1 hour' returning * into a;
  if a.email is null then raise exception 'Registro cerrado'; end if;
  insert into public.profiles (id, name, email, role, active) values (new.id, a.name, a.email, a.role, true);
  return new;
end $$;
-- Compares a value with a secret kept in Supabase Vault, without returning the secret.
create function public.check_secret(p_name text, p_value text) returns boolean language plpgsql security definer set search_path = '' as $$
declare ok boolean;
begin
  if p_name not in ('lead_webhook','crm_setup') or coalesce(p_value,'') = '' then return false; end if;
  select exists (select 1 from vault.decrypted_secrets where name = p_name and sha256(convert_to(decrypted_secret,'UTF8')) = sha256(convert_to(p_value,'UTF8'))) into ok;
  return ok;
end $$;
create trigger crm_new_user after insert on auth.users for each row execute function private.new_user();

alter table public.profiles enable row level security;
alter table public.batches enable row level security;
alter table public.leads enable row level security;
alter table public.status_history enable row level security;
alter table public.attempts enable row level security;
alter table public.notes enable row level security;
alter table public.sales enable row level security;
create policy read on public.profiles for select to authenticated using (id = (select auth.uid()) or (select private.is_admin()));
create policy read on public.batches for select to authenticated using ((select private.is_admin()));
create policy read on public.leads for select to authenticated using ((select private.is_admin()) or (assigned_to = (select auth.uid()) and (select private.is_active())));
create policy read on public.status_history for select to authenticated using (private.sees(lead_id));
create policy read on public.attempts for select to authenticated using (private.sees(lead_id));
create policy read on public.notes for select to authenticated using (private.sees(lead_id));
create policy read on public.sales for select to authenticated using ((select private.is_admin()) or (agent_id = (select auth.uid()) and (select private.is_active())));
revoke all on public.profiles, public.batches, public.leads, public.status_history, public.attempts, public.notes, public.sales from anon, authenticated;
grant select on public.profiles, public.batches, public.leads, public.status_history, public.attempts, public.notes, public.sales to authenticated;

-- ---------- time zones ----------
create table private.states (code text primary key, name text not null, tzs text[] not null);
insert into private.states
select code, name, case z when 'E' then '{America/New_York}' when 'C' then '{America/Chicago}' when 'M' then '{America/Denver}' when 'P' then '{America/Los_Angeles}'
  when 'EC' then '{America/New_York,America/Chicago}' when 'CE' then '{America/Chicago,America/New_York}' when 'CM' then '{America/Chicago,America/Denver}'
  when 'MP' then '{America/Denver,America/Los_Angeles}' when 'PM' then '{America/Los_Angeles,America/Denver}'
  when 'AZ' then '{America/Phoenix}' when 'AK' then '{America/Anchorage}' when 'HI' then '{Pacific/Honolulu}' else '{America/Puerto_Rico}' end::text[]
from (values ('AL','Alabama','C'),('AK','Alaska','AK'),('AZ','Arizona','AZ'),('AR','Arkansas','C'),('CA','California','P'),('CO','Colorado','M'),('CT','Connecticut','E'),('DE','Delaware','E'),('DC','District of Columbia','E'),('FL','Florida','EC'),('GA','Georgia','E'),('HI','Hawaii','HI'),('ID','Idaho','MP'),('IL','Illinois','C'),('IN','Indiana','EC'),('IA','Iowa','C'),('KS','Kansas','CM'),('KY','Kentucky','EC'),('LA','Louisiana','C'),('ME','Maine','E'),('MD','Maryland','E'),('MA','Massachusetts','E'),('MI','Michigan','EC'),('MN','Minnesota','C'),('MS','Mississippi','C'),('MO','Missouri','C'),('MT','Montana','M'),('NE','Nebraska','CM'),('NV','Nevada','P'),('NH','New Hampshire','E'),('NJ','New Jersey','E'),('NM','New Mexico','M'),('NY','New York','E'),('NC','North Carolina','E'),('ND','North Dakota','CM'),('OH','Ohio','E'),('OK','Oklahoma','C'),('OR','Oregon','PM'),('PA','Pennsylvania','E'),('PR','Puerto Rico','PR'),('RI','Rhode Island','E'),('SC','South Carolina','E'),('SD','South Dakota','CM'),('TN','Tennessee','CE'),('TX','Texas','CM'),('UT','Utah','M'),('VT','Vermont','E'),('VA','Virginia','E'),('WA','Washington','P'),('WV','West Virginia','E'),('WI','Wisconsin','C'),('WY','Wyoming','M')) v(code,name,z);

-- In states split by a time zone line, the ZIP prefix picks a side only where it is clear.
-- Otherwise both zones are kept and a call counts as in hours only if it is in hours in both.
create function private.zones(p_state text, p_zip text) returns text[] language sql stable security definer set search_path = '' as $$
  select coalesce((select case when z is null then s.tzs
    when s.code = 'FL' then case when z = 325 then '{America/Chicago}' when z = 324 then s.tzs else '{America/New_York}' end
    when s.code = 'TN' then case when z in (376,377,378,379) then '{America/New_York}' when z in (370,371,372,380,381,382,383) then '{America/Chicago}' else s.tzs end
    when s.code = 'KY' then case when z between 400 and 418 then '{America/New_York}' when z in (420,422,423,424) then '{America/Chicago}' else s.tzs end
    when s.code = 'IN' then case when z in (460,461,462,467,468,469,470,471,472,473,474) then '{America/New_York}' else s.tzs end
    when s.code = 'MI' then case when z between 480 and 497 then '{America/New_York}' else s.tzs end
    when s.code = 'TX' then case when z = 799 then '{America/Denver}' when z = 798 then s.tzs else '{America/Chicago}' end
    when s.code = 'KS' then case when z between 660 and 676 then '{America/Chicago}' else s.tzs end
    when s.code = 'NE' then case when z between 680 and 689 then '{America/Chicago}' when z = 693 then '{America/Denver}' else s.tzs end
    when s.code = 'SD' then case when z between 570 and 574 then '{America/Chicago}' when z = 577 then '{America/Denver}' else s.tzs end
    when s.code = 'ND' then case when z between 580 and 584 then '{America/Chicago}' else s.tzs end
    when s.code = 'ID' then case when z in (832,833,834,836,837) then '{America/Denver}' else s.tzs end
    when s.code = 'OR' then case when z between 970 and 978 then '{America/Los_Angeles}' else s.tzs end
    else s.tzs end::text[]
    from private.states s, (select case when p_zip ~ '^[0-9]{5}' then left(p_zip,3)::int end z) x where s.code = p_state), '{}') $$;

-- 8 a.m. to 9 p.m. for the lead. Null when the zone is unknown.
create function private.in_hours(p_tzs text[], p_at timestamptz) returns boolean language sql stable set search_path = '' as
$$ select bool_and((p_at at time zone t)::time >= '08:00' and (p_at at time zone t)::time < '21:00') from unnest(p_tzs) t $$;

create function private.lead_defaults() returns trigger language plpgsql security definer set search_path = '' as $$
begin new.tzs := private.zones(new.state, new.zip); return new; end $$;
create trigger lead_defaults before insert or update of state, zip on public.leads for each row execute function private.lead_defaults();

-- ---------- lead entry ----------
create function private.phone(p text) returns text language sql immutable set search_path = '' as $$
  select case when d ~ '^1[2-9][0-9]{9}$' then '+'||d when d ~ '^[2-9][0-9]{9}$' then '+1'||d end
  from (select regexp_replace(coalesce(p,''),'[^0-9]','','g') d) x $$;
create function private.yes_no(p text) returns boolean language sql immutable set search_path = '' as $$
  select case when lower(trim(p)) in ('si','sí','yes','y','s','true','1') then true when lower(trim(p)) in ('no','n','false','0') then false end $$;

-- Returns 'new', 'duplicate' or 'invalid' and the lead id.
create function private.put_lead(r jsonb, p_source text, p_lane smallint, p_batch bigint, p_agent uuid, p_by uuid, p_test boolean,
  out result text, out lead_id bigint) language plpgsql security definer set search_path = '' as $$
declare v_phone text := private.phone(r->>'phone'); v_state text; v_at timestamptz;
begin
  if v_phone is null then result := 'invalid'; return; end if;
  select code into v_state from private.states where code = upper(trim(r->>'state')) or lower(name) = lower(trim(r->>'state'));
  begin v_at := nullif(trim(r->>'received_at'),'')::timestamptz; exception when others then v_at := null; end;
  insert into public.leads (name, phone, email, city, state, zip, lang, legal_status, source, lead_type, lane, batch_id, received_at, assigned_to, is_test)
  values (left(trim(coalesce(r->>'name','')),200), v_phone, nullif(left(lower(trim(r->>'email')),200),''), nullif(left(trim(r->>'city'),100),''), v_state,
    substring(r->>'zip' from '[0-9]{5}'), nullif(left(lower(trim(r->>'lang')),20),''), private.yes_no(r->>'legal_status'),
    p_source, nullif(left(trim(r->>'lead_type'),50),''), p_lane, p_batch, least(coalesce(v_at, now()), now()), p_agent, p_test)
  on conflict (phone) do nothing returning id into lead_id;
  if lead_id is null then
    result := 'duplicate'; select id into lead_id from public.leads where phone = v_phone; return;
  end if;
  insert into public.status_history (lead_id, to_status, by_user) values (put_lead.lead_id, 'nuevo', p_by);
  result := 'new';
end $$;

-- Webhook. Only the server key can call it. A repeated phone never replaces the lead: it leaves a note on it.
create function public.ingest_lead(p jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare x record;
begin
  select * into x from private.put_lead(p, coalesce(nullif(left(trim(p->>'source'),100),''),'Meta'), 1::smallint, null, null, null, coalesce(private.yes_no(p->>'test'),false));
  if x.result = 'duplicate' then
    insert into public.notes (lead_id, body) values (x.lead_id, 'Volvió a enviar el formulario. Fuente: '||coalesce(nullif(left(trim(p->>'source'),100),''),'Meta'));
  end if;
  return jsonb_build_object('result', x.result, 'lead_id', x.lead_id);
end $$;

create function public.add_lead(p jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare x record;
begin
  if not private.is_active() then raise exception 'No autorizado' using errcode = '42501'; end if;
  select * into x from private.put_lead(p, coalesce(nullif(left(trim(p->>'source'),100),''),'Manual'), null, null,
    case when private.is_admin() then null else auth.uid() end, auth.uid(), coalesce(private.yes_no(p->>'test'),false));
  if x.result = 'duplicate' and not private.sees(x.lead_id) then x.lead_id := null; end if;
  return jsonb_build_object('result', x.result, 'lead_id', x.lead_id);
end $$;

-- p_agents: none leaves the batch unassigned, one takes it all, several share it in turns.
create function public.import_leads(p_rows jsonb, p_name text, p_source text, p_agents uuid[] default '{}', p_test boolean default false, p_type text default null, p_cost numeric default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; x record; b bigint; n int := 0; d int := 0; bad int := 0; k int := coalesce(array_length(p_agents,1),0);
begin
  if not private.is_admin() then raise exception 'No autorizado' using errcode = '42501'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) not between 1 and 5000 then raise exception 'Entre 1 y 5000 filas por lote'; end if;
  if coalesce(trim(p_source),'') = '' then raise exception 'Falta la fuente'; end if;
  if exists (select 1 from unnest(p_agents) a where not exists (select 1 from public.profiles where id = a and active)) then raise exception 'Agente no válido'; end if;
  insert into public.batches (name, source, cost, is_test, created_by) values (coalesce(nullif(trim(p_name),''),p_source), trim(p_source), p_cost, p_test, auth.uid()) returning id into b;
  for r in select * from jsonb_array_elements(p_rows) loop
    select * into x from private.put_lead(r || jsonb_build_object('lead_type', p_type), trim(p_source), 2::smallint, b, case when k > 0 then p_agents[1 + n % k] end, auth.uid(), p_test);
    if x.result = 'new' then n := n + 1; elsif x.result = 'duplicate' then d := d + 1; else bad := bad + 1; end if;
  end loop;
  return jsonb_build_object('batch_id', b, 'new', n, 'duplicate', d, 'invalid', bad);
end $$;

create function public.assign_leads(p_leads bigint[], p_agents uuid[]) returns int language plpgsql security definer set search_path = '' as $$
declare c int; k int := coalesce(array_length(p_agents,1),0);
begin
  if not private.is_admin() then raise exception 'No autorizado' using errcode = '42501'; end if;
  if exists (select 1 from unnest(p_agents) a where not exists (select 1 from public.profiles where id = a and active)) then raise exception 'Agente no válido'; end if;
  update public.leads l set assigned_to = case when k > 0 then p_agents[1 + (o.i - 1) % k] end
  from unnest(p_leads) with ordinality o(id, i) where l.id = o.id;
  get diagnostics c = row_count; return c;
end $$;

-- ---------- daily work ----------
create function private.lock_lead(p_lead bigint) returns public.leads language plpgsql security definer set search_path = '' as $$
declare l public.leads;
begin
  if not private.sees(p_lead) then raise exception 'Lead no disponible' using errcode = '42501'; end if;
  select * into l from public.leads where id = p_lead for update; return l;
end $$;
create function private.move(l public.leads, p_to public.lead_status) returns void language plpgsql security definer set search_path = '' as $$
begin
  if l.status = p_to then return; end if;
  update public.leads set status = p_to, status_at = now(),
    next_call_at = case when p_to in ('vendido','no_vendido') then null else next_call_at end,
    appt_at = case when p_to = 'cita' then appt_at end where id = l.id;
  insert into public.status_history (lead_id, from_status, to_status, by_user) values (l.id, l.status, p_to, auth.uid());
  if l.status = 'vendido' then update public.sales set voided_at = now() where lead_id = l.id and voided_at is null; end if;
end $$;

create function public.set_status(p_lead bigint, p_status public.lead_status, p_appt timestamptz default null) returns void language plpgsql security definer set search_path = '' as $$
declare l public.leads := private.lock_lead(p_lead);
begin
  if p_status = 'vendido' and l.status <> 'vendido' then raise exception 'Registra la venta para marcar VENDIDO'; end if;
  if p_status = 'cita' and coalesce(p_appt, l.appt_at) is null then raise exception 'Falta la fecha de la cita'; end if;
  perform private.move(l, p_status);
  if p_status = 'cita' then update public.leads set appt_at = coalesce(p_appt, l.appt_at), appt_result = null where id = l.id; end if;
end $$;

-- A no-show goes back to follow-up.
create function public.set_appt_result(p_lead bigint, p_result text) returns void language plpgsql security definer set search_path = '' as $$
declare l public.leads := private.lock_lead(p_lead);
begin
  if l.status <> 'cita' then raise exception 'Este lead no tiene una cita'; end if;
  update public.leads set appt_result = p_result where id = p_lead;
  if p_result = 'no_show' then perform private.move(l, 'seguimiento'); end if;
end $$;

-- 8 outgoing calls per lead, 3 per day on the lead's own calendar. Calling out of hours is recorded, not blocked.
create function public.log_attempt(p_lead bigint, p_kind text, p_result text default '', p_seconds int default null) returns jsonb language plpgsql security definer set search_path = '' as $$
declare l public.leads := private.lock_lead(p_lead); tz text := coalesce(l.tzs[1],'America/New_York'); total int; today int; inh boolean := private.in_hours(l.tzs, now());
begin
  if p_kind = 'call' then
    select count(*), count(*) filter (where (at at time zone tz)::date = (now() at time zone tz)::date) into total, today
    from public.attempts where lead_id = p_lead and kind = 'call';
    if total >= 8 then raise exception 'Este lead ya tiene 8 intentos'; end if;
    if today >= 3 then raise exception 'Este lead ya tiene 3 intentos hoy'; end if;
  end if;
  insert into public.attempts (lead_id, kind, n, result, seconds, out_of_hours, by_user)
  values (p_lead, p_kind, case when p_kind = 'call' then total + 1 end, left(coalesce(p_result,''),200), p_seconds, not inh, auth.uid());
  if l.status = 'nuevo' and p_kind = 'call' then perform private.move(l, 'llamado'); end if;
  return jsonb_build_object('n', total + 1, 'out_of_hours', not inh, 'send_message', p_kind = 'call' and total + 1 in (1,3,5));
end $$;

create function public.add_note(p_lead bigint, p_body text) returns void language plpgsql security definer set search_path = '' as $$
begin perform private.lock_lead(p_lead); insert into public.notes (lead_id, body, by_user) values (p_lead, trim(p_body), auth.uid()); end $$;

create function public.set_next_call(p_lead bigint, p_at timestamptz) returns void language plpgsql security definer set search_path = '' as $$
begin perform private.lock_lead(p_lead); update public.leads set next_call_at = p_at where id = p_lead; end $$;

-- The sale belongs to the lead's agent; an unassigned lead's sale belongs to whoever records it.
create function public.register_sale(p_lead bigint, p_product text, p_monthly numeric, p_sold_on date) returns numeric language plpgsql security definer set search_path = '' as $$
declare l public.leads := private.lock_lead(p_lead); v numeric;
begin
  if l.status = 'vendido' then raise exception 'Este lead ya tiene una venta'; end if;
  if p_sold_on is null or p_sold_on > (now() at time zone 'Pacific/Kiritimati')::date then raise exception 'Fecha de venta no válida'; end if;
  insert into public.sales (lead_id, agent_id, product, monthly, sold_on, by_user)
  values (p_lead, coalesce(l.assigned_to, auth.uid()), trim(p_product), p_monthly, p_sold_on, auth.uid()) returning ap into v;
  perform private.move(l, 'vendido'); return v;
end $$;

create function public.set_active(p_user uuid, p_active boolean) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() or p_user = auth.uid() then raise exception 'No autorizado' using errcode = '42501'; end if;
  update public.profiles set active = p_active where id = p_user;
end $$;
create function public.save_details(p jsonb) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_active() or jsonb_typeof(p) <> 'object' or length(p::text) > 20000 then raise exception 'No autorizado' using errcode = '42501'; end if;
  update public.profiles set details = p where id = auth.uid();
end $$;
create function public.delete_test_data() returns int language plpgsql security definer set search_path = '' as $$
declare c int;
begin
  if not private.is_admin() then raise exception 'No autorizado' using errcode = '42501'; end if;
  delete from public.leads where is_test; get diagnostics c = row_count;
  delete from public.batches b where is_test and not exists (select 1 from public.leads where batch_id = b.id); return c;
end $$;

revoke execute on all functions in schema private from public, anon;
grant execute on function private.is_active(), private.is_admin(), private.sees(bigint) to authenticated;
revoke execute on function public.ingest_lead(jsonb), public.add_lead(jsonb), public.import_leads(jsonb,text,text,uuid[],boolean,text,numeric), public.assign_leads(bigint[],uuid[]),
  public.set_status(bigint,public.lead_status,timestamptz), public.log_attempt(bigint,text,text,int), public.add_note(bigint,text), public.set_next_call(bigint,timestamptz),
  public.register_sale(bigint,text,numeric,date), public.set_active(uuid,boolean), public.set_appt_result(bigint,text), public.save_details(jsonb), public.delete_test_data() from public, anon, authenticated;
grant execute on function public.ingest_lead(jsonb) to service_role;
grant select on public.profiles to service_role;
revoke execute on function public.allow_account(text,text,text), public.check_secret(text,text) from public, anon, authenticated;
grant execute on function public.allow_account(text,text,text), public.check_secret(text,text) to service_role;
grant execute on function public.add_lead(jsonb), public.import_leads(jsonb,text,text,uuid[],boolean,text,numeric), public.assign_leads(bigint[],uuid[]),
  public.set_status(bigint,public.lead_status,timestamptz), public.log_attempt(bigint,text,text,int), public.add_note(bigint,text), public.set_next_call(bigint,timestamptz),
  public.register_sale(bigint,text,numeric,date), public.set_active(uuid,boolean), public.set_appt_result(bigint,text), public.save_details(jsonb), public.delete_test_data() to authenticated;

-- New leads appear without reloading. Realtime applies the same read rules.
do $$ begin if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then alter publication supabase_realtime add table public.leads; end if; end $$;
