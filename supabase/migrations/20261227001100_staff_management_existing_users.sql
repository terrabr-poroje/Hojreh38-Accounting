create or replace function public.upsert_tenant_staff(
 p_tenant_id uuid,p_user_id uuid,p_full_name text,p_role_code text,p_is_active boolean default true
) returns uuid language plpgsql
set search_path = public, private, pg_temp
as $$
declare v_membership_id uuid; v_staff_role text;
begin
 if auth.uid() is null or p_tenant_id is null or p_user_id is null or p_user_id=auth.uid()
   or length(trim(coalesce(p_full_name,'')))<2
   or p_role_code not in ('accountant','seller','cashier','warehouse','custom') then
  raise exception 'اطلاعات عضو جدید معتبر نیست؛ مدیر سامانه را از این فرم تغییر ندهید';
 end if;
 if not private.is_tenant_member(p_tenant_id) or not private.has_tenant_role(p_tenant_id,array['manager']::text[]) then
  raise exception 'فقط مدیر حجره مجاز به مدیریت اعضاست';
 end if;
 if exists(select 1 from public.tenant_memberships m where m.tenant_id=p_tenant_id and m.user_id=p_user_id and m.role_code='manager') then
  raise exception 'عضو دارای نقش مدیر از این فرم قابل تغییر نیست';
 end if;
 if exists(select 1 from public.staff_profiles sp where sp.user_id=p_user_id and sp.tenant_id<>p_tenant_id) then
  raise exception 'این کاربر در حال حاضر به حجره دیگری متصل است؛ پروفایل کارکنان باید برای چندحجره‌ای شدن اصلاح شود';
 end if;
 v_staff_role:=case when p_role_code='custom' then 'viewer' else p_role_code end;
 insert into public.tenant_memberships(tenant_id,user_id,role_code,is_active)
 values(p_tenant_id,p_user_id,p_role_code,coalesce(p_is_active,true))
 on conflict(tenant_id,user_id) do update set role_code=excluded.role_code,is_active=excluded.is_active,updated_at=now()
 returning id into v_membership_id;
 insert into public.staff_profiles(user_id,tenant_id,full_name,role,is_active)
 values(p_user_id,p_tenant_id,trim(p_full_name),v_staff_role,coalesce(p_is_active,true))
 on conflict(user_id) do update set full_name=excluded.full_name,role=excluded.role,is_active=excluded.is_active,updated_at=now()
 where public.staff_profiles.tenant_id=excluded.tenant_id;
 if not found then raise exception 'پروفایل کاربر برای این حجره قابل اتصال نیست'; end if;
 return v_membership_id;
end;
$$;

create or replace function public.set_tenant_staff_status(
 p_tenant_id uuid,p_user_id uuid,p_is_active boolean
) returns void language plpgsql
set search_path = public, private, pg_temp
as $$
begin
 if auth.uid() is null or p_tenant_id is null or p_user_id is null or p_user_id=auth.uid() then
  raise exception 'مدیر جاری نمی‌تواند از این فرم خودش را غیرفعال کند';
 end if;
 if not private.is_tenant_member(p_tenant_id) or not private.has_tenant_role(p_tenant_id,array['manager']::text[]) then
  raise exception 'فقط مدیر حجره مجاز به تغییر وضعیت اعضاست';
 end if;
 if exists(select 1 from public.tenant_memberships m where m.tenant_id=p_tenant_id and m.user_id=p_user_id and m.role_code='manager') then
  raise exception 'مدیر حجره از این فرم قابل غیرفعال‌سازی نیست';
 end if;
 update public.tenant_memberships set is_active=coalesce(p_is_active,false),updated_at=now()
 where tenant_id=p_tenant_id and user_id=p_user_id;
 if not found then raise exception 'عضویت کاربر در این حجره پیدا نشد'; end if;
 update public.staff_profiles set is_active=coalesce(p_is_active,false),updated_at=now()
 where tenant_id=p_tenant_id and user_id=p_user_id;
end;
$$;

revoke all on function public.upsert_tenant_staff(uuid,uuid,text,text,boolean) from public,anon;
revoke all on function public.set_tenant_staff_status(uuid,uuid,boolean) from public,anon;
grant execute on function public.upsert_tenant_staff(uuid,uuid,text,text,boolean) to authenticated;
grant execute on function public.set_tenant_staff_status(uuid,uuid,boolean) to authenticated;
