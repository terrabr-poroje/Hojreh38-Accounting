create or replace function public.set_tenant_staff_status(
 p_tenant_id uuid,p_user_id uuid,p_is_active boolean
) returns void language plpgsql security definer
set search_path = ''
as $$
declare v_membership uuid;
begin
 if auth.uid() is null or p_tenant_id is null or p_user_id is null or p_user_id=auth.uid() then
  raise exception 'مدیر جاری نمی‌تواند از این فرم خودش را غیرفعال کند';
 end if;
 if not private.is_tenant_member(p_tenant_id) or not private.has_tenant_role(p_tenant_id,array['manager']::text[]) then
  raise exception 'فقط مدیر حجره مجاز به تغییر وضعیت اعضاست';
 end if;
 select id into v_membership from public.tenant_memberships
 where tenant_id=p_tenant_id and user_id=p_user_id;
 if not found then raise exception 'عضویت کاربر در این حجره پیدا نشد'; end if;
 if exists(select 1 from public.tenant_memberships where id=v_membership and role_code='manager') then
  raise exception 'مدیر حجره از این فرم قابل غیرفعال‌سازی نیست';
 end if;
 update public.tenant_memberships set is_active=coalesce(p_is_active,false),updated_at=now()
 where id=v_membership;
 update public.staff_profiles set is_active=coalesce(p_is_active,false),updated_at=now()
 where tenant_id=p_tenant_id and user_id=p_user_id;
 if not coalesce(p_is_active,false) then
  update auth.sessions set not_after=now(),updated_at=now()
  where user_id=p_user_id and (not_after is null or not_after>now());
  update public.device_registry set revoked_at=coalesce(revoked_at,now())
  where membership_id=v_membership and revoked_at is null;
 end if;
end;
$$;
revoke all on function public.set_tenant_staff_status(uuid,uuid,boolean) from public,anon;
grant execute on function public.set_tenant_staff_status(uuid,uuid,boolean) to authenticated;
