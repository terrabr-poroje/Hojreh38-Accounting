alter table public.consignments
  add column if not exists freight_charged_to text not null default 'owner',
  add column if not exists freight_journal_entry_id uuid references public.journal_entries(id),
  add column if not exists freight_assignment_key text;

alter table public.driver_freight_payments
  add column if not exists idempotency_key text;

create unique index if not exists consignments_freight_assignment_key_uidx
  on public.consignments(tenant_id,freight_assignment_key)
  where freight_assignment_key is not null;

create unique index if not exists driver_freight_payments_tenant_idempotency_uidx
  on public.driver_freight_payments(tenant_id,idempotency_key)
  where idempotency_key is not null;

create or replace function public.set_consignment_driver_freight(
  p_tenant_id uuid,p_consignment_id uuid,p_driver_party_id uuid,p_freight_amount numeric,
  p_charged_to text default 'owner',p_notes text default null,p_idempotency_key text default null
)
returns uuid language plpgsql security invoker
set search_path=public,private,pg_temp
as $$
declare
  v_consignment public.consignments%rowtype;
  v_debit_account uuid;
  v_credit_account uuid;
  v_journal_id uuid;
  v_amount numeric(20,2):=round(coalesce(p_freight_amount,0),2);
  v_key text:=nullif(trim(p_idempotency_key),'');
begin
  if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
    or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
    or not private.has_tenant_permission(p_tenant_id,'consignments','update')
    or not private.has_tenant_permission(p_tenant_id,'journal_entries','create') then
    raise exception 'مجوز ثبت راننده و کرایه بارنامه وجود ندارد';
  end if;
  if p_consignment_id is null or p_driver_party_id is null or v_amount<0
    or p_charged_to is null or p_charged_to not in ('owner','shop') then
    raise exception 'اطلاعات راننده و کرایه معتبر نیست';
  end if;
  if not exists(select 1 from public.parties where id=p_driver_party_id and tenant_id=p_tenant_id and is_active and party_type in ('driver','both')) then
    raise exception 'راننده فعال و معتبر انتخاب نشده است';
  end if;
  select * into v_consignment from public.consignments where id=p_consignment_id and tenant_id=p_tenant_id for update;
  if not found or v_consignment.status in ('closed','cancelled') then raise exception 'بارنامه معتبر و باز پیدا نشد'; end if;
  if v_key is not null then
    perform pg_advisory_xact_lock(hashtextextended(p_tenant_id::text||':freight-assignment:'||v_key,0));
    if v_consignment.freight_assignment_key=v_key then return p_consignment_id; end if;
  end if;
  if v_consignment.freight_amount>0 or v_consignment.freight_paid_amount>0 then
    raise exception 'کرایه این بارنامه قبلاً تخصیص یافته است؛ برای اصلاح باید سند اصلاحی ثبت شود';
  end if;
  if v_amount>0 then
    if p_charged_to='owner' then
      select id into v_debit_account from public.chart_of_accounts where tenant_id=p_tenant_id and account_code='2100' and is_active and allow_posting;
    else
      select id into v_debit_account from public.chart_of_accounts where tenant_id=p_tenant_id and account_code='5200' and is_active and allow_posting;
    end if;
    select id into v_credit_account from public.chart_of_accounts where tenant_id=p_tenant_id and account_code='2200' and is_active and allow_posting;
    if v_debit_account is null or v_credit_account is null then raise exception 'سرفصل بدهی راننده یا هزینه حمل فعال نیست'; end if;
    v_journal_id:=public.post_balanced_journal_entry(
      p_tenant_id,current_date,'تخصیص کرایه راننده برای بارنامه',
      jsonb_build_array(
        jsonb_build_object('account_id',v_debit_account,'debit',v_amount,'credit',0,'party_id',case when p_charged_to='owner' then v_consignment.owner_party_id else null end,'consignment_id',p_consignment_id,'memo','تخصیص کرایه'),
        jsonb_build_object('account_id',v_credit_account,'debit',0,'credit',v_amount,'party_id',p_driver_party_id,'consignment_id',p_consignment_id,'memo','بدهی کرایه راننده')
      ),'driver_freight_assignment',p_consignment_id,null,case when v_key is null then null else 'freight-assignment:'||v_key end
    );
  end if;
  update public.consignments set driver_party_id=p_driver_party_id,freight_amount=v_amount,freight_paid_amount=0,
    freight_charged_to=p_charged_to,freight_status='unpaid',freight_journal_entry_id=v_journal_id,
    freight_assignment_key=v_key,notes=case when nullif(trim(p_notes),'') is null then notes else concat_ws(E'\n',notes,trim(p_notes)) end,updated_at=now()
  where id=p_consignment_id and tenant_id=p_tenant_id;
  return p_consignment_id;
end;
$$;

create or replace function public.record_driver_freight_payment(
  p_tenant_id uuid,p_consignment_id uuid,p_amount numeric,p_cash_account_id uuid,
  p_paid_at timestamptz default now(),p_notes text default null,p_idempotency_key text default null
)
returns uuid language plpgsql security invoker
set search_path=public,private,pg_temp
as $$
declare
  v_consignment public.consignments%rowtype;
  v_driver_payment_id uuid;
  v_voucher_id uuid;
  v_paid numeric(20,2);
  v_amount numeric(20,2):=round(coalesce(p_amount,0),2);
  v_key text:=nullif(trim(p_idempotency_key),'');
  v_payable_account uuid;
begin
  if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
    or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
    or not private.has_tenant_permission(p_tenant_id,'driver_freight_payments','create')
    or not private.has_tenant_permission(p_tenant_id,'financial_vouchers','create')
    or not private.has_tenant_permission(p_tenant_id,'cash_transactions','create')
    or not private.has_tenant_permission(p_tenant_id,'journal_entries','create') then
    raise exception 'مجوز پرداخت کرایه راننده وجود ندارد';
  end if;
  if p_consignment_id is null or v_amount<=0 or p_cash_account_id is null then raise exception 'مبلغ و حساب پرداخت کرایه معتبر نیست'; end if;
  select * into v_consignment from public.consignments where id=p_consignment_id and tenant_id=p_tenant_id for update;
  if not found or v_consignment.status in ('closed','cancelled') or v_consignment.driver_party_id is null or v_consignment.freight_amount<=0 then
    raise exception 'راننده و کرایه معتبر برای این بارنامه ثبت نشده است';
  end if;
  if v_key is not null then
    perform pg_advisory_xact_lock(hashtextextended(p_tenant_id::text||':driver-freight-payment:'||v_key,0));
    select id into v_driver_payment_id from public.driver_freight_payments where tenant_id=p_tenant_id and idempotency_key=v_key;
    if v_driver_payment_id is not null then return v_driver_payment_id; end if;
  end if;
  select coalesce(sum(amount),0) into v_paid from public.driver_freight_payments where tenant_id=p_tenant_id and consignment_id=p_consignment_id;
  if v_paid+v_amount>v_consignment.freight_amount then raise exception 'مبلغ پرداخت از مانده کرایه راننده بیشتر است'; end if;
  select id into v_payable_account from public.chart_of_accounts where tenant_id=p_tenant_id and account_code='2200' and is_active and allow_posting;
  if v_payable_account is null then raise exception 'سرفصل بدهی رانندگان فعال نیست'; end if;
  v_voucher_id:=public.record_general_financial_voucher(
    p_tenant_id,'payment',v_payable_account,v_consignment.driver_party_id,v_amount,
    jsonb_build_array(jsonb_build_object('payment_method','bank_transfer','cash_account_id',p_cash_account_id,'amount',v_amount)),
    coalesce(p_paid_at,now()),'پرداخت کرایه راننده بارنامه','driver-freight:'||coalesce(v_key,gen_random_uuid()::text)
  );
  insert into public.driver_freight_payments(tenant_id,consignment_id,driver_party_id,amount,paid_at,cash_account_id,voucher_id,notes,created_by,idempotency_key)
  values(p_tenant_id,p_consignment_id,v_consignment.driver_party_id,v_amount,coalesce(p_paid_at,now()),p_cash_account_id,v_voucher_id,nullif(trim(p_notes),''),auth.uid(),v_key)
  returning id into v_driver_payment_id;
  update public.consignments set freight_paid_amount=v_paid+v_amount,
    freight_status=case when v_paid+v_amount>=freight_amount then 'paid' when v_paid+v_amount>0 then 'partial' else 'unpaid' end,updated_at=now()
  where id=p_consignment_id and tenant_id=p_tenant_id;
  return v_driver_payment_id;
end;
$$;

revoke all on function public.set_consignment_driver_freight(uuid,uuid,uuid,numeric,text,text,text) from public;
grant execute on function public.set_consignment_driver_freight(uuid,uuid,uuid,numeric,text,text,text) to authenticated;
revoke all on function public.record_driver_freight_payment(uuid,uuid,numeric,uuid,timestamptz,text,text) from public;
grant execute on function public.record_driver_freight_payment(uuid,uuid,numeric,uuid,timestamptz,text,text) to authenticated;