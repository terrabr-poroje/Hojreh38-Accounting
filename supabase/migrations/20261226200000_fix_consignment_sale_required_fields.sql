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
) returns uuid
language plpgsql
security invoker
set search_path = public, private, pg_temp
as $$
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
     ) then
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

  if v_product is null then
    raise exception 'قلم کالا متعلق به این بارنامه نیست';
  end if;

  if p_buyer_party_id is not null and not exists (
    select 1 from public.parties p
    where p.id = p_buyer_party_id
      and p.tenant_id = p_tenant_id
      and p.is_active = true
  ) then
    raise exception 'خریدار معتبر نیست';
  end if;

  v_weight := round(p_weight_kg, 3);
  v_units := p_units;
  v_price := round(p_unit_price, 2);

  insert into public.consignment_sales (
    sale_no, tenant_id, consignment_id, consignment_item_id,
    buyer_party_id, sold_at, weight_kg, units, unit_price,
    gross_amount, status, notes, created_by
  )
  values (
    nextval('public.consignment_sales_sale_no_seq'),
    p_tenant_id, p_consignment_id, p_consignment_item_id,
    p_buyer_party_id, coalesce(p_sold_at, now()), v_weight,
    v_units, v_price, v_weight * v_price, 'posted',
    nullif(trim(p_notes), ''), auth.uid()
  )
  returning id into v_id;

  return v_id;
end;
$$;

revoke all on function public.record_consignment_sale(uuid,uuid,uuid,uuid,numeric,numeric,numeric,timestamptz,text) from public;
grant execute on function public.record_consignment_sale(uuid,uuid,uuid,uuid,numeric,numeric,numeric,timestamptz,text) to authenticated;
