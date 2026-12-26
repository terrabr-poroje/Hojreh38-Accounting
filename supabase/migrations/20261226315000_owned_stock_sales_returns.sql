create or replace function public.record_sales_return(
 p_tenant_id uuid,p_invoice_id uuid,p_lines jsonb,p_labor_deduction numeric default 0,
 p_reason text default null,p_return_date timestamptz default now(),p_idempotency_key text default null
) returns uuid language plpgsql
set search_path = public, private, pg_temp
as $$
declare
 v_invoice public.sales_invoices%rowtype; v_alloc public.sales_line_allocations%rowtype;
 v_sale record; v_item public.consignment_items%rowtype; v_purchase public.own_purchases%rowtype;
 v_return_id uuid; v_key text:=nullif(trim(p_idempotency_key),''); v_line jsonb; v_allocation_id uuid;
 v_weight numeric(14,3); v_units numeric(14,3); v_amount numeric(18,2);
 v_previous_weight numeric(14,3); v_previous_units numeric(14,3); v_previous_amount numeric(18,2);
 v_remaining_weight numeric(14,3); v_remaining_units numeric(14,3); v_remaining_amount numeric(18,2);
 v_commission numeric(18,2); v_owner_share numeric(18,2); v_total numeric(18,2):=0;
 v_labor numeric(18,2):=round(coalesce(p_labor_deduction,0),2); v_credit numeric(18,2);
 v_lines_json jsonb:='[]'::jsonb; v_owner_account uuid; v_commission_account uuid;
 v_ar_account uuid; v_labor_account uuid; v_sales_account uuid; v_inventory_account uuid; v_cogs_account uuid;
 v_destination text; v_cogs numeric(18,2); v_new_remaining numeric(14,3);
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
   or not private.has_tenant_permission(p_tenant_id,'sales_returns','create')
   or not private.has_tenant_permission(p_tenant_id,'journal_entries','create') then
  raise exception 'دسترسی ثبت برگشت فروش مجاز نیست';
 end if;
 if p_invoice_id is null or jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 or v_labor<0 then
  raise exception 'اطلاعات برگشت فروش معتبر نیست';
 end if;
 select * into v_invoice from public.sales_invoices where id=p_invoice_id and tenant_id=p_tenant_id for update;
 if not found or v_invoice.status<>'posted' then raise exception 'فاکتور فروش معتبر و ثبت‌شده پیدا نشد'; end if;
 if v_key is not null then
  perform pg_advisory_xact_lock(hashtextextended(p_tenant_id::text||':sales-return:'||v_key,0));
  select id into v_return_id from public.sales_returns where tenant_id=p_tenant_id and idempotency_key=v_key;
  if v_return_id is not null then return v_return_id; end if;
 end if;
 if (select count(*) from jsonb_array_elements(p_lines))<>(select count(distinct (value->>'source_allocation_id')::uuid) from jsonb_array_elements(p_lines)) then
  raise exception 'هر تخصیص فروش در یک سند برگشت فقط یک‌بار مجاز است';
 end if;
 select id into v_owner_account from public.chart_of_accounts where tenant_id=p_tenant_id and account_code='2100' and is_active and allow_posting;
 select id into v_commission_account from public.chart_of_accounts where tenant_id=p_tenant_id and account_code='4100' and is_active and allow_posting;
 select id into v_ar_account from public.chart_of_accounts where tenant_id=p_tenant_id and account_code='1200' and is_active and allow_posting;
 select id into v_labor_account from public.chart_of_accounts where tenant_id=p_tenant_id and account_code='4200' and is_active and allow_posting;
 select id into v_sales_account from public.chart_of_accounts where tenant_id=p_tenant_id and account_code='4400' and is_active and allow_posting;
 select id into v_inventory_account from public.chart_of_accounts where tenant_id=p_tenant_id and account_code='1300' and is_active and allow_posting;
 select id into v_cogs_account from public.chart_of_accounts where tenant_id=p_tenant_id and account_code='6000' and is_active and allow_posting;
 if v_owner_account is null or v_commission_account is null or v_ar_account is null or (v_labor>0 and v_labor_account is null) then
  raise exception 'سرفصل‌های لازم برای ثبت برگشت فروش فعال نیستند';
 end if;

 insert into public.sales_returns(tenant_id,invoice_id,buyer_party_id,return_date,reason,returned_goods_value,labor_deduction,buyer_credit_amount,status,created_by,approved_by,posted_at,idempotency_key)
 values(p_tenant_id,p_invoice_id,v_invoice.buyer_party_id,coalesce(p_return_date,now()),nullif(trim(p_reason),''),0,0,0,'posted',auth.uid(),auth.uid(),now(),v_key)
 returning id into v_return_id;

 for v_line in select value from jsonb_array_elements(p_lines) loop
  v_allocation_id:=nullif(v_line->>'source_allocation_id','')::uuid;
  v_weight:=round(coalesce((v_line->>'weight_kg')::numeric,0),3);
  v_units:=round(coalesce((v_line->>'quantity')::numeric,0),3);
  v_destination:=coalesce(v_line->>'stock_destination','source');
  if v_allocation_id is null or v_weight<=0 or v_units<0 or v_destination not in ('source','damaged') then
   raise exception 'تخصیص فروش، وزن، تعداد یا مقصد کالای برگشتی معتبر نیست';
  end if;
  select * into v_alloc from public.sales_line_allocations
  where id=v_allocation_id and tenant_id=p_tenant_id
    and invoice_line_id in (select id from public.sales_invoice_lines where invoice_id=p_invoice_id and tenant_id=p_tenant_id)
  for update;
  if not found or v_alloc.allocated_weight_kg<=0 then raise exception 'تخصیص مربوط به فاکتور معتبر نیست'; end if;

  select coalesce(sum(srl.weight_kg),0),coalesce(sum(srl.quantity),0),coalesce(sum(srl.amount),0)
  into v_previous_weight,v_previous_units,v_previous_amount
  from public.sales_return_lines srl join public.sales_returns sr on sr.id=srl.return_id and sr.tenant_id=srl.tenant_id
  where srl.source_allocation_id=v_allocation_id and srl.tenant_id=p_tenant_id and sr.status='posted';
  v_remaining_weight:=v_alloc.allocated_weight_kg-v_previous_weight;
  v_remaining_units:=v_alloc.allocated_units-v_previous_units;
  v_remaining_amount:=v_alloc.allocated_amount-v_previous_amount;
  if v_weight>v_remaining_weight or v_units>v_remaining_units then raise exception 'مقدار برگشتی از مقدار فروش‌رفته بیشتر است'; end if;
  if v_weight=v_remaining_weight then v_amount:=v_remaining_amount;
  else v_amount:=round(v_alloc.allocated_amount*v_weight/v_alloc.allocated_weight_kg,2); end if;
  if v_amount<=0 or v_amount>v_remaining_amount then raise exception 'مبلغ برگشت معتبر نیست'; end if;

  if v_alloc.source_type='consignment' and v_alloc.consignment_item_id is not null then
   select * into v_item from public.consignment_items where id=v_alloc.consignment_item_id and tenant_id=p_tenant_id for update;
   if not found then raise exception 'قلم بارنامه اصلی پیدا نشد'; end if;
   select cs.commission_percent_rate,cs.commission_per_kg,cs.commission_per_unit,cs.weight_kg,cs.units,
     cs.gross_amount,cs.discount_amount,c.owner_party_id,c.id consignment_id into v_sale
   from public.sales_invoice_lines sil
   join public.consignment_sales cs on cs.invoice_id=sil.invoice_id and cs.invoice_line_no=sil.line_no
     and cs.tenant_id=sil.tenant_id and cs.consignment_item_id=v_item.id
   join public.consignments c on c.id=cs.consignment_id and c.tenant_id=cs.tenant_id
   where sil.id=v_alloc.invoice_line_id and sil.invoice_id=p_invoice_id and sil.tenant_id=p_tenant_id and cs.status='posted'
   limit 1;
   if not found then raise exception 'سند فروش اصلی برای تخصیص برگشتی پیدا نشد'; end if;
   if coalesce(v_sale.commission_percent_rate,0)>0 then v_commission:=round(v_amount*v_sale.commission_percent_rate/100,2);
   else v_commission:=round(v_weight*v_sale.commission_per_kg+v_units*v_sale.commission_per_unit,2); end if;
   if v_commission<0 or v_commission>v_amount then raise exception 'حق‌العمل برگشتی معتبر نیست'; end if;
   v_owner_share:=v_amount-v_commission;
   if v_owner_share>0 then v_lines_json:=v_lines_json||jsonb_build_array(jsonb_build_object('account_id',v_owner_account,'debit',v_owner_share,'credit',0,'party_id',v_sale.owner_party_id,'consignment_id',v_sale.consignment_id,'memo','برگشت سهم صاحب بار')); end if;
   if v_commission>0 then v_lines_json:=v_lines_json||jsonb_build_array(jsonb_build_object('account_id',v_commission_account,'debit',v_commission,'credit',0,'consignment_id',v_sale.consignment_id,'memo','اصلاح درآمد حق‌العمل بابت برگشت')); end if;
   if v_destination='source' then
    update public.consignment_items set remaining_weight_kg=remaining_weight_kg+v_weight,remaining_units=remaining_units+v_units,updated_at=now()
    where id=v_item.id and tenant_id=p_tenant_id;
    update public.consignments c set remaining_weight_kg=(select coalesce(sum(ci.remaining_weight_kg),0) from public.consignment_items ci where ci.consignment_id=c.id and ci.tenant_id=c.tenant_id),updated_at=now()
    where c.id=v_sale.consignment_id and c.tenant_id=p_tenant_id;
   end if;
  elsif v_alloc.source_type='own_purchase' and v_alloc.own_purchase_id is not null then
   select * into v_purchase from public.own_purchases where id=v_alloc.own_purchase_id and tenant_id=p_tenant_id for update;
   if not found then raise exception 'محموله خرید مستقیم اصلی پیدا نشد'; end if;
   if v_sales_account is null or (v_destination='source' and (v_inventory_account is null or v_cogs_account is null)) then
    raise exception 'سرفصل‌های فروش ملکی، موجودی یا بهای تمام‌شده فعال نیستند';
   end if;
   v_lines_json:=v_lines_json||jsonb_build_array(jsonb_build_object('account_id',v_sales_account,'debit',v_amount,'credit',0,'memo','اصلاح درآمد فروش کالای ملکی بابت برگشت'));
   if v_destination='source' then
    v_cogs:=round(v_weight*v_purchase.total_cost/nullif(v_purchase.weight_kg,0),2);
    v_lines_json:=v_lines_json||jsonb_build_array(
      jsonb_build_object('account_id',v_inventory_account,'debit',v_cogs,'credit',0,'memo','بازگشت موجودی کالای ملکی'),
      jsonb_build_object('account_id',v_cogs_account,'debit',0,'credit',v_cogs,'memo','اصلاح بهای تمام‌شده کالای برگشتی')
    );
    v_new_remaining:=round(v_purchase.remaining_weight_kg+v_weight,3);
    update public.own_purchases set remaining_weight_kg=v_new_remaining,
      status=case when status='closed' then 'closed' when v_new_remaining>=weight_kg then 'in_stock' else 'partially_sold' end
    where id=v_purchase.id and tenant_id=p_tenant_id;
   end if;
  else
   raise exception 'نوع تخصیص موجودی برای برگشت پشتیبانی نمی‌شود';
  end if;

  insert into public.sales_return_lines(tenant_id,return_id,invoice_line_id,source_allocation_id,quantity,weight_kg,amount,stock_destination,notes)
  values(p_tenant_id,v_return_id,v_alloc.invoice_line_id,v_allocation_id,v_units,v_weight,v_amount,v_destination,nullif(trim(v_line->>'notes'),''));
  v_total:=v_total+v_amount;
 end loop;

 if v_labor>v_total then raise exception 'کسر کارگری نمی‌تواند از ارزش کالای برگشتی بیشتر باشد'; end if;
 v_credit:=v_total-v_labor;
 if v_credit>0 then v_lines_json:=v_lines_json||jsonb_build_array(jsonb_build_object('account_id',v_ar_account,'debit',0,'credit',v_credit,'party_id',v_invoice.buyer_party_id,'memo','اعتبار خریدار بابت برگشت فاکتور')); end if;
 if v_labor>0 then v_lines_json:=v_lines_json||jsonb_build_array(jsonb_build_object('account_id',v_labor_account,'debit',0,'credit',v_labor,'party_id',v_invoice.buyer_party_id,'memo','کارگری کسرشده از برگشت')); end if;
 update public.sales_returns set returned_goods_value=v_total,labor_deduction=v_labor,buyer_credit_amount=v_credit where id=v_return_id and tenant_id=p_tenant_id;
 update public.sales_invoices set balance_amount=greatest(0,balance_amount-v_credit),
  payment_status=case when greatest(0,balance_amount-v_credit)=0 then 'paid' when amount_paid>0 then 'partial' else 'unpaid' end,
  version_no=version_no+1 where id=p_invoice_id and tenant_id=p_tenant_id;
 perform public.post_balanced_journal_entry(p_tenant_id,coalesce(p_return_date::date,current_date),
  'برگشت از فاکتور فروش شماره '||v_invoice.invoice_no::text,v_lines_json,'sales_return',v_return_id,null,
  case when v_key is null then null else 'sales-return:'||v_key end);
 return v_return_id;
end;
$$;
