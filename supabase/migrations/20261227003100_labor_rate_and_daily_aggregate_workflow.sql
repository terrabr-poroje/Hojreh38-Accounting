alter table public.labor_entries add column if not exists voucher_id uuid references public.financial_vouchers(id) on delete restrict;
alter table public.labor_entries add column if not exists idempotency_key text;
create unique index if not exists uq_labor_entries_tenant_idempotency on public.labor_entries(tenant_id,idempotency_key) where idempotency_key is not null;
drop policy if exists labor_entries_update on public.labor_entries;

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
  case when p_invoice_kind='credit' and v_rate.credit_invoice_mode='aggregate_after_day' then 0::numeric
   when p_weight_kg>=v_rate.weight_threshold_kg then v_rate.rate_at_or_above else v_rate.rate_below_threshold end,
  case when p_weight_kg>=v_rate.weight_threshold_kg then v_rate.rate_at_or_above else v_rate.rate_below_threshold end,
  v_rate.weight_threshold_kg,v_rate.credit_invoice_mode;
end;
$function$;

create or replace function public.record_credit_labor_aggregate(
 p_tenant_id uuid,p_entry_date date,p_invoice_ids uuid[],p_parts jsonb,p_notes text,p_idempotency_key text
)
returns uuid
language plpgsql security invoker set search_path=public,private,pg_temp
as $function$
declare
 v_key text:=nullif(trim(p_idempotency_key),'');
 v_entry_id uuid; v_voucher_id uuid; v_income_account uuid;
 v_expected numeric(18,2):=0; v_paid numeric(18,2):=0; v_parts_count integer:=0;
 v_invoice record; v_rate public.labor_rate_versions%rowtype; v_weight numeric(18,3); v_amount numeric(18,2);
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
  or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
  or not private.has_tenant_permission(p_tenant_id,'labor','create')
  or not private.has_tenant_permission(p_tenant_id,'financial_vouchers','create')
  or not private.has_tenant_permission(p_tenant_id,'journal_entries','create') then
  raise exception 'مجوز ثبت کارگری تجمیعی وجود ندارد';
 end if;
 if p_entry_date is null or coalesce(array_length(p_invoice_ids,1),0)=0 or jsonb_typeof(p_parts)<>'array' then
  raise exception 'تاریخ، فاکتورهای نسیه و روش‌های دریافت الزامی است';
 end if;
 if (select count(distinct x) from unnest(p_invoice_ids) x)<>array_length(p_invoice_ids,1) then
  raise exception 'فاکتور تکراری در فهرست کارگری وجود دارد';
 end if;
 if v_key is not null then
  perform pg_advisory_xact_lock(hashtextextended(p_tenant_id::text||':credit-labor:'||v_key,0));
  select id into v_entry_id from public.labor_entries where tenant_id=p_tenant_id and idempotency_key=v_key;
  if v_entry_id is not null then return v_entry_id; end if;
 end if;
 if exists(select 1 from public.labor_entries le where le.tenant_id=p_tenant_id and le.status='posted' and le.source_invoice_ids && p_invoice_ids) then
  raise exception 'برای یکی از فاکتورها قبلاً کارگری تجمیعی ثبت شده است';
 end if;
 for v_invoice in
  select si.id,si.invoice_at,si.invoice_kind,si.status,si.labor_amount,
   coalesce(sum(sil.net_weight_kg),0)::numeric(18,3) invoice_weight
  from public.sales_invoices si
  left join public.sales_invoice_lines sil on sil.invoice_id=si.id and sil.tenant_id=si.tenant_id
  where si.tenant_id=p_tenant_id and si.id=any(p_invoice_ids)
  group by si.id,si.invoice_at,si.invoice_kind,si.status,si.labor_amount
  order by si.invoice_at,si.id
 loop
  if v_invoice.invoice_kind<>'credit' or v_invoice.status<>'posted' or v_invoice.invoice_at::date<>p_entry_date or coalesce(v_invoice.labor_amount,0)<>0 then
   raise exception 'فقط فاکتور نسیه همان روز که کارگری روی فاکتور ندارد قابل تجمیع است';
  end if;
  select * into v_rate from public.labor_rate_versions r
   where r.tenant_id=p_tenant_id and r.is_active and r.effective_from<=v_invoice.invoice_at
    and (r.effective_to is null or r.effective_to>v_invoice.invoice_at)
   order by r.effective_from desc limit 1;
  if not found or v_rate.credit_invoice_mode<>'aggregate_after_day' then
   raise exception 'تعرفه این تاریخ برای تجمیع کارگری فاکتور نسیه تنظیم نشده است';
  end if;
  if v_invoice.invoice_weight<=0 then raise exception 'وزن فاکتور برای محاسبه کارگری معتبر نیست'; end if;
  v_amount:=case when v_invoice.invoice_weight>=v_rate.weight_threshold_kg then v_rate.rate_at_or_above else v_rate.rate_below_threshold end;
  v_expected:=v_expected+v_amount;
 end loop;
 select id into v_income_account from public.chart_of_accounts where tenant_id=p_tenant_id and account_code='4200' and is_active and allow_posting;
 if v_income_account is null then raise exception 'سرفصل درآمد کارگری فعال نیست'; end if;
 select coalesce(sum(round(coalesce((x->>'amount')::numeric,0),2)),0),count(*) into v_paid,v_parts_count
 from jsonb_array_elements(p_parts) x;
 if v_parts_count=0 or v_paid<>round(v_expected,2) then
  raise exception 'جمع روش‌های دریافت باید دقیقاً برابر کارگری محاسبه‌شده باشد: %',round(v_expected,2);
 end if;
 v_voucher_id:=public.record_general_financial_voucher(
  p_tenant_id,'receipt',v_income_account,null,round(v_expected,2),p_parts,
  p_entry_date::timestamp at time zone 'Asia/Tehran','دریافت کارگری تجمیعی فاکتورهای نسیه',
  case when v_key is null then null else 'credit-labor:'||v_key end
 );
 insert into public.labor_entries(
  tenant_id,entry_no,entry_type,entry_date,amount,source_invoice_ids,notes,status,created_by,voucher_id,idempotency_key
 ) values(
  p_tenant_id,nextval('public.labor_entries_entry_no_seq'),'credit_aggregate',p_entry_date,
  round(v_expected,2),p_invoice_ids,nullif(trim(p_notes),''),'posted',auth.uid(),v_voucher_id,v_key
 ) returning id into v_entry_id;
 return v_entry_id;
end;
$function$;

create or replace function public.close_daily_labor(p_tenant_id uuid,p_closure_date date)
returns uuid
language plpgsql security invoker set search_path=public,private,pg_temp
as $function$
declare
 v_id uuid; v_cash numeric(18,2); v_credit numeric(18,2); v_returns numeric(18,2); v_total numeric(18,2); v_entry_ids uuid[];
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
  or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
  or not private.has_tenant_permission(p_tenant_id,'labor','update') then
  raise exception 'مجوز بستن کارگری روزانه وجود ندارد';
 end if;
 if p_closure_date is null then raise exception 'تاریخ بستن کارگری الزامی است'; end if;
 select id into v_id from public.daily_labor_closures where tenant_id=p_tenant_id and closure_date=p_closure_date for update;
 if v_id is not null then
  if exists(select 1 from public.daily_labor_closures where id=v_id and status='posted') then return v_id; end if;
 end if;
 select coalesce(sum(le.amount),0) into v_cash from public.labor_entries le
 where le.tenant_id=p_tenant_id and le.entry_date=p_closure_date and le.entry_type='cash_invoice_auto' and le.status='posted';
 select coalesce(sum(le.amount),0) into v_credit from public.labor_entries le
 where le.tenant_id=p_tenant_id and le.entry_date=p_closure_date and le.entry_type='credit_aggregate' and le.status='posted';
 select coalesce(sum(le.amount),0) into v_returns from public.labor_entries le
 where le.tenant_id=p_tenant_id and le.entry_date=p_closure_date and le.entry_type='return_adjustment' and le.status='posted';
 select coalesce(array_agg(le.id order by le.entry_no),array[]::uuid[]) into v_entry_ids
 from public.labor_entries le where le.tenant_id=p_tenant_id and le.entry_date=p_closure_date and le.status='posted';
 v_total:=round(v_cash+v_credit-v_returns,2);
 if v_id is null then
  insert into public.daily_labor_closures(tenant_id,closure_date,cash_invoice_labor,credit_labor_received,return_labor_deduction,total_labor_amount,status,labor_entry_ids,closed_by,closed_at)
  values(p_tenant_id,p_closure_date,v_cash,v_credit,v_returns,v_total,'posted',v_entry_ids,auth.uid(),now()) returning id into v_id;
 else
  update public.daily_labor_closures set cash_invoice_labor=v_cash,credit_labor_received=v_credit,return_labor_deduction=v_returns,total_labor_amount=v_total,status='posted',labor_entry_ids=v_entry_ids,closed_by=auth.uid(),closed_at=now()
  where id=v_id and tenant_id=p_tenant_id;
 end if;
 return v_id;
end;
$function$;

do $$
declare v_def text; v_next text; v_marker text; v_insert text;
begin
 v_def:=pg_get_functiondef('public.issue_consignment_sales_invoice(uuid,timestamptz,text,jsonb,text,numeric,jsonb,text,text,text)'::regprocedure);
 v_marker:='  for v_receipt in select value from jsonb_array_elements(v_receipt_parts)';
 v_insert:='  if p_invoice_kind=''cash'' and v_labor>0 then
    insert into public.labor_entries(tenant_id,entry_no,entry_type,entry_date,amount,source_invoice_ids,notes,status,created_by,idempotency_key)
    values(v_tenant_id,nextval(''public.labor_entries_entry_no_seq''),''cash_invoice_auto'',coalesce(p_invoice_at::date,current_date),v_labor,array[v_invoice_id],nullif(trim(p_notes),'' ''),''posted'',auth.uid(),case when v_key is null then null else ''cash-invoice-labor:''||v_key end);
  end if;
';
 v_next:=replace(v_def,v_marker,v_insert||v_marker);
 if v_next=v_def then raise exception 'cash labor entry insertion point not found'; end if;
 execute v_next;
end;
$$;

revoke all on function public.get_labor_quote(uuid,timestamptz,text,numeric) from public;
grant execute on function public.get_labor_quote(uuid,timestamptz,text,numeric) to authenticated;
revoke all on function public.record_credit_labor_aggregate(uuid,date,uuid[],jsonb,text,text) from public;
grant execute on function public.record_credit_labor_aggregate(uuid,date,uuid[],jsonb,text,text) to authenticated;
revoke all on function public.close_daily_labor(uuid,date) from public;
grant execute on function public.close_daily_labor(uuid,date) to authenticated;
