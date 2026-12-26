create or replace function public.guard_consignment_item_sale()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp
as $$
declare
  v_item public.consignment_items%rowtype;
  v_available_weight numeric(14,3);
  v_available_units numeric(14,3);
begin
  if new.weight_kg < 0 or new.units < 0 then raise exception 'وزن و تعداد فروش نمی‌تواند منفی باشد'; end if;
  if new.consignment_item_id is null then return new; end if;
  select * into v_item from public.consignment_items
  where id=new.consignment_item_id and tenant_id=new.tenant_id and consignment_id=new.consignment_id for update;
  if not found then raise exception 'قلم بارنامه با این بارنامه و حجره مطابقت ندارد'; end if;
  v_available_weight:=v_item.remaining_weight_kg;
  v_available_units:=v_item.remaining_units;
  if tg_op='UPDATE' and old.status='posted' and old.consignment_item_id=new.consignment_item_id
     and old.consignment_id=new.consignment_id and old.tenant_id=new.tenant_id then
    v_available_weight:=v_available_weight+old.weight_kg;
    v_available_units:=v_available_units+old.units;
  end if;
  if new.status='posted' and (v_available_weight<new.weight_kg or v_available_units<new.units) then
    raise exception 'موجودی قلم بارنامه کافی نیست';
  end if;
  return new;
end;
$$;