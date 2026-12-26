-- Atomic receipt posting for customer invoices and open customer balances.
alter table public.financial_vouchers
  add column if not exists idempotency_key text;

create unique index if not exists uq_financial_vouchers_tenant_idempotency
  on public.financial_vouchers(tenant_id, idempotency_key)
  where idempotency_key is not null;

create unique index if not exists uq_journal_entries_tenant_idempotency
  on public.journal_entries(tenant_id, idempotency_key)
  where idempotency_key is not null;

create or replace function public.post_sales_invoice_receipt(
  p_tenant_id uuid,
  p_party_id uuid,
  p_voucher_date timestamptz,
  p_description text,
  p_parts jsonb,
  p_allocations jsonb default '[]'::jsonb,
  p_idempotency_key text default null
) returns uuid
language plpgsql
security invoker
set search_path = public, private, pg_temp
as $function$
declare
  v_voucher_id uuid;
  v_part jsonb;
  v_alloc jsonb;
  v_part_id uuid;
  v_part_no integer := 0;
  v_total numeric(20,2) := 0;
  v_alloc_total numeric(20,2) := 0;
  v_amount numeric(20,2);
  v_invoice record;
  v_ar_account_id uuid;
  v_lines jsonb := '[]'::jsonb;
  v_entry_id uuid;
  v_method text;
  v_cash_account_id uuid;
  v_cash_chart_account_id uuid;
  v_key text := nullif(trim(p_idempotency_key), '');
begin
  if auth.uid() is null
     or not private.is_tenant_member(p_tenant_id)
     or not exists (
       select 1 from public.staff_profiles sp
       where sp.user_id = auth.uid()
         and sp.tenant_id = p_tenant_id
         and sp.is_active = true
     )
     or not private.has_tenant_permission(p_tenant_id, 'financial_vouchers', 'create')
     or not private.has_tenant_permission(p_tenant_id, 'journal_entries', 'create') then
    raise exception 'دسترسی ثبت دریافت مجاز نیست';
  end if;

  if p_party_id is null
     or not exists (
       select 1 from public.parties p
       where p.id = p_party_id and p.tenant_id = p_tenant_id and p.is_active
     ) then
    raise exception 'طرف حساب معتبر نیست';
  end if;

  if nullif(trim(p_description), '') is null
     or jsonb_typeof(p_parts) <> 'array'
     or jsonb_array_length(p_parts) = 0
     or jsonb_typeof(coalesce(p_allocations, '[]'::jsonb)) <> 'array' then
    raise exception 'شرح و حداقل یک روش دریافت الزامی است';
  end if;

  if v_key is not null then
    select id into v_voucher_id
    from public.financial_vouchers
    where tenant_id = p_tenant_id and idempotency_key = v_key;
    if v_voucher_id is not null then return v_voucher_id; end if;
  end if;

  for v_part in select value from jsonb_array_elements(p_parts)
  loop
    v_amount := round(coalesce((v_part->>'amount')::numeric, 0), 2);
    v_method := v_part->>'payment_method';
    v_cash_account_id := nullif(v_part->>'cash_account_id', '')::uuid;

    if v_amount <= 0 or v_method not in ('cash','pos','bank_transfer','card_to_card','other')
       or v_cash_account_id is null then
      raise exception 'هر جزء دریافت باید مبلغ مثبت، روش معتبر و حساب صندوق/بانک داشته باشد';
    end if;

    select ca.chart_account_id into v_cash_chart_account_id
    from public.cash_accounts ca
    where ca.id = v_cash_account_id
      and ca.tenant_id = p_tenant_id
      and ca.is_active = true
      and ca.chart_account_id is not null;

    if v_cash_chart_account_id is null then
      raise exception 'حساب دریافت انتخاب‌شده فعال نیست یا به سرفصل حسابداری متصل نشده است';
    end if;

    v_total := v_total + v_amount;
  end loop;

  if v_total <= 0 then raise exception 'جمع دریافت باید بیشتر از صفر باشد'; end if;

  select ca.id into v_ar_account_id
  from public.chart_of_accounts ca
  where ca.tenant_id = p_tenant_id
    and ca.account_code = '1200'
    and ca.is_active = true
    and ca.allow_posting = true;

  if v_ar_account_id is null then
    raise exception 'حساب دریافتنی خریداران در کدینگ فعال نیست';
  end if;

  insert into public.financial_vouchers(
    tenant_id, voucher_type, voucher_date, party_id, description,
    total_amount, status, source_document_type, created_by, posted_by,
    posted_at, idempotency_key
  ) values (
    p_tenant_id, 'receipt', coalesce(p_voucher_date, now()), p_party_id,
    trim(p_description), v_total, 'posted', 'sales_invoice_receipt',
    auth.uid(), auth.uid(), now(), v_key
  ) returning id into v_voucher_id;

  v_part_no := 0;
  for v_part in select value from jsonb_array_elements(p_parts)
  loop
    v_part_no := v_part_no + 1;
    v_amount := round((v_part->>'amount')::numeric, 2);
    v_method := v_part->>'payment_method';
    v_cash_account_id := (v_part->>'cash_account_id')::uuid;

    insert into public.financial_voucher_parts(
      tenant_id, voucher_id, part_no, flow_direction, payment_method,
      cash_account_id, amount, reference_number, notes
    ) values (
      p_tenant_id, v_voucher_id, v_part_no, 'inflow', v_method,
      v_cash_account_id, v_amount,
      nullif(trim(v_part->>'reference_number'), ''),
      nullif(trim(v_part->>'notes'), '')
    ) returning id into v_part_id;

    select ca.chart_account_id into v_cash_chart_account_id
    from public.cash_accounts ca
    where ca.id = v_cash_account_id and ca.tenant_id = p_tenant_id and ca.is_active;

    insert into public.cash_transactions(
      tenant_id, cash_account_id, transaction_type, amount, transaction_at,
      source_type, source_id, description, created_by
    ) values (
      p_tenant_id, v_cash_account_id, 'in', v_amount,
      coalesce(p_voucher_date, now()), 'financial_voucher', v_voucher_id,
      'دریافت از ' || (select p.display_name from public.parties p where p.id = p_party_id),
      auth.uid()
    );

    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'account_id', v_cash_chart_account_id,
      'debit', v_amount, 'credit', 0,
      'party_id', p_party_id, 'cash_account_id', v_cash_account_id,
      'memo', 'دریافت از مشتری'
    ));
  end loop;

  for v_alloc in select value from jsonb_array_elements(coalesce(p_allocations, '[]'::jsonb))
  loop
    v_part_no := (v_alloc->>'part_no')::integer;
    v_amount := round(coalesce((v_alloc->>'amount')::numeric, 0), 2);

    if v_part_no is null or v_amount <= 0 then
      raise exception 'تخصیص دریافت نامعتبر است';
    end if;

    select fvp.id into v_part_id
    from public.financial_voucher_parts fvp
    where fvp.tenant_id = p_tenant_id
      and fvp.voucher_id = v_voucher_id
      and fvp.part_no = v_part_no;

    if v_part_id is null then raise exception 'شماره جزء دریافت پیدا نشد'; end if;

    select si.* into v_invoice
    from public.sales_invoices si
    where si.id = (v_alloc->>'invoice_id')::uuid
      and si.tenant_id = p_tenant_id
      and si.buyer_party_id = p_party_id
      and si.status = 'posted'
    for update;

    if not found then raise exception 'فاکتور ثبت‌شده متعلق به این خریدار پیدا نشد'; end if;

    if v_amount > (
      select greatest(0, si.subtotal_amount + si.labor_amount - coalesce((
        select sum(ira.amount) from public.invoice_receipt_allocations ira
        where ira.tenant_id = p_tenant_id and ira.invoice_id = si.id
      ),0))
      from public.sales_invoices si where si.id = v_invoice.id
    ) then
      raise exception 'مبلغ تخصیص از مانده فاکتور بیشتر است';
    end if;

    if v_amount + coalesce((
      select sum(ira.amount) from public.invoice_receipt_allocations ira
      where ira.tenant_id = p_tenant_id
        and ira.voucher_part_id = v_part_id
    ),0) > (select amount from public.financial_voucher_parts where id = v_part_id) then
      raise exception 'جمع تخصیص‌های این جزء از مبلغ دریافت بیشتر است';
    end if;

    insert into public.invoice_receipt_allocations(
      tenant_id, invoice_id, voucher_part_id, amount, created_by
    ) values (
      p_tenant_id, v_invoice.id, v_part_id, v_amount, auth.uid()
    );

    v_alloc_total := v_alloc_total + v_amount;
  end loop;

  -- Recalculate only invoices touched by this receipt.
  update public.sales_invoices si
  set amount_paid = coalesce((
        select sum(ira.amount) from public.invoice_receipt_allocations ira
        where ira.tenant_id = p_tenant_id and ira.invoice_id = si.id
      ),0),
      balance_amount = greatest(0, si.subtotal_amount + si.labor_amount - coalesce((
        select sum(ira.amount) from public.invoice_receipt_allocations ira
        where ira.tenant_id = p_tenant_id and ira.invoice_id = si.id
      ),0)),
      payment_status = case
        when coalesce((select sum(ira.amount) from public.invoice_receipt_allocations ira
          where ira.tenant_id = p_tenant_id and ira.invoice_id = si.id),0) <= 0 then 'unpaid'
        when coalesce((select sum(ira.amount) from public.invoice_receipt_allocations ira
          where ira.tenant_id = p_tenant_id and ira.invoice_id = si.id),0) >= si.subtotal_amount + si.labor_amount then 'paid'
        else 'partial' end,
      version_no = si.version_no + 1
  where si.id in (
    select distinct (x.value->>'invoice_id')::uuid
    from jsonb_array_elements(coalesce(p_allocations, '[]'::jsonb)) as x(value)
  ) and si.tenant_id = p_tenant_id;

  -- The complete receipt credits customer receivables, including any unallocated party balance.
  v_lines := v_lines || jsonb_build_array(jsonb_build_object(
    'account_id', v_ar_account_id,
    'debit', 0, 'credit', v_total,
    'party_id', p_party_id, 'memo', 'کاهش مطالبات خریدار بابت دریافت'
  ));

  v_entry_id := public.post_balanced_journal_entry(
    p_tenant_id,
    coalesce(p_voucher_date::date, current_date),
    'ثبت دریافت مشتری - سند ' || v_voucher_id::text,
    v_lines,
    'financial_voucher',
    v_voucher_id,
    null,
    case when v_key is null then null else 'receipt:' || v_key end
  );

  return v_voucher_id;
end;
$function$;

revoke all on function public.post_sales_invoice_receipt(uuid,uuid,timestamptz,text,jsonb,jsonb,text) from public;
grant execute on function public.post_sales_invoice_receipt(uuid,uuid,timestamptz,text,jsonb,jsonb,text) to authenticated;
