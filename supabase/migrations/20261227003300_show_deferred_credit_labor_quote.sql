create or replace function public.get_labor_quote(
 p_tenant_id uuid,p_invoice_at timestamptz,p_invoice_kind text,p_weight_kg numeric
)
returns table(labor_amount numeric,applied_rate numeric,weight_threshold_kg numeric,credit_invoice_mode text)
language plpgsql security invoker set search_path=public,private,pg_temp
as $function$
declare v_rate public.labor_rate_versions%rowtype;
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
  or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
  or not private.has_tenant_permission(p_tenant_id,'labor','read') then
  raise exception 'مجوز مشاهده تعرفه کارگری وجود ندارد';
 end if;
 if p_invoice_kind not in ('cash','credit') or coalesce(p_weight_kg,0)<0 then raise exception 'اطلاعات محاسبه کارگری معتبر نیست'; end if;
 select * into v_rate from public.labor_rate_versions r
 where r.tenant_id=p_tenant_id and r.is_active and r.effective_from<=coalesce(p_invoice_at,now())
  and (r.effective_to is null or r.effective_to>coalesce(p_invoice_at,now()))
 order by r.effective_from desc limit 1;
 if not found then raise exception 'تعرفه فعال کارگری برای این تاریخ تعریف نشده است'; end if;
 return query select
  case when p_weight_kg>=v_rate.weight_threshold_kg then v_rate.rate_at_or_above else v_rate.rate_below_threshold end,
  case when p_weight_kg>=v_rate.weight_threshold_kg then v_rate.rate_at_or_above else v_rate.rate_below_threshold end,
  v_rate.weight_threshold_kg,v_rate.credit_invoice_mode;
end;
$function$;
revoke all on function public.get_labor_quote(uuid,timestamptz,text,numeric) from public;
grant execute on function public.get_labor_quote(uuid,timestamptz,text,numeric) to authenticated;