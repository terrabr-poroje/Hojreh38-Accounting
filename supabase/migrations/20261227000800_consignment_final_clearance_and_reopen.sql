create or replace function public.guard_consignment_close()
returns trigger language plpgsql
set search_path = public, pg_temp
as $$
begin
 if new.status='closed' and old.status is distinct from 'closed' then
  if current_setting('app.finalize_consignment',true) is distinct from 'yes' then
   raise exception 'بستن بارنامه فقط از مسیر صافی نهایی مجاز است';
  end if;
  if coalesce(new.remaining_weight_kg,0)<>0 or new.cleared_at is null or new.cleared_by is null or new.closed_at is null or new.closed_by is null then
   raise exception 'برای بستن بارنامه، موجودی باید صفر و مشخصات صافی نهایی ثبت شده باشد';
  end if;
 end if;
 if old.status='closed' and new.status is distinct from 'closed' then
  if current_setting('app.reopen_consignment',true) is distinct from 'yes' then
   raise exception 'بازگشایی بارنامه بسته‌شده فقط از مسیر مجاز مدیر امکان‌پذیر است';
  end if;
  if new.reopened_at is null or new.reopened_by is null or nullif(trim(new.reopen_reason),'') is null then
   raise exception 'علت و مشخصات بازگشایی بارنامه الزامی است';
  end if;
 end if;
 return new;
end;
$$;

create or replace function public.finalize_consignment_clearance(
 p_consignment_id uuid,p_note text default null
) returns void language plpgsql
set search_path = public, private, pg_temp
as $$
declare
 c public.consignments%rowtype;
 v_items_weight numeric(14,3); v_items_units numeric(14,3);
 v_sales_net numeric(18,2); v_commission numeric(18,2);
 v_owner_expenses numeric(18,2); v_prior_paid numeric(18,2);
 v_returned_owner_share numeric(18,2); v_due numeric(18,2);
begin
 if auth.uid() is null or p_consignment_id is null or length(trim(coalesce(p_note,'')))<3 then
  raise exception 'بارنامه و توضیح صافی نهایی الزامی است';
 end if;
 select * into c from public.consignments where id=p_consignment_id for update;
 if not found then raise exception 'بارنامه پیدا نشد'; end if;
 if not private.is_tenant_member(c.tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=c.tenant_id and sp.is_active)
   or not private.has_tenant_permission(c.tenant_id,'consignments','close')
   or not private.has_tenant_permission(c.tenant_id,'consignments','update') then
  raise exception 'فقط مدیر یا حسابدار مجاز به صافی نهایی بارنامه است';
 end if;
 if c.status in ('closed','cancelled') then raise exception 'بارنامه قبلاً بسته یا لغو شده است'; end if;
 select coalesce(sum(ci.remaining_weight_kg),0),coalesce(sum(ci.remaining_units),0)
 into v_items_weight,v_items_units from public.consignment_items ci
 where ci.consignment_id=c.id and ci.tenant_id=c.tenant_id;
 if coalesce(c.remaining_weight_kg,0)<>0 or v_items_weight<>0 or v_items_units<>0 then
  raise exception 'برای صافی نهایی، مانده وزن و تعداد همه اقلام باید صفر باشد؛ وزن: %، تعداد: %',v_items_weight,v_items_units;
 end if;

 select coalesce(sum(round(cs.gross_amount-cs.discount_amount,2)),0),
  coalesce(sum(case when cs.use_consignment_commission then
    case when cs.commission_percent_rate>0 then round((cs.gross_amount-cs.discount_amount)*cs.commission_percent_rate/100,2)
    else round(cs.weight_kg*cs.commission_per_kg+cs.units*cs.commission_per_unit,2) end
    else 0 end),0)
 into v_sales_net,v_commission
 from public.consignment_sales cs where cs.tenant_id=c.tenant_id and cs.consignment_id=c.id and cs.status='posted';

 select coalesce(sum(ce.amount),0) into v_owner_expenses from public.consignment_expenses ce
 where ce.tenant_id=c.tenant_id and ce.consignment_id=c.id and ce.charged_to='owner' and ce.paid_by='shop';

 select coalesce(sum(s.amount),0) into v_prior_paid from public.settlements s
 where s.tenant_id=c.tenant_id and s.consignment_id=c.id and s.party_id=c.owner_party_id and s.direction='pay_to_party';

 select coalesce(sum(srl.amount - case when cs.use_consignment_commission then
   case when cs.commission_percent_rate>0
     then round(srl.amount*cs.commission_percent_rate/100,2)
     else round(srl.weight_kg*cs.commission_per_kg+srl.quantity*cs.commission_per_unit,2) end
   else 0 end),0)
 into v_returned_owner_share
 from public.sales_return_lines srl
 join public.sales_returns sr on sr.id=srl.return_id and sr.tenant_id=srl.tenant_id
 join public.sales_line_allocations sla on sla.id=srl.source_allocation_id and sla.tenant_id=srl.tenant_id
 join public.consignment_items ci on ci.id=sla.consignment_item_id and ci.tenant_id=sla.tenant_id
 join public.sales_invoice_lines sil on sil.id=srl.invoice_line_id and sil.tenant_id=srl.tenant_id
 join public.consignment_sales cs on cs.invoice_id=sr.invoice_id and cs.invoice_line_no=sil.line_no
   and cs.consignment_item_id=ci.id and cs.tenant_id=sr.tenant_id and cs.status='posted'
 where sr.tenant_id=c.tenant_id and sr.status='posted' and cs.consignment_id=c.id;

 v_due:=round(v_sales_net-v_commission-v_owner_expenses-v_prior_paid-v_returned_owner_share,2);
 if abs(v_due)>0.01 then
  if v_due>0 then raise exception 'صافی نهایی ممکن نیست؛ مانده پرداختنی صاحب بار: % ریال',v_due;
  else raise exception 'صافی نهایی ممکن نیست؛ اضافه‌پرداخت/بستانکاری صاحب بار: % ریال باید تعیین تکلیف شود',abs(v_due); end if;
 end if;
 if coalesce(c.freight_amount,0)>coalesce(c.freight_paid_amount,0) then
  raise exception 'کرایه راننده هنوز تسویه نشده است؛ مانده کرایه: % ریال',c.freight_amount-c.freight_paid_amount;
 end if;

 perform set_config('app.finalize_consignment','yes',true);
 update public.consignments set status='closed',cleared_at=now(),cleared_by=auth.uid(),
  clearance_note=trim(p_note),closed_at=now(),closed_by=auth.uid(),close_reason=trim(p_note),updated_at=now()
 where id=c.id and tenant_id=c.tenant_id;
end;
$$;

create or replace function public.reopen_consignment_clearance(
 p_consignment_id uuid,p_reason text
) returns void language plpgsql
set search_path = public, private, pg_temp
as $$
declare c public.consignments%rowtype; v_status text;
begin
 if auth.uid() is null or p_consignment_id is null or length(trim(coalesce(p_reason,'')))<5 then
  raise exception 'بارنامه و علت روشن برای بازگشایی الزامی است';
 end if;
 select * into c from public.consignments where id=p_consignment_id for update;
 if not found then raise exception 'بارنامه پیدا نشد'; end if;
 if not private.is_tenant_member(c.tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=c.tenant_id and sp.is_active)
   or not private.has_tenant_permission(c.tenant_id,'consignments','close')
   or not private.has_tenant_permission(c.tenant_id,'consignments','update') then
  raise exception 'فقط مدیر یا حسابدار مجاز به بازگشایی بارنامه است';
 end if;
 if c.status<>'closed' then raise exception 'فقط بارنامه بسته‌شده قابل بازگشایی است'; end if;
 v_status:=case when c.remaining_weight_kg=0 then 'sold_out'
   when c.remaining_weight_kg<c.initial_weight_kg then 'partially_sold' else 'open' end;
 perform set_config('app.reopen_consignment','yes',true);
 update public.consignments set status=v_status,cleared_at=null,cleared_by=null,clearance_note=null,
  closed_at=null,closed_by=null,close_reason=null,reopened_at=now(),reopened_by=auth.uid(),
  reopen_reason=trim(p_reason),updated_at=now()
 where id=c.id and tenant_id=c.tenant_id;
end;
$$;

revoke all on function public.finalize_consignment_clearance(uuid,text) from public,anon;
revoke all on function public.reopen_consignment_clearance(uuid,text) from public,anon;
grant execute on function public.finalize_consignment_clearance(uuid,text) to authenticated;
grant execute on function public.reopen_consignment_clearance(uuid,text) to authenticated;
