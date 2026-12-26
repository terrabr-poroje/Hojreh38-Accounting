create or replace view public.v_consignment_financial_summary
with (security_invoker=true)
as
select
 c.id as consignment_id,c.consignment_no,c.owner_party_id,c.product_id,
 c.initial_weight_kg,c.remaining_weight_kg,
 coalesce(s.sold_weight_kg,0) as sold_weight_kg,
 coalesce(s.sales_gross,0) as sales_gross,
 coalesce(s.sales_discount,0) as sales_discount,
 coalesce(s.commission_total,0) as commission_total,
 coalesce(e.owner_expenses,0) as owner_expenses,
 coalesce(e.buyer_expenses,0) as buyer_expenses,
 coalesce(e.shop_expenses,0) as shop_expenses,
 coalesce(st.paid_to_owner,0) as paid_to_owner,
 coalesce(s.sales_gross,0)-coalesce(s.sales_discount,0)-coalesce(s.commission_total,0)
   -coalesce(e.owner_expenses,0)-coalesce(st.paid_to_owner,0)-coalesce(r.returned_owner_share,0) as owner_balance_due,
 coalesce(r.returned_owner_share,0) as returned_owner_share
from public.consignments c
left join lateral (
 select
  sum(x.weight_kg) filter(where x.status='posted') as sold_weight_kg,
  sum(x.gross_amount) filter(where x.status='posted') as sales_gross,
  sum(x.discount_amount) filter(where x.status='posted') as sales_discount,
  sum(case when x.use_consignment_commission then
    case when x.commission_percent_rate>0
      then round((x.gross_amount-x.discount_amount)*x.commission_percent_rate/100,2)
      else round(x.weight_kg*x.commission_per_kg+x.units*x.commission_per_unit,2)
    end else 0 end) filter(where x.status='posted') as commission_total
 from public.consignment_sales x where x.tenant_id=c.tenant_id and x.consignment_id=c.id
) s on true
left join lateral (
 select
  sum(x.amount) filter(where x.charged_to='owner' and x.paid_by='shop') as owner_expenses,
  sum(x.amount) filter(where x.charged_to='buyer') as buyer_expenses,
  sum(x.amount) filter(where x.charged_to='shop') as shop_expenses
 from public.consignment_expenses x where x.tenant_id=c.tenant_id and x.consignment_id=c.id
) e on true
left join lateral (
 select sum(x.amount) filter(where x.direction='pay_to_party' and x.party_id=c.owner_party_id) as paid_to_owner
 from public.settlements x where x.tenant_id=c.tenant_id and x.consignment_id=c.id
) st on true
left join lateral (
 select sum(x.amount -
   case when cs.commission_percent_rate>0
     then round(x.amount*cs.commission_percent_rate/100,2)
     else round(x.weight_kg*cs.commission_per_kg+x.quantity*cs.commission_per_unit,2)
   end) as returned_owner_share
 from public.sales_return_lines x
 join public.sales_returns sr on sr.id=x.return_id and sr.tenant_id=x.tenant_id
 join public.sales_line_allocations sla on sla.id=x.source_allocation_id and sla.tenant_id=x.tenant_id
 join public.consignment_items ci on ci.id=sla.consignment_item_id and ci.tenant_id=sla.tenant_id
 join public.sales_invoice_lines sil on sil.id=x.invoice_line_id and sil.tenant_id=x.tenant_id
 join public.consignment_sales cs on cs.invoice_id=sr.invoice_id and cs.invoice_line_no=sil.line_no
   and cs.consignment_item_id=ci.id and cs.tenant_id=sr.tenant_id and cs.status='posted'
 where x.tenant_id=c.tenant_id and sr.status='posted' and cs.consignment_id=c.id
) r on true;

create or replace view public.v_consignment_clearance_preview
with (security_invoker=true)
as
select
 c.id as consignment_id,c.consignment_no,c.owner_party_id,
 p.display_name as owner_name,p.account_code as owner_account_code,
 coalesce(s.gross_sales,0) as gross_sales,
 coalesce(s.discounts,0) as discounts,
 coalesce(s.shop_commission,0) as shop_commission,
 coalesce(e.owner_charged_expenses,0) as owner_charged_expenses,
 coalesce(s.gross_sales,0)-coalesce(s.discounts,0)-coalesce(s.shop_commission,0)
   -coalesce(e.owner_charged_expenses,0)-coalesce(r.returned_owner_share,0) as estimated_owner_net_before_settlements,
 c.remaining_weight_kg,c.status,c.cleared_at,
 coalesce(r.returned_owner_share,0) as returned_owner_share
from public.consignments c
join public.parties p on p.id=c.owner_party_id and p.tenant_id=c.tenant_id
left join lateral (
 select
  sum(x.gross_amount) filter(where x.status='posted') as gross_sales,
  sum(x.discount_amount) filter(where x.status='posted') as discounts,
  sum(case when x.use_consignment_commission then
    case when x.commission_percent_rate>0
      then round((x.gross_amount-x.discount_amount)*x.commission_percent_rate/100,2)
      else round(x.weight_kg*x.commission_per_kg+x.units*x.commission_per_unit,2)
    end else 0 end) filter(where x.status='posted') as shop_commission
 from public.consignment_sales x where x.tenant_id=c.tenant_id and x.consignment_id=c.id
) s on true
left join lateral (
 select sum(x.amount) as owner_charged_expenses
 from public.consignment_expenses x
 where x.tenant_id=c.tenant_id and x.consignment_id=c.id
   and x.charged_to='owner' and x.paid_by='shop'
) e on true
left join lateral (
 select sum(x.amount -
   case when cs.commission_percent_rate>0
     then round(x.amount*cs.commission_percent_rate/100,2)
     else round(x.weight_kg*cs.commission_per_kg+x.quantity*cs.commission_per_unit,2)
   end) as returned_owner_share
 from public.sales_return_lines x
 join public.sales_returns sr on sr.id=x.return_id and sr.tenant_id=x.tenant_id
 join public.sales_line_allocations sla on sla.id=x.source_allocation_id and sla.tenant_id=x.tenant_id
 join public.consignment_items ci on ci.id=sla.consignment_item_id and ci.tenant_id=sla.tenant_id
 join public.sales_invoice_lines sil on sil.id=x.invoice_line_id and sil.tenant_id=x.tenant_id
 join public.consignment_sales cs on cs.invoice_id=sr.invoice_id and cs.invoice_line_no=sil.line_no
   and cs.consignment_item_id=ci.id and cs.tenant_id=sr.tenant_id and cs.status='posted'
 where x.tenant_id=c.tenant_id and sr.status='posted' and cs.consignment_id=c.id
) r on true;

create or replace function public.finalize_consignment_clearance(
 p_consignment_id uuid,p_note text default null
) returns void
language plpgsql
set search_path=public,private,pg_temp
as $$
declare
 c public.consignments%rowtype;
 v_due numeric(18,2);
begin
 if auth.uid() is null or p_consignment_id is null or nullif(trim(p_note),'') is null then
  raise exception 'بارنامه و دلیل صافی نهایی الزامی است';
 end if;
 select * into c from public.consignments where id=p_consignment_id for update;
 if not found then raise exception 'بارنامه پیدا نشد'; end if;
 if not private.is_tenant_member(c.tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=c.tenant_id and sp.is_active)
   or not private.has_tenant_permission(c.tenant_id,'consignments','update') then
  raise exception 'فقط مدیر یا حسابدار مجاز به صافی نهایی بارنامه است';
 end if;
 if c.status in ('closed','cancelled') then raise exception 'بارنامه قبلاً بسته یا لغو شده است'; end if;
 if coalesce(c.remaining_weight_kg,0)>0.0005
   or exists(select 1 from public.consignment_items ci where ci.tenant_id=c.tenant_id and ci.consignment_id=c.id
     and (coalesce(ci.remaining_weight_kg,0)>0.0005 or coalesce(ci.remaining_units,0)>0.0005)) then
  raise exception 'برای صافی نهایی، موجودی وزنی و تعدادی تمام اقلام باید صفر باشد';
 end if;
 select coalesce(owner_balance_due,0) into v_due
 from public.v_consignment_financial_summary where consignment_id=c.id;
 if abs(coalesce(v_due,0))>0.01 then
  raise exception 'مانده صاحب بار باید پیش از بستن تسویه شود؛ مانده فعلی: % ریال',v_due;
 end if;
 perform set_config('app.finalize_consignment','yes',true);
 update public.consignments
 set status='closed',cleared_at=now(),cleared_by=auth.uid(),
     clearance_note=trim(p_note),close_reason=trim(p_note),
     closed_by=auth.uid(),closed_at=now(),updated_at=now()
 where id=p_consignment_id and tenant_id=c.tenant_id;
end;
$$;

create or replace function public.reopen_consignment(
 p_consignment_id uuid,p_reason text
) returns void
language plpgsql
set search_path=public,private,pg_temp
as $$
declare
 c public.consignments%rowtype;
 v_has_sales boolean;
 v_has_stock boolean;
begin
 if auth.uid() is null or p_consignment_id is null or nullif(trim(p_reason),'') is null then
  raise exception 'بارنامه و دلیل بازگشایی الزامی است';
 end if;
 select * into c from public.consignments where id=p_consignment_id for update;
 if not found then raise exception 'بارنامه پیدا نشد'; end if;
 if not private.is_tenant_member(c.tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=c.tenant_id and sp.is_active)
   or not private.has_tenant_permission(c.tenant_id,'consignments','update') then
  raise exception 'فقط مدیر یا حسابدار مجاز به بازگشایی بارنامه است';
 end if;
 if c.status<>'closed' then raise exception 'فقط بارنامه بسته‌شده قابل بازگشایی است'; end if;
 select exists(select 1 from public.consignment_sales cs where cs.tenant_id=c.tenant_id and cs.consignment_id=c.id and cs.status='posted') into v_has_sales;
 select exists(select 1 from public.consignment_items ci where ci.tenant_id=c.tenant_id and ci.consignment_id=c.id
   and (coalesce(ci.remaining_weight_kg,0)>0.0005 or coalesce(ci.remaining_units,0)>0.0005)) into v_has_stock;
 update public.consignments
 set status=case when v_has_stock then case when v_has_sales then 'partially_sold' else 'open' end else 'sold_out' end,
   cleared_at=null,cleared_by=null,clearance_note=null,
   close_reason=null,closed_by=null,closed_at=null,
   reopened_by=auth.uid(),reopened_at=now(),reopen_reason=trim(p_reason),updated_at=now()
 where id=p_consignment_id and tenant_id=c.tenant_id;
end;
$$;

create or replace function public.guard_consignment_close()
returns trigger language plpgsql
set search_path=public,pg_temp
as $$
begin
 if new.status='closed' and old.status is distinct from 'closed' then
  if current_setting('app.finalize_consignment',true) is distinct from 'yes' then
   raise exception 'بستن بارنامه فقط از مسیر صافی نهایی مجاز است';
  end if;
  if coalesce(new.remaining_weight_kg,0)>0.0005 or new.cleared_at is null or nullif(trim(new.close_reason),'') is null then
   raise exception 'برای بستن بارنامه، موجودی صفر و دلیل صافی الزامی است';
  end if;
  if exists(select 1 from public.consignment_items ci where ci.tenant_id=new.tenant_id and ci.consignment_id=new.id
    and (coalesce(ci.remaining_weight_kg,0)>0.0005 or coalesce(ci.remaining_units,0)>0.0005)) then
   raise exception 'برای بستن بارنامه، مانده وزنی و تعدادی اقلام باید صفر باشد';
  end if;
 end if;
 return new;
end;
$$;

revoke all on function public.finalize_consignment_clearance(uuid,text) from public,anon;
grant execute on function public.finalize_consignment_clearance(uuid,text) to authenticated;
revoke all on function public.reopen_consignment(uuid,text) from public,anon;
grant execute on function public.reopen_consignment(uuid,text) to authenticated;
