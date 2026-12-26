create unique index if not exists petty_cash_one_active_fund_per_account on public.petty_cash_funds(tenant_id,cash_account_id) where is_active=true;
create or replace function public.create_petty_cash_fund(p_tenant_id uuid,p_cash_account_id uuid,p_fund_name text,p_ceiling_amount numeric default null,p_responsible_user_id uuid default null)
returns uuid language plpgsql security invoker set search_path=public,private,pg_temp as $function$
declare v_id uuid;
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
  or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
  or not private.has_tenant_permission(p_tenant_id,'petty_cash','create') then raise exception 'دسترسی تعریف تنخواه مجاز نیست'; end if;
 if nullif(trim(p_fund_name),'') is null or (p_ceiling_amount is not null and p_ceiling_amount<=0) then raise exception 'نام تنخواه و سقف معتبر الزامی است'; end if;
 if not exists(select 1 from public.cash_accounts ca where ca.id=p_cash_account_id and ca.tenant_id=p_tenant_id and ca.is_active and ca.account_type='cash') then raise exception 'حساب نقدی فعال برای تنخواه انتخاب کنید'; end if;
 if p_responsible_user_id is not null and not exists(select 1 from public.staff_profiles sp where sp.user_id=p_responsible_user_id and sp.tenant_id=p_tenant_id and sp.is_active) then raise exception 'مسئول تنخواه باید کاربر فعال همین حجره باشد'; end if;
 insert into public.petty_cash_funds(tenant_id,cash_account_id,fund_name,ceiling_amount,responsible_user_id,is_active)
 values(p_tenant_id,p_cash_account_id,trim(p_fund_name),p_ceiling_amount,p_responsible_user_id,true) returning id into v_id;
 return v_id;
end;$function$;
revoke all on function public.create_petty_cash_fund(uuid,uuid,text,numeric,uuid) from public;
grant execute on function public.create_petty_cash_fund(uuid,uuid,text,numeric,uuid) to authenticated;
