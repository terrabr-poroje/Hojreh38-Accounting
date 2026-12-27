alter table public.daily_labor_closures add column if not exists reopen_reason text;
alter table public.daily_labor_closures add column if not exists reopened_by uuid references auth.users(id) on delete set null;
alter table public.daily_labor_closures add column if not exists reopened_at timestamptz;

create or replace function public.reopen_daily_labor_closure(p_tenant_id uuid,p_closure_date date,p_reason text)
returns uuid language plpgsql security invoker set search_path=public,private,pg_temp
as $function$
declare v_id uuid;
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
  or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
  or not private.has_tenant_permission(p_tenant_id,'labor','update') then
  raise exception 'مجوز بازگشایی گزارش کارگری وجود ندارد';
 end if;
 if nullif(trim(p_reason),'') is null or length(trim(p_reason))<5 then raise exception 'علت بازگشایی باید حداقل ۵ حرف باشد'; end if;
 update public.daily_labor_closures
 set status='reversed',reopen_reason=trim(p_reason),reopened_by=auth.uid(),reopened_at=now()
 where tenant_id=p_tenant_id and closure_date=p_closure_date and status='posted'
 returning id into v_id;
 if v_id is null then raise exception 'گزارش کارگری بسته‌شده برای این تاریخ پیدا نشد'; end if;
 return v_id;
end;
$function$;

do $$
declare v_def text; v_next text; v_anchor text; v_insert text;
begin
 v_def:=pg_get_functiondef('public.record_credit_labor_aggregate(uuid,date,timestamptz,uuid[],jsonb,text,text)'::regprocedure);
 v_anchor:=' if exists(select 1 from public.labor_entries le where le.tenant_id=p_tenant_id and le.status=''posted'' and le.source_invoice_ids && p_invoice_ids) then';
 v_insert:=' if exists(select 1 from public.daily_labor_closures dlc where dlc.tenant_id=p_tenant_id and dlc.closure_date=(v_collection_at at time zone ''Asia/Tehran'')::date and dlc.status=''posted'') then
  raise exception ''روز دریافت کارگری بسته است؛ ابتدا با ثبت علت آن را بازگشایی کنید'';
 end if;
';
 v_next:=replace(v_def,v_anchor,v_insert||v_anchor);
 if v_next=v_def then raise exception 'closed daily labor guard target not found'; end if;
 execute v_next;
end;
$$;
revoke all on function public.reopen_daily_labor_closure(uuid,date,text) from public;
grant execute on function public.reopen_daily_labor_closure(uuid,date,text) to authenticated;
