create or replace function public.record_consignment_sale(
  p_tenant_id uuid,
  p_consignment_id uuid,
  p_consignment_item_id uuid,
  p_buyer_party_id uuid,
  p_weight_kg numeric,
  p_units numeric,
  p_unit_price numeric,
  p_sold_at timestamptz,
  p_notes text
)
returns uuid
language plpgsql
security invoker
set search_path = public, private, pg_temp
as $function$
declare
  v_id uuid;
  v_product uuid;
  v_weight numeric(14,3);
  v_units numeric(14,3);
  v_price numeric(18,2);
begin
  if auth.uid() is null
     or not private.is_tenant_member(p_tenant_id)
     or not exists (
       select 1 from public.staff_profiles sp
       where sp.user_id = auth.uid()
         and sp.tenant_id = p_tenant_id
         and sp.is_active = true
     )
     or not private.has_tenant_permission(p_tenant_id, 'consignment_sales', 'create') then
    raise exception 'دسترسی مجاز نیست';
  end if;

  if p_weight_kg is null or p_weight_kg <= 0
     or p_units is null or p_units < 0
     or p_unit_price is null or p_unit_price <= 0 then
    raise exception 'وزن فروش و نرخ هر کیلو باید بیشتر از صفر و تعداد نمی‌تواند منفی باشد';
  end if;

  if not exists (
    select 1 from public.consignments c
    where c.id = p_consignment_id
      and c.tenant_id = p_tenant_id
      and c.status not in ('closed', 'cancelled')
  ) then
    raise exception 'بارنامه باز و معتبر پیدا نشد';
  end if;

  select ci.product_id into v_product
  from public.consignment_items ci
  where ci.id = p_consignment_item_id
    and ci.consignment_id = p_consignment_id
    and ci.tenant_id = p_tenant_id;
  if v_product is null then raise exception 'قلم کالا متعلق به این بارنامه نیست'; end if;

  if p_buyer_party_id is not null and not exists (
    select 1 from public.parties p
    where p.id = p_buyer_party_id and p.tenant_id = p_tenant_id and p.is_active = true
  ) then raise exception 'خریدار معتبر نیست'; end if;

  v_weight := round(p_weight_kg, 3);
  v_units := p_units;
  v_price := round(p_unit_price, 2);

  insert into public.consignment_sales (
    tenant_id, consignment_id, consignment_item_id,
    buyer_party_id, sold_at, weight_kg, units, unit_price,
    gross_amount, status, notes, created_by
  ) values (
    p_tenant_id, p_consignment_id, p_consignment_item_id,
    p_buyer_party_id, coalesce(p_sold_at, now()), v_weight,
    v_units, v_price, v_weight * v_price, 'posted',
    nullif(trim(p_notes), ''), auth.uid()
  ) returning id into v_id;

  return v_id;
end;
$function$;

revoke all on function public.record_consignment_sale(uuid,uuid,uuid,uuid,numeric,numeric,numeric,timestamptz,text) from public;
grant execute on function public.record_consignment_sale(uuid,uuid,uuid,uuid,numeric,numeric,numeric,timestamptz,text) to authenticated;

create or replace function public.create_sales_invoice_with_lines(
  p_buyer_party_id uuid,
  p_invoice_at timestamptz,
  p_notes text,
  p_lines jsonb,
  p_source_channel text default 'internal',
  p_external_order_ref text default null
)
returns uuid
language plpgsql
security invoker
set search_path = public, private, pg_temp
as $function$
declare
  v_tenant_id uuid;
  v_invoice_id uuid;
  v_line jsonb;
  v_item public.consignment_items%rowtype;
  v_line_id uuid;
  v_line_no integer := 0;
  v_weight numeric(14,3);
  v_units numeric(14,3);
  v_price numeric(18,2);
  v_discount numeric(18,2);
  v_amount numeric(18,2);
  v_total numeric(18,2) := 0;
  v_sold_at timestamptz;
  v_invoice_at timestamptz := coalesce(p_invoice_at, now());
begin
  if auth.uid() is null then
    raise exception 'احراز هویت الزامی است';
  end if;

  if p_buyer_party_id is null
     or jsonb_typeof(p_lines) <> 'array'
     or jsonb_array_length(p_lines) = 0 then
    raise exception 'خریدار و حداقل یک قلم فروش الزامی است';
  end if;

  select p.tenant_id into v_tenant_id
  from public.parties p
  where p.id = p_buyer_party_id and p.is_active = true;

  if v_tenant_id is null
     or not private.is_tenant_member(v_tenant_id)
     or not exists (
       select 1 from public.staff_profiles sp
       where sp.user_id = auth.uid()
         and sp.tenant_id = v_tenant_id
         and sp.is_active = true
     )
     or not private.has_tenant_permission(v_tenant_id, 'sales_invoices', 'create') then
    raise exception 'دسترسی مجاز نیست';
  end if;

  if coalesce(p_source_channel, 'internal') not in ('internal','terrabar_site','other') then
    raise exception 'کانال ثبت فاکتور معتبر نیست';
  end if;

  insert into public.sales_invoices (
    tenant_id, buyer_party_id, invoice_at, status, notes,
    created_by, source_channel, external_order_ref, invoice_kind,
    subtotal_amount, labor_amount, amount_paid, balance_amount, payment_status
  ) values (
    v_tenant_id, p_buyer_party_id, v_invoice_at, 'posted', nullif(trim(p_notes), ''),
    auth.uid(), coalesce(p_source_channel, 'internal'), p_external_order_ref,
    'credit', 0, 0, 0, 0, 'unpaid'
  ) returning id into v_invoice_id;

  for v_line in select value from jsonb_array_elements(p_lines)
  loop
    v_line_no := v_line_no + 1;
    v_weight := round(coalesce((v_line->>'weight_kg')::numeric, 0), 3);
    v_units := round(coalesce((v_line->>'units')::numeric, 0), 3);
    v_price := round(coalesce((v_line->>'unit_price')::numeric, 0), 2);
    v_discount := round(coalesce((v_line->>'discount_amount')::numeric, 0), 2);
    v_sold_at := coalesce((v_line->>'sold_at')::timestamptz, v_invoice_at);

    if v_weight < 0 or v_units < 0 or v_price <= 0 or (v_weight = 0 and v_units = 0) then
      raise exception 'مقدار و نرخ قلم فاکتور معتبر نیست';
    end if;

    select * into v_item
    from public.consignment_items ci
    where ci.id = (v_line->>'consignment_item_id')::uuid
      and ci.tenant_id = v_tenant_id
    for update;

    if not found then
      raise exception 'قلم بارنامه معتبر نیست یا متعلق به این حجره نیست';
    end if;

    if v_weight > v_item.remaining_weight_kg or v_units > v_item.remaining_units then
      raise exception 'موجودی قلم بارنامه کافی نیست';
    end if;

    v_amount := case when v_weight > 0 then round(v_weight * v_price, 2)
                     else round(v_units * v_price, 2) end;
    if v_discount < 0 or v_discount > v_amount then
      raise exception 'تخفیف قلم معتبر نیست';
    end if;
    v_amount := v_amount - v_discount;

    insert into public.sales_invoice_lines (
      tenant_id, invoice_id, line_no, product_id, description,
      package_count, tare_per_package_kg, gross_weight_kg, net_weight_kg,
      units, unit_price, pricing_basis, line_total
    ) values (
      v_tenant_id, v_invoice_id, v_line_no, v_item.product_id,
      nullif(trim(v_line->>'description'), ''),
      coalesce((v_line->>'package_count')::numeric, 0),
      coalesce((v_line->>'tare_per_package_kg')::numeric, 0),
      coalesce((v_line->>'gross_weight_kg')::numeric, v_weight),
      v_weight, v_units, v_price,
      case when v_weight > 0 then 'kg' else 'unit' end,
      v_amount
    ) returning id into v_line_id;

    insert into public.sales_line_allocations (
      tenant_id, invoice_line_id, source_type, consignment_item_id,
      allocated_weight_kg, allocated_units, allocated_amount
    ) values (
      v_tenant_id, v_line_id, 'consignment', v_item.id,
      v_weight, v_units, v_amount
    );

    insert into public.consignment_sales (
      tenant_id, consignment_id, consignment_item_id,
      buyer_party_id, sold_at, weight_kg, units, unit_price,
      gross_amount, discount_amount, status, notes, created_by,
      invoice_id, invoice_line_no, use_consignment_commission
    ) values (
      v_tenant_id, v_item.consignment_id, v_item.id,
      p_buyer_party_id, v_sold_at, v_weight, v_units, v_price,
      case when v_weight > 0 then round(v_weight * v_price, 2)
           else round(v_units * v_price, 2) end,
      v_discount, 'posted', nullif(trim(v_line->>'notes'), ''),
      auth.uid(), v_invoice_id, v_line_no, true
    );

    v_total := v_total + v_amount;
  end loop;

  update public.sales_invoices
  set subtotal_amount = v_total,
      balance_amount = v_total,
      payment_status = 'unpaid',
      version_no = version_no + 1
  where id = v_invoice_id and tenant_id = v_tenant_id;

  return v_invoice_id;
end;
$function$;

revoke all on function public.create_sales_invoice_with_lines(uuid,timestamptz,text,jsonb,text,text) from public;
grant execute on function public.create_sales_invoice_with_lines(uuid,timestamptz,text,jsonb,text,text) to authenticated;