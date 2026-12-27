alter table public.own_purchases
  add column if not exists remaining_units numeric(14,3) not null default 0;

update public.own_purchases op
set remaining_units = greatest(0, op.units - coalesce((
  select sum(sla.allocated_units)
  from public.sales_line_allocations sla
  where sla.tenant_id=op.tenant_id
    and sla.own_purchase_id=op.id
    and sla.source_type='own_purchase'
),0));

do $$
declare
  v_def text;
  v_next text;
begin
  v_def:=pg_get_functiondef('public.record_own_purchase(uuid,uuid,uuid,text,timestamptz,numeric,numeric,numeric,numeric,text,text)'::regprocedure);
  v_next:=replace(v_def,
    'weight_kg,units,unit_cost,additional_costs,remaining_weight_kg,status,notes,created_by,idempotency_key',
    'weight_kg,units,unit_cost,additional_costs,remaining_weight_kg,remaining_units,status,notes,created_by,idempotency_key');
  v_next:=replace(v_next,
    'round(p_weight_kg,3),round(coalesce(p_units,0),3),round(p_unit_cost,2),round(coalesce(p_additional_costs,0),2),round(p_weight_kg,3),''in_stock''',
    'round(p_weight_kg,3),round(coalesce(p_units,0),3),round(p_unit_cost,2),round(coalesce(p_additional_costs,0),2),round(p_weight_kg,3),round(coalesce(p_units,0),3),''in_stock''');
  if v_next=v_def then raise exception 'record_own_purchase unit inventory patch did not match'; end if;
  execute v_next;

  v_def:=pg_get_functiondef('public.create_sales_invoice_with_lines(uuid,timestamptz,text,jsonb,text,text)'::regprocedure);
  v_next:=replace(v_def,'v_remaining numeric(14,3);','v_remaining numeric(14,3); v_remaining_units numeric(14,3);');
  v_next:=replace(v_next,
    'if v_weight>v_purchase.remaining_weight_kg then raise exception ''موجودی ملکی برای این مقدار فروش کافی نیست''; end if;',
    'if v_weight>v_purchase.remaining_weight_kg then raise exception ''موجودی ملکی برای این مقدار فروش کافی نیست''; end if;'||chr(10)||'      if v_units>v_purchase.remaining_units then raise exception ''موجودی تعدادی کالای ملکی کافی نیست''; end if;');
  v_next:=replace(v_next,
    'v_remaining:=round(v_purchase.remaining_weight_kg-v_weight,3);',
    'v_remaining:=round(v_purchase.remaining_weight_kg-v_weight,3);'||chr(10)||'      v_remaining_units:=round(v_purchase.remaining_units-v_units,3);');
  v_next:=replace(v_next,
    'set remaining_weight_kg=v_remaining,',
    'set remaining_weight_kg=v_remaining,remaining_units=v_remaining_units,');
  v_next:=replace(v_next,
    'when v_remaining<=0 then ''sold_out''',
    'when v_remaining<=0 and v_remaining_units<=0 then ''sold_out''');
  if v_next=v_def or position('v_remaining_units' in v_next)=0 then raise exception 'create_sales_invoice_with_lines unit inventory patch did not match'; end if;
  execute v_next;
end;
$$;