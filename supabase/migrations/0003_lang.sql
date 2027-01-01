-- Language of the interface, kept per account. Spanish unless the person picks English.
alter table public.profiles add column lang text not null default 'es' check (lang in ('es','en'));
create function public.set_lang(p_lang text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_active() then raise exception 'No autorizado' using errcode = '42501'; end if;
  update public.profiles set lang = p_lang where id = auth.uid();
end $$;
revoke execute on function public.set_lang(text) from public, anon;
grant execute on function public.set_lang(text) to authenticated;
