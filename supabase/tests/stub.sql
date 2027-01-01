-- Stands in for the parts of Supabase the migration needs, for local tests only.
create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
create schema auth; grant usage on schema auth to public;
create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb default '{}', raw_app_meta_data jsonb default '{}');
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.uid', true),'')::uuid $$;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
create schema vault; create table vault.decrypted_secrets (name text, decrypted_secret text);
create function vault.create_secret(s text, n text) returns void language sql as $$ insert into vault.decrypted_secrets values (n, s) $$;
