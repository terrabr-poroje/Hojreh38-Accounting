create or replace function public.create_counterparty_portal_link_v2(
 p_tenant_id uuid,p_party_id uuid,p_expires_at timestamptz
)
returns jsonb
language plpgsql security invoker set search_path=public,private,extensions,pg_temp
as $function$
declare v_token text; v_session_id uuid;
begin
 v_token:=public.create_counterparty_portal_link(p_tenant_id,p_party_id,p_expires_at);
 select id into v_session_id from public.counterparty_portal_sessions
 where tenant_id=p_tenant_id and party_id=p_party_id
  and token_hash=encode(extensions.digest(v_token,'sha256'),'hex');
 if v_session_id is null then raise exception 'ایجاد نشست لینک دسترسی ناموفق بود'; end if;
 return jsonb_build_object('token',v_token,'session_id',v_session_id,'expires_at',p_expires_at);
end;
$function$;
revoke all on function public.create_counterparty_portal_link_v2(uuid,uuid,timestamptz) from public;
grant execute on function public.create_counterparty_portal_link_v2(uuid,uuid,timestamptz) to authenticated;
