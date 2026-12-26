create or replace function public.get_counterparty_portal_snapshot(p_token text)
returns jsonb language sql security definer
set search_path = ''
as $$ select private.get_counterparty_portal_snapshot(p_token); $$;

create or replace function public.update_counterparty_portal_phone(p_token text,p_phone text)
returns text language sql security definer
set search_path = ''
as $$ select private.update_counterparty_portal_phone(p_token,p_phone); $$;

revoke all on function public.get_counterparty_portal_snapshot(text) from public;
revoke all on function public.update_counterparty_portal_phone(text,text) from public;
grant execute on function public.get_counterparty_portal_snapshot(text) to anon,authenticated;
grant execute on function public.update_counterparty_portal_phone(text,text) to anon,authenticated;
