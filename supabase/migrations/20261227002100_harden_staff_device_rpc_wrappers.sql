do $$
declare v_def text;
begin
 v_def:=pg_get_functiondef('public.register_current_device(uuid,text,text,text,uuid)'::regprocedure);
 v_def:=replace(v_def,'CREATE OR REPLACE FUNCTION public.register_current_device','CREATE OR REPLACE FUNCTION private.register_current_device');
 v_def:=replace(v_def,'SET search_path TO ''public'', ''private'', ''pg_temp''','SET search_path TO ''''');
 if position('FUNCTION private.register_current_device' in v_def)=0 then raise exception 'device registration function copy failed'; end if;
 execute v_def;

 v_def:=pg_get_functiondef('public.revoke_tenant_member_sessions(uuid,uuid)'::regprocedure);
 v_def:=replace(v_def,'CREATE OR REPLACE FUNCTION public.revoke_tenant_member_sessions','CREATE OR REPLACE FUNCTION private.revoke_tenant_member_sessions');
 v_def:=replace(v_def,'SET search_path TO ''public'', ''private'', ''pg_temp''','SET search_path TO ''''');
 if position('FUNCTION private.revoke_tenant_member_sessions' in v_def)=0 then raise exception 'session revoke function copy failed'; end if;
 execute v_def;

 v_def:=pg_get_functiondef('public.set_tenant_device_status(uuid,uuid,boolean)'::regprocedure);
 v_def:=replace(v_def,'CREATE OR REPLACE FUNCTION public.set_tenant_device_status','CREATE OR REPLACE FUNCTION private.set_tenant_device_status');
 v_def:=replace(v_def,'SET search_path TO ''public'', ''private'', ''pg_temp''','SET search_path TO ''''');
 if position('FUNCTION private.set_tenant_device_status' in v_def)=0 then raise exception 'device status function copy failed'; end if;
 execute v_def;

 v_def:=pg_get_functiondef('public.set_tenant_staff_status(uuid,uuid,boolean)'::regprocedure);
 v_def:=replace(v_def,'CREATE OR REPLACE FUNCTION public.set_tenant_staff_status','CREATE OR REPLACE FUNCTION private.set_tenant_staff_status');
 v_def:=replace(v_def,'SET search_path TO ''public'', ''private'', ''pg_temp''','SET search_path TO ''''');
 if position('FUNCTION private.set_tenant_staff_status' in v_def)=0 then raise exception 'staff status function copy failed'; end if;
 execute v_def;
end;
$$;

grant usage on schema private to authenticated;
grant execute on function private.register_current_device(uuid,text,text,text,uuid) to authenticated;
grant execute on function private.revoke_tenant_member_sessions(uuid,uuid) to authenticated;
grant execute on function private.set_tenant_device_status(uuid,uuid,boolean) to authenticated;
grant execute on function private.set_tenant_staff_status(uuid,uuid,boolean) to authenticated;

create or replace function public.register_current_device(p_tenant_id uuid,p_device_fingerprint text,p_device_name text,p_platform text,p_auth_session_id uuid)
returns uuid language sql security invoker set search_path=''
as $$ select private.register_current_device($1,$2,$3,$4,$5); $$;

create or replace function public.revoke_tenant_member_sessions(p_tenant_id uuid,p_user_id uuid)
returns integer language sql security invoker set search_path=''
as $$ select private.revoke_tenant_member_sessions($1,$2); $$;

create or replace function public.set_tenant_device_status(p_tenant_id uuid,p_device_id uuid,p_revoked boolean)
returns void language sql security invoker set search_path=''
as $$ select private.set_tenant_device_status($1,$2,$3); $$;

create or replace function public.set_tenant_staff_status(p_tenant_id uuid,p_user_id uuid,p_is_active boolean)
returns void language sql security invoker set search_path=''
as $$ select private.set_tenant_staff_status($1,$2,$3); $$;

revoke all on function public.register_current_device(uuid,text,text,text,uuid) from public,anon,authenticated;
grant execute on function public.register_current_device(uuid,text,text,text,uuid) to authenticated;
revoke all on function public.revoke_tenant_member_sessions(uuid,uuid) from public,anon,authenticated;
grant execute on function public.revoke_tenant_member_sessions(uuid,uuid) to authenticated;
revoke all on function public.set_tenant_device_status(uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function public.set_tenant_device_status(uuid,uuid,boolean) to authenticated;
revoke all on function public.set_tenant_staff_status(uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function public.set_tenant_staff_status(uuid,uuid,boolean) to authenticated;
