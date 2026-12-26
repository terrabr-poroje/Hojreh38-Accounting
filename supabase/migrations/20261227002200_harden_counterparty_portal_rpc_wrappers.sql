grant usage on schema private to anon,authenticated;

create or replace function public.get_counterparty_portal_snapshot(p_token text)
returns jsonb
language sql
security invoker
set search_path=''
as $$ select private.get_counterparty_portal_snapshot(p_token); $$;

create or replace function public.update_counterparty_portal_phone(p_token text,p_phone text)
returns text
language sql
security invoker
set search_path=''
as $$ select private.update_counterparty_portal_phone(p_token,p_phone); $$;

revoke all on function public.get_counterparty_portal_snapshot(text) from public;
grant execute on function public.get_counterparty_portal_snapshot(text) to anon,authenticated;
revoke all on function public.update_counterparty_portal_phone(text,text) from public;
grant execute on function public.update_counterparty_portal_phone(text,text) to anon,authenticated;

revoke all on function private.get_counterparty_portal_snapshot(text) from public;
grant execute on function private.get_counterparty_portal_snapshot(text) to anon,authenticated;
revoke all on function private.update_counterparty_portal_phone(text,text) from public;
grant execute on function private.update_counterparty_portal_phone(text,text) to anon,authenticated;
