-- Run once in the Supabase SQL editor, after creating your user in Authentication > Users.
update public.profiles set role = 'admin', active = true
where id = (select id from auth.users where lower(email) = lower('TU_CORREO'));
