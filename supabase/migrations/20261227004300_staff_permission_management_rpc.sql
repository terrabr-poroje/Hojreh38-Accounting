create or replace function public.set_member_permissions(
 p_tenant_id uuid,p_membership_id uuid,p_permissions jsonb
)
returns integer
language plpgsql security invoker set search_path=public,private,pg_temp
as $function$
declare
 v_role text; v_item jsonb; v_resource text; v_action text; v_count integer:=0;
 v_allowed text[]:=array[
  'cash_accounts:read','cash_transactions:create','cash_transactions:read','cashbox:create',
  'chart_of_accounts:read','checks:create','checks:update','consignment_expenses:create','consignment_expenses:update',
  'consignments:close','consignments:update','driver_freight_payments:create',
  'financial_periods:close','financial_periods:create','financial_periods:reopen',
  'financial_vouchers:create','journal_entries:create','journal_entries:read','journal_lines:read',
  'labor:create','labor:read','labor:update','own_purchases:create','petty_cash:create',
  'sales_invoices:create','sales_returns:create','settlements:create'
 ];
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
  or not private.has_tenant_role(p_tenant_id,array['manager']::text[]) then
  raise exception 'فقط مدیر حجره مجاز به تنظیم اختیارات کارکنان است';
 end if;
 if jsonb_typeof(p_permissions)<>'array' then raise exception 'فهرست اختیارات معتبر نیست'; end if;
 select role_code into v_role from public.tenant_memberships
 where id=p_membership_id and tenant_id=p_tenant_id for update;
 if not found or v_role in ('manager','accountant') then
  raise exception 'برای مدیر و حسابدار ارشد، اختیارات پیش‌فرض نقش اعمال می‌شود';
 end if;
 if exists(select 1 from jsonb_array_elements(p_permissions) x group by x->>'resource_code',x->>'action_code' having count(*)>1) then
  raise exception 'اختیار تکراری در فهرست وجود دارد';
 end if;
 for v_item in select value from jsonb_array_elements(p_permissions) loop
  v_resource:=nullif(trim(v_item->>'resource_code'),'');
  v_action:=nullif(trim(v_item->>'action_code'),'');
  if coalesce(v_resource,'')||':'||coalesce(v_action,'')<>all(v_allowed)
    or coalesce((v_item->>'allowed')::boolean,true)=false then
   raise exception 'کد اختیار نامعتبر است یا مقدار مجاز باید فعال باشد';
  end if;
 end loop;
 delete from public.member_permissions where tenant_id=p_tenant_id and membership_id=p_membership_id;
 for v_item in select value from jsonb_array_elements(p_permissions) loop
  insert into public.member_permissions(tenant_id,membership_id,resource_code,action_code,allowed)
  values(p_tenant_id,p_membership_id,trim(v_item->>'resource_code'),trim(v_item->>'action_code'),true);
  v_count:=v_count+1;
 end loop;
 return v_count;
end;
$function$;
revoke all on function public.set_member_permissions(uuid,uuid,jsonb) from public;
grant execute on function public.set_member_permissions(uuid,uuid,jsonb) to authenticated;
