create or replace function public.create_consignment_with_items(
  p_tenant_id uuid, p_owner_party_id uuid, p_origin text, p_received_at timestamptz,
  p_commission_percent_rate numeric, p_notes text, p_items jsonb
) returns uuid
language plpgsql security invoker
set search_path = public, private, pg_temp
as $$
declare
  v_id uuid; v_item jsonb; v_line integer := 0; v_product uuid;
  v_packages numeric; v_tare numeric; v_gross numeric; v_net numeric; v_units numeric;
  v_total_weight numeric := 0; v_total_units numeric := 0; v_total_tare numeric := 0;
begin
  if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
     or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active=true) then
    raise exception 'دسترسی مجاز نیست';
  end if;
  if p_owner_party_id is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 then
    raise exception 'صاحب بار و حداقل یک قلم کالا الزامی است';
  end if;
  if p_commission_percent_rate<0 or p_commission_percent_rate>100 then
    raise exception 'درصد حق‌العمل باید بین صفر تا صد باشد';
  end if;
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_product:=nullif(v_item->>'product_id','')::uuid;
    v_packages:=coalesce(nullif(v_item->>'package_count','')::numeric,0);
    v_tare:=coalesce(nullif(v_item->>'tare_per_package_kg','')::numeric,0);
    v_gross:=coalesce(nullif(v_item->>'gross_weight_kg','')::numeric,0);
    v_units:=coalesce(nullif(v_item->>'units_received','')::numeric,0);
    v_net:=coalesce(nullif(v_item->>'net_weight_kg','')::numeric,v_gross-(v_packages*v_tare));
    if v_product is null or not exists(select 1 from public.products p where p.id=v_product and p.tenant_id=p_tenant_id and p.is_active) then
      raise exception 'کالای یکی از اقلام معتبر نیست';
    end if;
    if v_packages<0 or v_tare<0 or v_gross<0 or v_units<0 or v_net<0 or v_net>v_gross then
      raise exception 'مقادیر وزن، بسته و تعداد معتبر نیست';
    end if;
    if v_net=0 and v_units=0 then raise exception 'هر قلم باید وزن یا تعداد مثبت داشته باشد'; end if;
    v_total_weight:=v_total_weight+v_net; v_total_units:=v_total_units+v_units; v_total_tare:=v_total_tare+(v_packages*v_tare);
  end loop;
  if v_total_weight<=0 then raise exception 'وزن خالص کل بارنامه باید بیشتر از صفر باشد'; end if;
  insert into public.consignments(tenant_id,owner_party_id,product_id,origin,received_at,initial_weight_kg,remaining_weight_kg,units_received,commission_percent_rate,notes,created_by,tare_total_kg)
  values(p_tenant_id,p_owner_party_id,null,nullif(trim(p_origin),''),coalesce(p_received_at,now()),v_total_weight,v_total_weight,v_total_units,p_commission_percent_rate,nullif(trim(p_notes),''),auth.uid(),v_total_tare)
  returning id into v_id;
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_line:=v_line+1;
    v_packages:=coalesce(nullif(v_item->>'package_count','')::numeric,0);
    v_tare:=coalesce(nullif(v_item->>'tare_per_package_kg','')::numeric,0);
    v_gross:=coalesce(nullif(v_item->>'gross_weight_kg','')::numeric,0);
    v_units:=coalesce(nullif(v_item->>'units_received','')::numeric,0);
    v_net:=coalesce(nullif(v_item->>'net_weight_kg','')::numeric,v_gross-(v_packages*v_tare));
    insert into public.consignment_items(tenant_id,consignment_id,line_no,product_id,item_description,origin,package_type,package_count,tare_per_package_kg,gross_weight_kg,net_weight_kg,remaining_weight_kg,units_received,remaining_units,notes)
    values(p_tenant_id,v_id,v_line,(v_item->>'product_id')::uuid,nullif(trim(v_item->>'item_description'),''),nullif(trim(v_item->>'origin'),''),nullif(trim(v_item->>'package_type'),''),v_packages,v_tare,v_gross,v_net,v_net,v_units,v_units,nullif(trim(v_item->>'notes'),''));
  end loop;
  return v_id;
end;
$$;
revoke all on function public.create_consignment_with_items(uuid,uuid,text,timestamptz,numeric,text,jsonb) from public;
grant execute on function public.create_consignment_with_items(uuid,uuid,text,timestamptz,numeric,text,jsonb) to authenticated;
