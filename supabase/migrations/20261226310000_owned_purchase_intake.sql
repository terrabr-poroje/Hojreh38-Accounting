alter table public.own_purchases
  add column if not exists idempotency_key text;

create unique index if not exists uq_own_purchases_tenant_idempotency
  on public.own_purchases(tenant_id,idempotency_key)
  where idempotency_key is not null;

create or replace function public.record_own_purchase(
  p_tenant_id uuid,
  p_supplier_party_id uuid,
  p_product_id uuid,
  p_origin text,
  p_purchased_at timestamptz,
  p_weight_kg numeric,
  p_units numeric,
  p_unit_cost numeric,
  p_additional_costs numeric,
  p_notes text,
  p_idempotency_key text
) returns uuid
language plpgsql
security definer
set search_path = public, private, pg_temp
as $$
declare
  v_id uuid;
  v_purchase_no bigint;
  v_total numeric(18,2);
  v_inventory_account uuid;
  v_payable_account uuid;
  v_key text := nullif(trim(p_idempotency_key),'');
begin
  if auth.uid() is null
     or not private.is_tenant_member(p_tenant_id)
     or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
     or not private.has_tenant_permission(p_tenant_id,'own_purchases','create')
     or not private.has_tenant_permission(p_tenant_id,'journal_entries','create') then
    raise exception 'دسترسی ثبت خرید مستقیم مجاز نیست';
  end if;

  if p_product_id is null or p_weight_kg is null or p_weight_kg<=0
     or coalesce(p_units,0)<0 or p_unit_cost is null or p_unit_cost<=0
     or coalesce(p_additional_costs,0)<0 then
    raise exception 'کالا، وزن، نرخ خرید و هزینه‌های اضافی معتبر نیستند';
  end if;
  if p_supplier_party_id is not null and not exists(
    select 1 from public.parties p
    where p.id=p_supplier_party_id and p.tenant_id=p_tenant_id and p.is_active
  ) then raise exception 'تأمین‌کننده معتبر نیست'; end if;
  if not exists(select 1 from public.products p where p.id=p_product_id and p.tenant_id=p_tenant_id and p.is_active) then
    raise exception 'کالای انتخاب‌شده معتبر نیست';
  end if;

  if v_key is not null then
    perform pg_advisory_xact_lock(hashtextextended(p_tenant_id::text||':own-purchase:'||v_key,0));
    select id into v_id from public.own_purchases where tenant_id=p_tenant_id and idempotency_key=v_key;
    if v_id is not null then return v_id; end if;
  end if;

  perform pg_advisory_xact_lock(hashtextextended('own-purchase-number-sequence',0));
  select coalesce(max(purchase_no),0)+1 into v_purchase_no from public.own_purchases;
  v_total := round(p_weight_kg*p_unit_cost + coalesce(p_additional_costs,0),2);
  select id into v_inventory_account from public.chart_of_accounts
    where tenant_id=p_tenant_id and account_code='1300' and is_active and allow_posting;
  select id into v_payable_account from public.chart_of_accounts
    where tenant_id=p_tenant_id and account_code='2300' and is_active and allow_posting;
  if v_inventory_account is null or v_payable_account is null then
    raise exception 'سرفصل موجودی کالای خریداری‌شده یا بدهی به اشخاص فعال نیست';
  end if;

  insert into public.own_purchases(
    tenant_id,purchase_no,supplier_party_id,product_id,origin,purchased_at,
    weight_kg,units,unit_cost,additional_costs,total_cost,remaining_weight_kg,
    status,notes,created_by,idempotency_key
  ) values (
    p_tenant_id,v_purchase_no,p_supplier_party_id,p_product_id,
    nullif(trim(p_origin),''),coalesce(p_purchased_at,now()),
    round(p_weight_kg,3),round(coalesce(p_units,0),3),round(p_unit_cost,2),
    round(coalesce(p_additional_costs,0),2),v_total,round(p_weight_kg,3),
    'in_stock',nullif(trim(p_notes),''),auth.uid(),v_key
  ) returning id into v_id;

  perform public.post_balanced_journal_entry(
    p_tenant_id,coalesce(p_purchased_at::date,current_date),
    'ثبت خرید مستقیم شماره '||v_purchase_no,
    jsonb_build_array(
      jsonb_build_object('account_id',v_inventory_account,'debit',v_total,'credit',0,'memo','افزایش موجودی کالای خریداری‌شده'),
      jsonb_build_object('account_id',v_payable_account,'debit',0,'credit',v_total,'party_id',p_supplier_party_id,'memo','بدهی بابت خرید مستقیم')
    ),
    'own_purchase',v_id,null,
    case when v_key is null then null else 'own-purchase:'||v_key end
  );
  return v_id;
end;
$$;

revoke all on function public.record_own_purchase(uuid,uuid,uuid,text,timestamptz,numeric,numeric,numeric,numeric,text,text) from public, anon;
grant execute on function public.record_own_purchase(uuid,uuid,uuid,text,timestamptz,numeric,numeric,numeric,numeric,text,text) to authenticated;
