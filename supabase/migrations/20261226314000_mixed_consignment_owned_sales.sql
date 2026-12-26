insert into public.chart_of_accounts(
  tenant_id,account_code,account_name,parent_id,account_class,normal_balance,
  allow_posting,is_system,is_active
)
select t.id,'4400','درآمد فروش کالای ملکی',parent.id,'revenue','credit',true,true,true
from public.tenants t
join public.chart_of_accounts parent on parent.tenant_id=t.id and parent.account_code='4000'
on conflict (tenant_id,account_code) do nothing;

create or replace function public.create_sales_invoice_with_lines(
  p_buyer_party_id uuid,p_invoice_at timestamptz,p_notes text,p_lines jsonb,
  p_source_channel text default 'internal',p_external_order_ref text default null
) returns uuid language plpgsql
set search_path = public, private, pg_temp
as $$
declare
  v_tenant_id uuid; v_invoice_id uuid; v_line jsonb; v_source text;
  v_item public.consignment_items%rowtype; v_purchase public.own_purchases%rowtype;
  v_line_id uuid; v_line_no integer:=0; v_weight numeric(14,3); v_units numeric(14,3);
  v_price numeric(18,2); v_discount numeric(18,2); v_amount numeric(18,2);
  v_total numeric(18,2):=0; v_sold_at timestamptz; v_invoice_at timestamptz:=coalesce(p_invoice_at,now());
  v_remaining numeric(14,3);
begin
  if auth.uid() is null or p_buyer_party_id is null or jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then
    raise exception 'خریدار و حداقل یک قلم فروش الزامی است';
  end if;
  select p.tenant_id into v_tenant_id from public.parties p where p.id=p_buyer_party_id and p.is_active;
  if v_tenant_id is null or not private.is_tenant_member(v_tenant_id)
     or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=v_tenant_id and sp.is_active)
     or not private.has_tenant_permission(v_tenant_id,'sales_invoices','create') then
    raise exception 'دسترسی مجاز نیست';
  end if;
  if coalesce(p_source_channel,'internal') not in ('internal','terrabar_site','other') then raise exception 'کانال ثبت فاکتور معتبر نیست'; end if;

  insert into public.sales_invoices(
    tenant_id,buyer_party_id,invoice_at,status,notes,created_by,source_channel,
    external_order_ref,invoice_kind,subtotal_amount,labor_amount,amount_paid,balance_amount,payment_status
  ) values(v_tenant_id,p_buyer_party_id,v_invoice_at,'posted',nullif(trim(p_notes),''),auth.uid(),
    coalesce(p_source_channel,'internal'),p_external_order_ref,'credit',0,0,0,0,'unpaid')
  returning id into v_invoice_id;

  for v_line in select value from jsonb_array_elements(p_lines)
  loop
    v_line_no:=v_line_no+1;
    v_source:=coalesce(nullif(v_line->>'source_type',''),'consignment');
    v_weight:=round(coalesce((v_line->>'weight_kg')::numeric,0),3);
    v_units:=round(coalesce((v_line->>'units')::numeric,0),3);
    v_price:=round(coalesce((v_line->>'unit_price')::numeric,0),2);
    v_discount:=round(coalesce((v_line->>'discount_amount')::numeric,0),2);
    v_sold_at:=coalesce((v_line->>'sold_at')::timestamptz,v_invoice_at);
    if v_weight<=0 or v_units<0 or v_price<=0 then raise exception 'وزن و نرخ هر کیلو باید بیشتر از صفر و تعداد نمی‌تواند منفی باشد'; end if;

    if v_source='consignment' then
      select * into v_item from public.consignment_items ci
      where ci.id=(v_line->>'consignment_item_id')::uuid and ci.tenant_id=v_tenant_id for update;
      if not found then raise exception 'قلم بارنامه معتبر نیست یا متعلق به این حجره نیست'; end if;
      if v_weight>v_item.remaining_weight_kg or v_units>v_item.remaining_units then raise exception 'موجودی قلم بارنامه کافی نیست'; end if;
    elsif v_source='own_purchase' then
      select * into v_purchase from public.own_purchases op
      where op.id=(v_line->>'own_purchase_id')::uuid and op.tenant_id=v_tenant_id for update;
      if not found or v_purchase.status not in ('in_stock','partially_sold') then raise exception 'موجودی ملکی معتبر یا باز پیدا نشد'; end if;
      if v_weight>v_purchase.remaining_weight_kg then raise exception 'موجودی ملکی برای این مقدار فروش کافی نیست'; end if;
    else
      raise exception 'منبع موجودی قلم فاکتور معتبر نیست';
    end if;

    v_amount:=round(v_weight*v_price,2);
    if v_discount<0 or v_discount>v_amount then raise exception 'تخفیف قلم معتبر نیست'; end if;
    v_amount:=v_amount-v_discount;

    insert into public.sales_invoice_lines(
      tenant_id,invoice_id,line_no,product_id,description,package_count,tare_per_package_kg,
      gross_weight_kg,net_weight_kg,units,unit_price,pricing_basis
    ) values(
      v_tenant_id,v_invoice_id,v_line_no,
      case when v_source='consignment' then v_item.product_id else v_purchase.product_id end,
      nullif(trim(v_line->>'description'),''),coalesce((v_line->>'package_count')::numeric,0),
      coalesce((v_line->>'tare_per_package_kg')::numeric,0),
      coalesce((v_line->>'gross_weight_kg')::numeric,v_weight),v_weight,v_units,v_price,'kg'
    ) returning id into v_line_id;

    insert into public.sales_line_allocations(
      tenant_id,invoice_line_id,source_type,consignment_item_id,own_purchase_id,
      allocated_weight_kg,allocated_units,allocated_amount
    ) values(
      v_tenant_id,v_line_id,v_source,
      case when v_source='consignment' then v_item.id else null end,
      case when v_source='own_purchase' then v_purchase.id else null end,
      v_weight,v_units,v_amount
    );

    if v_source='consignment' then
      insert into public.consignment_sales(
        tenant_id,consignment_id,consignment_item_id,buyer_party_id,sold_at,weight_kg,units,
        unit_price,discount_amount,status,notes,created_by,invoice_id,invoice_line_no,use_consignment_commission
      ) values(
        v_tenant_id,v_item.consignment_id,v_item.id,p_buyer_party_id,v_sold_at,v_weight,v_units,
        v_price,v_discount,'posted',nullif(trim(v_line->>'notes'),''),auth.uid(),v_invoice_id,v_line_no,true
      );
    else
      v_remaining:=round(v_purchase.remaining_weight_kg-v_weight,3);
      update public.own_purchases set remaining_weight_kg=v_remaining,
        status=case when v_remaining<=0 then 'sold_out' else 'partially_sold' end
      where id=v_purchase.id and tenant_id=v_tenant_id;
    end if;
    v_total:=v_total+v_amount;
  end loop;

  update public.sales_invoices set subtotal_amount=v_total,balance_amount=v_total,
    payment_status='unpaid',version_no=version_no+1
  where id=v_invoice_id and tenant_id=v_tenant_id;
  return v_invoice_id;
end;
$$;

create or replace function public.issue_consignment_sales_invoice(
  p_buyer_party_id uuid,p_invoice_at timestamptz,p_notes text,p_lines jsonb,
  p_invoice_kind text default 'credit',p_labor_amount numeric default 0,
  p_initial_receipts jsonb default '[]'::jsonb,p_idempotency_key text default null,
  p_source_channel text default 'internal',p_external_order_ref text default null
) returns uuid language plpgsql
set search_path = public, private, pg_temp
as $$
declare
  v_tenant_id uuid; v_invoice_id uuid; v_key text:=nullif(trim(p_idempotency_key),'');
  v_labor numeric(18,2):=round(coalesce(p_labor_amount,0),2);
  v_subtotal numeric(18,2); v_receipt_total numeric(18,2):=0;
  v_receipt jsonb; v_allocations jsonb:='[]'::jsonb; v_part_no integer:=0;
  v_sale record; v_own record; v_line_net numeric(18,2); v_commission numeric(18,2);
  v_owner_payable numeric(18,2); v_cogs numeric(18,2);
  v_ar_account uuid; v_owner_account uuid; v_commission_account uuid; v_labor_account uuid;
  v_sales_account uuid; v_inventory_account uuid; v_cogs_account uuid;
  v_lines jsonb:='[]'::jsonb; v_receipt_parts jsonb:=coalesce(p_initial_receipts,'[]'::jsonb);
begin
  if auth.uid() is null or p_invoice_kind not in ('cash','credit') or v_labor<0
     or jsonb_typeof(v_receipt_parts)<>'array' then raise exception 'اطلاعات فاکتور معتبر نیست'; end if;
  select p.tenant_id into v_tenant_id from public.parties p where p.id=p_buyer_party_id and p.is_active;
  if v_tenant_id is null or not private.is_tenant_member(v_tenant_id)
     or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=v_tenant_id and sp.is_active)
     or not private.has_tenant_permission(v_tenant_id,'sales_invoices','create')
     or not private.has_tenant_permission(v_tenant_id,'journal_entries','create') then
    raise exception 'دسترسی صدور فاکتور مجاز نیست';
  end if;
  if v_key is not null then
    perform pg_advisory_xact_lock(hashtextextended(v_tenant_id::text||':invoice:'||v_key,0));
    select id into v_invoice_id from public.sales_invoices where tenant_id=v_tenant_id and idempotency_key=v_key;
    if v_invoice_id is not null then return v_invoice_id; end if;
  end if;
  if jsonb_array_length(v_receipt_parts)>0 and not private.has_tenant_permission(v_tenant_id,'financial_vouchers','create') then
    raise exception 'مجوز ثبت دریافت اولیه وجود ندارد';
  end if;

  v_invoice_id:=public.create_sales_invoice_with_lines(
    p_buyer_party_id,p_invoice_at,p_notes,p_lines,p_source_channel,p_external_order_ref
  );
  select subtotal_amount into v_subtotal from public.sales_invoices where id=v_invoice_id and tenant_id=v_tenant_id for update;
  update public.sales_invoices set invoice_kind=p_invoice_kind,labor_amount=v_labor,
    balance_amount=v_subtotal+v_labor,payment_status='unpaid',idempotency_key=v_key,
    version_no=version_no+1 where id=v_invoice_id and tenant_id=v_tenant_id;

  select id into v_ar_account from public.chart_of_accounts where tenant_id=v_tenant_id and account_code='1200' and is_active and allow_posting;
  select id into v_owner_account from public.chart_of_accounts where tenant_id=v_tenant_id and account_code='2100' and is_active and allow_posting;
  select id into v_commission_account from public.chart_of_accounts where tenant_id=v_tenant_id and account_code='4100' and is_active and allow_posting;
  select id into v_labor_account from public.chart_of_accounts where tenant_id=v_tenant_id and account_code='4200' and is_active and allow_posting;
  select id into v_sales_account from public.chart_of_accounts where tenant_id=v_tenant_id and account_code='4400' and is_active and allow_posting;
  select id into v_inventory_account from public.chart_of_accounts where tenant_id=v_tenant_id and account_code='1300' and is_active and allow_posting;
  select id into v_cogs_account from public.chart_of_accounts where tenant_id=v_tenant_id and account_code='6000' and is_active and allow_posting;
  if v_ar_account is null or v_owner_account is null or v_commission_account is null
     or (v_labor>0 and v_labor_account is null) then raise exception 'سرفصل‌های لازم برای ثبت حسابداری فاکتور فعال نیستند'; end if;

  v_lines:=jsonb_build_array(jsonb_build_object('account_id',v_ar_account,'debit',v_subtotal+v_labor,'credit',0,'party_id',p_buyer_party_id,'memo','مطالبه بابت فاکتور فروش'));

  for v_sale in
    select cs.id,cs.consignment_id,cs.consignment_item_id,cs.weight_kg,cs.units,
      cs.gross_amount,cs.discount_amount,cs.commission_percent_rate,cs.commission_per_kg,
      cs.commission_per_unit,c.owner_party_id
    from public.consignment_sales cs join public.consignments c on c.id=cs.consignment_id and c.tenant_id=cs.tenant_id
    where cs.tenant_id=v_tenant_id and cs.invoice_id=v_invoice_id and cs.status='posted'
    order by cs.id
  loop
    v_line_net:=round(v_sale.gross_amount-v_sale.discount_amount,2);
    if v_sale.commission_percent_rate>0 then v_commission:=round(v_line_net*v_sale.commission_percent_rate/100,2);
    else v_commission:=round(v_sale.weight_kg*v_sale.commission_per_kg+v_sale.units*v_sale.commission_per_unit,2); end if;
    if v_commission<0 or v_commission>v_line_net then raise exception 'حق‌العمل محاسبه‌شده برای قلم فروش معتبر نیست'; end if;
    v_owner_payable:=v_line_net-v_commission;
    if v_owner_payable>0 then v_lines:=v_lines||jsonb_build_array(jsonb_build_object(
      'account_id',v_owner_account,'debit',0,'credit',v_owner_payable,'party_id',v_sale.owner_party_id,
      'consignment_id',v_sale.consignment_id,'memo','بستانکاری صاحب بار بابت فروش')); end if;
    if v_commission>0 then v_lines:=v_lines||jsonb_build_array(jsonb_build_object(
      'account_id',v_commission_account,'debit',0,'credit',v_commission,
      'consignment_id',v_sale.consignment_id,'memo','درآمد حق‌العمل فروش')); end if;
  end loop;

  for v_own in
    select sla.allocated_weight_kg,sla.allocated_amount,op.id,op.total_cost,op.weight_kg,op.product_id
    from public.sales_line_allocations sla join public.own_purchases op on op.id=sla.own_purchase_id and op.tenant_id=sla.tenant_id
    where sla.tenant_id=v_tenant_id and sla.source_type='own_purchase'
      and sla.invoice_line_id in (select id from public.sales_invoice_lines where invoice_id=v_invoice_id and tenant_id=v_tenant_id)
    order by sla.id
  loop
    if v_sales_account is null or v_inventory_account is null or v_cogs_account is null then
      raise exception 'سرفصل درآمد فروش ملکی، موجودی یا بهای تمام‌شده فعال نیست';
    end if;
    v_cogs:=round(v_own.allocated_weight_kg*v_own.total_cost/nullif(v_own.weight_kg,0),2);
    v_lines:=v_lines||jsonb_build_array(
      jsonb_build_object('account_id',v_sales_account,'debit',0,'credit',v_own.allocated_amount,'memo','درآمد فروش کالای ملکی'),
      jsonb_build_object('account_id',v_cogs_account,'debit',v_cogs,'credit',0,'memo','بهای تمام‌شده کالای ملکی فروخته‌شده'),
      jsonb_build_object('account_id',v_inventory_account,'debit',0,'credit',v_cogs,'memo','کاهش موجودی کالای ملکی')
    );
  end loop;

  if v_labor>0 then
    v_lines:=v_lines||jsonb_build_array(jsonb_build_object('account_id',v_labor_account,'debit',0,'credit',v_labor,'party_id',p_buyer_party_id,'memo','درآمد کارگری فاکتور'));
  end if;
  perform public.post_balanced_journal_entry(
    v_tenant_id,coalesce(p_invoice_at::date,current_date),'صدور فاکتور فروش شماره '||v_invoice_id::text,
    v_lines,'sales_invoice',v_invoice_id,null,case when v_key is null then null else 'invoice:'||v_key end
  );

  for v_receipt in select value from jsonb_array_elements(v_receipt_parts)
  loop
    v_receipt_total:=v_receipt_total+round(coalesce((v_receipt->>'amount')::numeric,0),2);
    v_part_no:=v_part_no+1;
    v_allocations:=v_allocations||jsonb_build_array(jsonb_build_object('invoice_id',v_invoice_id,'part_no',v_part_no,'amount',round(coalesce((v_receipt->>'amount')::numeric,0),2)));
  end loop;
  if p_invoice_kind='cash' and v_receipt_total<>v_subtotal+v_labor then raise exception 'فاکتور نقدی باید به‌طور کامل با روش‌های دریافت ثبت شود'; end if;
  if v_receipt_total>v_subtotal+v_labor then raise exception 'جمع دریافت اولیه از مبلغ فاکتور بیشتر است'; end if;
  if v_receipt_total>0 then
    perform public.post_sales_invoice_receipt(v_tenant_id,p_buyer_party_id,p_invoice_at,
      'دریافت همزمان با صدور فاکتور',v_receipt_parts,v_allocations,
      case when v_key is null then null else 'invoice-initial:'||v_key end);
  elsif p_invoice_kind='cash' then raise exception 'برای فاکتور نقدی ثبت حداقل یک روش دریافت الزامی است'; end if;
  return v_invoice_id;
end;
$$;
