-- Issue a consignment sales invoice with a balanced accounting entry and optional split initial receipt.
alter table public.sales_invoices add column if not exists idempotency_key text;
create unique index if not exists uq_sales_invoices_tenant_idempotency
  on public.sales_invoices(tenant_id,idempotency_key) where idempotency_key is not null;

create or replace function public.issue_consignment_sales_invoice(
  p_buyer_party_id uuid,
  p_invoice_at timestamptz,
  p_notes text,
  p_lines jsonb,
  p_invoice_kind text default 'credit',
  p_labor_amount numeric default 0,
  p_initial_receipts jsonb default '[]'::jsonb,
  p_idempotency_key text default null,
  p_source_channel text default 'internal',
  p_external_order_ref text default null
) returns uuid
language plpgsql
security invoker
set search_path = public, private, pg_temp
as $function$
declare
  v_tenant_id uuid;
  v_invoice_id uuid;
  v_key text := nullif(trim(p_idempotency_key),'');
  v_labor numeric(18,2) := round(coalesce(p_labor_amount,0),2);
  v_subtotal numeric(18,2);
  v_total numeric(18,2);
  v_receipt_total numeric(18,2) := 0;
  v_receipt jsonb;
  v_allocations jsonb := '[]'::jsonb;
  v_lines jsonb := '[]'::jsonb;
  v_sale record;
  v_line_net numeric(18,2);
  v_commission numeric(18,2);
  v_owner_payable numeric(18,2);
  v_ar_account uuid;
  v_owner_account uuid;
  v_commission_account uuid;
  v_labor_account uuid;
  v_entry_id uuid;
  v_part_no integer := 0;
begin
  if auth.uid() is null then raise exception 'احراز هویت الزامی است'; end if;
  if p_invoice_kind not in ('cash','credit') then raise exception 'نوع فاکتور معتبر نیست'; end if;
  if v_labor < 0 then raise exception 'مبلغ کارگری نمی‌تواند منفی باشد'; end if;
  if jsonb_typeof(coalesce(p_initial_receipts,'[]'::jsonb)) <> 'array' then
    raise exception 'روش‌های دریافت اولیه معتبر نیست';
  end if;

  select p.tenant_id into v_tenant_id
  from public.parties p
  where p.id=p_buyer_party_id and p.is_active=true;
  if v_tenant_id is null
     or not private.is_tenant_member(v_tenant_id)
     or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=v_tenant_id and sp.is_active=true)
     or not private.has_tenant_permission(v_tenant_id,'sales_invoices','create')
     or not private.has_tenant_permission(v_tenant_id,'journal_entries','create') then
    raise exception 'دسترسی صدور فاکتور مجاز نیست';
  end if;

  if v_key is not null then
    perform pg_advisory_xact_lock(hashtextextended(v_tenant_id::text || ':invoice:' || v_key,0));
    select id into v_invoice_id from public.sales_invoices
    where tenant_id=v_tenant_id and idempotency_key=v_key;
    if v_invoice_id is not null then return v_invoice_id; end if;
  end if;

  if jsonb_array_length(coalesce(p_initial_receipts,'[]'::jsonb)) > 0
     and (not private.has_tenant_permission(v_tenant_id,'financial_vouchers','create')) then
    raise exception 'مجوز ثبت دریافت اولیه وجود ندارد';
  end if;

  v_invoice_id := public.create_sales_invoice_with_lines(
    p_buyer_party_id,p_invoice_at,p_notes,p_lines,p_source_channel,p_external_order_ref
  );

  select subtotal_amount into v_subtotal
  from public.sales_invoices where id=v_invoice_id and tenant_id=v_tenant_id for update;

  update public.sales_invoices
  set invoice_kind=p_invoice_kind,
      labor_amount=v_labor,
      balance_amount=v_subtotal+v_labor,
      payment_status='unpaid',
      idempotency_key=v_key,
      version_no=version_no+1
  where id=v_invoice_id and tenant_id=v_tenant_id;

  select id into v_ar_account from public.chart_of_accounts
  where tenant_id=v_tenant_id and account_code='1200' and is_active and allow_posting;
  select id into v_owner_account from public.chart_of_accounts
  where tenant_id=v_tenant_id and account_code='2100' and is_active and allow_posting;
  select id into v_commission_account from public.chart_of_accounts
  where tenant_id=v_tenant_id and account_code='4100' and is_active and allow_posting;
  select id into v_labor_account from public.chart_of_accounts
  where tenant_id=v_tenant_id and account_code='4200' and is_active and allow_posting;

  if v_ar_account is null or v_owner_account is null or v_commission_account is null
     or (v_labor>0 and v_labor_account is null) then
    raise exception 'سرفصل‌های لازم برای ثبت حسابداری فاکتور فعال نیستند';
  end if;

  v_lines := jsonb_build_array(jsonb_build_object(
    'account_id',v_ar_account,'debit',v_subtotal+v_labor,'credit',0,
    'party_id',p_buyer_party_id,'memo','مطالبه بابت فاکتور فروش'
  ));

  for v_sale in
    select cs.id,cs.consignment_id,cs.consignment_item_id,cs.weight_kg,cs.units,
           cs.gross_amount,cs.discount_amount,cs.commission_percent_rate,
           cs.commission_per_kg,cs.commission_per_unit,c.owner_party_id
    from public.consignment_sales cs
    join public.consignments c on c.id=cs.consignment_id and c.tenant_id=cs.tenant_id
    where cs.tenant_id=v_tenant_id and cs.invoice_id=v_invoice_id and cs.status='posted'
    order by cs.id
  loop
    v_line_net := round(v_sale.gross_amount-v_sale.discount_amount,2);
    if v_sale.commission_percent_rate > 0 then
      v_commission := round(v_line_net*v_sale.commission_percent_rate/100,2);
    else
      v_commission := round(v_sale.weight_kg*v_sale.commission_per_kg + v_sale.units*v_sale.commission_per_unit,2);
    end if;
    if v_commission < 0 or v_commission > v_line_net then
      raise exception 'حق‌العمل محاسبه‌شده برای قلم فروش معتبر نیست';
    end if;
    v_owner_payable := v_line_net-v_commission;
    if v_owner_payable > 0 then
      v_lines := v_lines || jsonb_build_array(jsonb_build_object(
        'account_id',v_owner_account,'debit',0,'credit',v_owner_payable,
        'party_id',v_sale.owner_party_id,'consignment_id',v_sale.consignment_id,
        'memo','بستانکاری صاحب بار بابت فروش'
      ));
    end if;
    if v_commission > 0 then
      v_lines := v_lines || jsonb_build_array(jsonb_build_object(
        'account_id',v_commission_account,'debit',0,'credit',v_commission,
        'consignment_id',v_sale.consignment_id,'memo','درآمد حق‌العمل فروش'
      ));
    end if;
  end loop;

  if v_labor>0 then
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'account_id',v_labor_account,'debit',0,'credit',v_labor,
      'party_id',p_buyer_party_id,'memo','درآمد کارگری فاکتور'
    ));
  end if;

  v_entry_id := public.post_balanced_journal_entry(
    v_tenant_id,coalesce(p_invoice_at::date,current_date),
    'صدور فاکتور فروش شماره '||v_invoice_id::text,
    v_lines,'sales_invoice',v_invoice_id,null,
    case when v_key is null then null else 'invoice:'||v_key end
  );

  for v_receipt in select value from jsonb_array_elements(coalesce(p_initial_receipts,'[]'::jsonb))
  loop
    v_receipt_total := v_receipt_total + round(coalesce((v_receipt->>'amount')::numeric,0),2);
    v_part_no := v_part_no+1;
    v_allocations := v_allocations || jsonb_build_array(jsonb_build_object(
      'invoice_id',v_invoice_id,'part_no',v_part_no,
      'amount',round(coalesce((v_receipt->>'amount')::numeric,0),2)
    ));
  end loop;

  if p_invoice_kind='cash' and v_receipt_total <> v_subtotal+v_labor then
    raise exception 'فاکتور نقدی باید به‌طور کامل با روش‌های دریافت ثبت شود';
  end if;
  if v_receipt_total > v_subtotal+v_labor then
    raise exception 'جمع دریافت اولیه از مبلغ فاکتور بیشتر است';
  end if;

  if v_receipt_total>0 then
    perform public.post_sales_invoice_receipt(
      v_tenant_id,p_buyer_party_id,p_invoice_at,
      'دریافت همزمان با صدور فاکتور',
      p_initial_receipts,v_allocations,
      case when v_key is null then null else 'invoice-initial:'||v_key end
    );
  elsif p_invoice_kind='cash' then
    raise exception 'برای فاکتور نقدی ثبت حداقل یک روش دریافت الزامی است';
  end if;

  return v_invoice_id;
end;
$function$;

revoke all on function public.issue_consignment_sales_invoice(uuid,timestamptz,text,jsonb,text,numeric,jsonb,text,text,text) from public;
grant execute on function public.issue_consignment_sales_invoice(uuid,timestamptz,text,jsonb,text,numeric,jsonb,text,text,text) to authenticated;
