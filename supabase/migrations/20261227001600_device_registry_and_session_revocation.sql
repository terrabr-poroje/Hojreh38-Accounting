alter table public.device_registry add column if not exists auth_session_id uuid;
create unique index if not exists uq_device_registry_auth_session
 on public.device_registry(auth_session_id) where auth_session_id is not null;

create or replace function public.register_current_device(
 p_tenant_id uuid,p_device_fingerprint text,p_device_name text,p_platform text,p_auth_session_id uuid
) returns uuid language plpgsql security definer
set search_path = ''
as $$
declare v_membership uuid; v_hash text; v_device public.device_registry%rowtype;
begin
 if auth.uid() is null or p_tenant_id is null or p_device_fingerprint is null
  or length(p_device_fingerprint)<32 or p_auth_session_id is null
  or p_platform not in ('windows','android','ios','web') then
  raise exception 'اطلاعات ثبت دستگاه معتبر نیست';
 end if;
 select m.id into v_membership from public.tenant_memberships m
 join public.staff_profiles sp on sp.user_id=m.user_id and sp.tenant_id=m.tenant_id
 where m.tenant_id=p_tenant_id and m.user_id=auth.uid() and m.is_active and sp.is_active;
 if not found then raise exception 'عضویت فعال برای ثبت دستگاه وجود ندارد'; end if;
 if not exists(select 1 from auth.sessions s where s.id=p_auth_session_id and s.user_id=auth.uid()
  and (s.not_after is null or s.not_after>now())) then
  raise exception 'نشست ورود معتبر نیست';
 end if;
 v_hash:=encode(extensions.digest(p_device_fingerprint,'sha256'),'hex');
 select * into v_device from public.device_registry d
 where d.tenant_id=p_tenant_id and d.device_fingerprint_hash=v_hash for update;
 if found and v_device.revoked_at is not null then
  update auth.sessions set not_after=now(),updated_at=now() where id=p_auth_session_id and user_id=auth.uid();
  raise exception 'این دستگاه قبلاً توسط مدیر لغو شده است؛ برای فعال‌سازی با مدیر حجره تماس بگیرید';
 end if;
 if found and v_device.membership_id<>v_membership then raise exception 'این دستگاه به عضویت دیگری متصل است'; end if;
 insert into public.device_registry(tenant_id,membership_id,device_fingerprint_hash,device_name,platform,last_seen_at,auth_session_id)
 values(p_tenant_id,v_membership,v_hash,left(coalesce(p_device_name,'دستگاه ناشناس'),160),p_platform,now(),p_auth_session_id)
 on conflict(tenant_id,device_fingerprint_hash) do update set
  device_name=excluded.device_name,platform=excluded.platform,last_seen_at=now(),auth_session_id=excluded.auth_session_id
 where public.device_registry.revoked_at is null
 returning id into v_device.id;
 if v_device.id is null then raise exception 'ثبت این دستگاه مجاز نیست'; end if;
 return v_device.id;
end;
$$;

create or replace function public.set_tenant_device_status(
 p_tenant_id uuid,p_device_id uuid,p_revoked boolean
) returns void language plpgsql security definer
set search_path = ''
as $$
declare v_device public.device_registry%rowtype; v_user uuid;
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
  or not private.has_tenant_role(p_tenant_id,array['manager']::text[]) then
  raise exception 'فقط مدیر حجره مجاز به مدیریت دستگاه‌هاست';
 end if;
 select d.* into v_device from public.device_registry d
 where d.id=p_device_id and d.tenant_id=p_tenant_id for update;
 if not found then raise exception 'دستگاه پیدا نشد'; end if;
 select m.user_id into v_user from public.tenant_memberships m where m.id=v_device.membership_id;
 if exists(select 1 from public.tenant_memberships m where m.id=v_device.membership_id and m.role_code='manager') then
  raise exception 'دستگاه مدیر جاری از این فرم قابل لغو نیست';
 end if;
 if coalesce(p_revoked,false) then
  update public.device_registry set revoked_at=coalesce(revoked_at,now()) where id=v_device.id;
  update auth.sessions set not_after=now(),updated_at=now()
   where user_id=v_user and ((v_device.auth_session_id is not null and id=v_device.auth_session_id) or id in (
    select d.auth_session_id from public.device_registry d where d.membership_id=v_device.membership_id and d.auth_session_id is not null
   ));
 else
  update public.device_registry set revoked_at=null,auth_session_id=null where id=v_device.id;
 end if;
end;
$$;

create or replace function public.revoke_tenant_member_sessions(
 p_tenant_id uuid,p_user_id uuid
) returns integer language plpgsql security definer
set search_path = ''
as $$
declare v_membership uuid; v_count integer;
begin
 if auth.uid() is null or p_user_id is null or p_user_id=auth.uid()
  or not private.is_tenant_member(p_tenant_id)
  or not private.has_tenant_role(p_tenant_id,array['manager']::text[]) then
  raise exception 'مدیر جاری نمی‌تواند نشست خودش را از این فرم لغو کند؛ فقط مدیر حجره مجاز است';
 end if;
 select id into v_membership from public.tenant_memberships
 where tenant_id=p_tenant_id and user_id=p_user_id and is_active;
 if not found then raise exception 'عضو فعال پیدا نشد'; end if;
 if exists(select 1 from public.tenant_memberships where id=v_membership and role_code='manager') then
  raise exception 'نشست مدیر حجره از این فرم قابل لغو نیست';
 end if;
 update auth.sessions set not_after=now(),updated_at=now()
 where user_id=p_user_id and (not_after is null or not_after>now());
 get diagnostics v_count=row_count;
 update public.device_registry set revoked_at=coalesce(revoked_at,now())
 where membership_id=v_membership and revoked_at is null;
 return v_count;
end;
$$;

revoke all on function public.register_current_device(uuid,text,text,text,uuid) from public,anon;
revoke all on function public.set_tenant_device_status(uuid,uuid,boolean) from public,anon;
revoke all on function public.revoke_tenant_member_sessions(uuid,uuid) from public,anon;
grant execute on function public.register_current_device(uuid,text,text,text,uuid) to authenticated;
grant execute on function public.set_tenant_device_status(uuid,uuid,boolean) to authenticated;
grant execute on function public.revoke_tenant_member_sessions(uuid,uuid) to authenticated;
