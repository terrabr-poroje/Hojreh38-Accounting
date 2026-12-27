drop function if exists public.record_credit_labor_aggregate(uuid,date,uuid[],jsonb,text,text);
create or replace function public.record_credit_labor_aggregate(
 p_tenant_id uuid,p_invoice_date date,p_collected_at timestamptz,p_invoice_ids uuid[],p_parts jsonb,p_notes text,p_idempotency_key text
)
returns uuid
language plpgsql security invoker set search_path=public,private,pg_temp
as $function$
declare
 v_key text:=nullif(trim(p_idempotency_key),'');
 v_entry_id uuid; v_voucher_id uuid; v_income_account uuid;
 v_expected numeric(18,2):=0; v_paid numeric(18,2):=0; v_parts_count integer:=0;
 v_invoice record; v_rate public.labor_rate_versions%rowtype; v_amount numeric(18,2);
 v_collection_at timestamptz:=coalesce(p_collected_at,now());
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
  or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
  or not private.has_tenant_permission(p_tenant_id,'labor','create')
  or not private.has_tenant_permission(p_tenant_id,'financial_vouchers','create')
  or not private.has_tenant_permission(p_tenant_id,'journal_entries','create') then
  raise exception 'مجوز ثبت کارگری تجمیعی وجود ندارد';
 end if;
 if p_invoice_date is null or coalesce(array_length(p_invoice_ids,1),0)=0 or jsonb_typeof(p_parts)<>'array' then
  raise exception 'تاریخ فاکتورها، فاکتورهای نسیه و روش‌های دریافت الزامی است';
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
  if v_invoice.invoice_kind<>'credit' or v_invoice.status<>'posted'
    or (v_invoice.invoice_at at time zone 'Asia/Tehran')::date<>p_invoice_date
    or coalesce(v_invoice.labor_amount,0)<>0 then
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
 select coalesce(sum(round(coalesce((x->>'amount')::numeric,0),2)),0),count(*) into v_paid,v_parts_count from jsonb_array_elements(p_parts) x;
 if v_parts_count=0 or v_paid<>round(v_expected,2) then
  raise exception 'جمع روش‌های دریافت باید دقیقاً برابر کارگری محاسبه‌شده باشد: %',round(v_expected,2);
 end if;
 v_voucher_id:=public.record_general_financial_voucher(
  p_tenant_id,'receipt',v_income_account,null,round(v_expected,2),p_parts,
  v_collection_at,'دریافت کارگری تجمیعی فاکتورهای نسیه',
  case when v_key is null then null else 'credit-labor:'||v_key end
 );
 insert into public.labor_entries(
  tenant_id,entry_type,entry_date,amount,source_invoice_ids,notes,status,created_by,voucher_id,idempotency_key
 ) values(
  p_tenant_id,'credit_aggregate',(v_collection_at at time zone 'Asia/Tehran')::date,
  round(v_expected,2),p_invoice_ids,nullif(trim(p_notes),''),'posted',auth.uid(),v_voucher_id,v_key
 ) returning id into v_entry_id;
 return v_entry_id;
end;
$function$;
revoke all on function public.record_credit_labor_aggregate(uuid,date,timestamptz,uuid[],jsonb,text,text) from public;
grant execute on function public.record_credit_labor_aggregate(uuid,date,timestamptz,uuid[],jsonb,text,text) to authenticated;
