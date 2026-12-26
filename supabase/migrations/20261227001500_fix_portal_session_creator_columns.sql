create or replace function public.create_counterparty_portal_link(
 p_tenant_id uuid,p_party_id uuid,p_expires_at timestamptz
) returns text language plpgsql
set search_path = public, private, extensions, pg_temp
as $$
declare v_token text;
begin
 if auth.uid() is null or p_tenant_id is null or p_party_id is null
   or p_expires_at is null or p_expires_at<=now() or p_expires_at>now()+interval '90 days' then
  raise exception 'تاریخ انقضای لینک باید حداکثر تا ۹۰ روز آینده باشد';
 end if;
 if not private.is_tenant_member(p_tenant_id)
   or not private.has_tenant_role(p_tenant_id,array['manager','accountant']::text[]) then
  raise exception 'فقط مدیر یا حسابدار مجاز به ایجاد لینک دسترسی است';
 end if;
 if not exists(select 1 from public.parties p where p.id=p_party_id and p.tenant_id=p_tenant_id and p.is_active) then
  raise exception 'شخص انتخاب‌شده در این حجره فعال نیست';
 end if;
 v_token:=encode(extensions.gen_random_bytes(32),'hex');
 insert into public.counterparty_portal_sessions(tenant_id,party_id,token_hash,expires_at)
 values(p_tenant_id,p_party_id,encode(extensions.digest(v_token,'sha256'),'hex'),p_expires_at);
 return v_token;
end;
$$;
