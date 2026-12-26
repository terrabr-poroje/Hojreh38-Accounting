drop policy if exists cashbox_closures_select on public.cashbox_closures;
create policy cashbox_closures_select on public.cashbox_closures for select to authenticated using (private.has_tenant_permission(tenant_id,'cashbox_closures','read'));
drop policy if exists cashbox_closures_insert on public.cashbox_closures;
create policy cashbox_closures_insert on public.cashbox_closures for insert to authenticated with check (private.has_tenant_permission(tenant_id,'cashbox_closures','create'));
create or replace function public.close_cashbox_day(p_tenant_id uuid,p_cash_account_id uuid,p_closure_date date,p_counted_balance numeric,p_notes text default null)
returns uuid language plpgsql security invoker set search_path=public,private,pg_temp as $function$
declare v_opening numeric(18,2);v_calculated numeric(18,2);v_id uuid;
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
  or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
  or not private.has_tenant_permission(p_tenant_id,'cashbox_closures','create')
  or not private.has_tenant_permission(p_tenant_id,'cash_transactions','read') then raise exception 'دسترسی بستن صندوق مجاز نیست'; end if;
 if p_cash_account_id is null or p_closure_date is null or p_counted_balance is null or p_counted_balance<0 then raise exception 'تاریخ، حساب و شمارش نقدی معتبر الزامی است'; end if;
 select opening_balance into v_opening from public.cash_accounts where id=p_cash_account_id and tenant_id=p_tenant_id and is_active for update;
 if not found then raise exception 'حساب نقدی فعال پیدا نشد'; end if;
 select round(v_opening+coalesce(sum(case when ct.transaction_type='in' then ct.amount else -ct.amount end),0),2) into v_calculated
 from public.cash_transactions ct where ct.tenant_id=p_tenant_id and ct.cash_account_id=p_cash_account_id
 and ct.transaction_at<((p_closure_date+1)::timestamp at time zone 'Asia/Tehran');
 insert into public.cashbox_closures(tenant_id,cash_account_id,closure_date,calculated_balance,counted_balance,difference_amount,closed_by,notes)
 values(p_tenant_id,p_cash_account_id,p_closure_date,coalesce(v_calculated,v_opening),p_counted_balance,p_counted_balance-coalesce(v_calculated,v_opening),auth.uid(),nullif(trim(p_notes),'')) returning id into v_id;
 return v_id;
end;$function$;
revoke all on function public.close_cashbox_day(uuid,uuid,date,numeric,text) from public;
grant execute on function public.close_cashbox_day(uuid,uuid,date,numeric,text) to authenticated;
