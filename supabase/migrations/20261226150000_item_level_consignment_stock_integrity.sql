-- Keep per-item consignment inventory in sync with posted sales.
-- Applied to the Hojreh-38-Accounting Supabase project on 2026-12-26.

create or replace function public.guard_consignment_item_sale()
returns trigger
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
declare
  v_item public.consignment_items%rowtype;
begin
  if new.consignment_item_id is null then
    return new;
  end if;

  select * into v_item
  from public.consignment_items
  where id = new.consignment_item_id
    and tenant_id = new.tenant_id
    and consignment_id = new.consignment_id
  for update;

  if not found then
    raise exception 'قلم بارنامه با این بارنامه و حجره مطابقت ندارد';
  end if;

  if new.weight_kg < 0 or new.units < 0 then
    raise exception 'وزن و تعداد فروش نمی‌تواند منفی باشد';
  end if;

  if new.status = 'posted' and
     (v_item.remaining_weight_kg < new.weight_kg or v_item.remaining_units < new.units) then
    raise exception 'موجودی قلم بارنامه کافی نیست';
  end if;

  return new;
end;
$$;

drop trigger if exists guard_consignment_item_sale on public.consignment_sales;
create trigger guard_consignment_item_sale
before insert or update of consignment_item_id, consignment_id, tenant_id, weight_kg, units, status
on public.consignment_sales
for each row execute function public.guard_consignment_item_sale();

create or replace function public.apply_consignment_sale_stock()
returns trigger
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
declare
  v_old_weight numeric(14,3) := 0;
  v_new_weight numeric(14,3) := 0;
  v_old_units numeric(14,3) := 0;
  v_new_units numeric(14,3) := 0;
begin
  if tg_op in ('UPDATE','DELETE') and old.status = 'posted' then
    v_old_weight := old.weight_kg;
    v_old_units := old.units;

    if old.consignment_item_id is not null then
      update public.consignment_items
      set remaining_weight_kg = remaining_weight_kg + v_old_weight,
          remaining_units = remaining_units + v_old_units,
          updated_at = now()
      where id = old.consignment_item_id
        and tenant_id = old.tenant_id;
      if not found then
        raise exception 'قلم بارنامه برای برگشت موجودی پیدا نشد';
      end if;
    end if;

    update public.consignments
    set remaining_weight_kg = remaining_weight_kg + v_old_weight,
        status = case
          when remaining_weight_kg + v_old_weight >= initial_weight_kg then 'open'
          else 'partially_sold'
        end,
        updated_at = now()
    where id = old.consignment_id
      and tenant_id = old.tenant_id;
    if not found then
      raise exception 'بارنامه برای برگشت موجودی پیدا نشد';
    end if;
  end if;

  if tg_op in ('INSERT','UPDATE') and new.status = 'posted' then
    v_new_weight := new.weight_kg;
    v_new_units := new.units;

    if new.consignment_item_id is not null then
      update public.consignment_items
      set remaining_weight_kg = remaining_weight_kg - v_new_weight,
          remaining_units = remaining_units - v_new_units,
          updated_at = now()
      where id = new.consignment_item_id
        and tenant_id = new.tenant_id
        and consignment_id = new.consignment_id
        and remaining_weight_kg >= v_new_weight
        and remaining_units >= v_new_units;
      if not found then
        raise exception 'موجودی قلم بارنامه کافی نیست یا قلم متعلق به بارنامه نیست';
      end if;
    end if;

    update public.consignments
    set remaining_weight_kg = remaining_weight_kg - v_new_weight,
        status = case
          when remaining_weight_kg - v_new_weight = 0 then 'sold_out'
          else 'partially_sold'
        end,
        updated_at = now()
    where id = new.consignment_id
      and tenant_id = new.tenant_id
      and remaining_weight_kg >= v_new_weight;
    if not found then
      raise exception 'موجودی محموله کافی نیست یا محموله وجود ندارد';
    end if;
  end if;

  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;
