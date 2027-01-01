-- Lets one admin email in. Run it in the Supabase SQL editor and, within the hour,
-- create that user in Authentication > Users. Needed only on a new installation.
select public.allow_account('TU_CORREO', 'TU_NOMBRE', 'admin');
