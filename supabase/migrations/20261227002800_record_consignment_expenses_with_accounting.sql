alter table public.consignment_expenses
  add column if not exists idempotency_key text;

create unique index if not exists uq_consignment_expenses_tenant_idempotency
  on public.consignment_expenses(tenant_id,idempotency_key)
  where idempotency_key is not null;

drop policy if exists consignment_expenses_tenant_update on public.consignment_expenses;

create or replace function public.record_consignment_expense(
  p_tenant_id uuid,
  p_consignment_id uuid,
  p_expense_type text,
  p_amount numeric,
  p_paid_by text,
  p_charged_to text,
  p_cash_account_id uuid default null,
  p_incurred_at timestamptz default now(),
  p_receipt_no text default null,
  p_notes text default null,
  p_idempotency_key text default null
)
returns uuid
language plpgsql
security invoker
set search_path=public,private,pg_temp
as $function$
declare
  v_owner_party_id uuid;
  v_consignment_status text;
  v_expense_id uuid;
  v_cash_chart_account uuid;
  v_offset_account uuid;
  v_cash_balance numeric(20,2);
  v_amount numeric(20,2):=round(coalesce(p_amount,0),2);
  v_key text:=nullif(trim(p_idempotency_key),'');
  v_expense_code text;
begin
  if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
    or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
    or not private.has_tenant_permission(p_tenant_id,'consignment_expenses','create') then
    raise exception 'مجوز ثبت هزینه بارنامه وجود ندارد';
  end if;
  if p_consignment_id is null or v_amount<=0 or nullif(trim(p_expense_type),'') is null
    or p_paid_by not in ('shop','owner') or p_charged_to not in ('owner','shop') then
    raise exception 'اطلاعات هزینه بارنامه معتبر نیست';
  end if;
  if p_paid_by='owner' and p_charged_to<>'owner' then
    raise exception 'در این نسخه هزینه پرداخت‌شده توسط صاحب بار فقط به حساب همان صاحب بار ثبت می‌شود';
  end if;
  select c.owner_party_id,c.status into v_owner_party_id,v_consignment_status
  from public.consignments c where c.id=p_consignment_id and c.tenant_id=p_tenant_id for update;
  if not found or v_consignment_status in ('closed','cancelled') then
    raise exception 'بارنامه معتبر و باز پیدا نشد';
  end if;
  if v_key is not null then
    perform pg_advisory_xact_lock(hashtextextended(p_tenant_id::text||':consignment-expense:'||v_key,0));
    select id into v_expense_id from public.consignment_expenses where tenant_id=p_tenant_id and idempotency_key=v_key;
    if v_expense_id is not null then return v_expense_id; end if;
  end if;

  if p_paid_by='shop' then
    if not private.has_tenant_permission(p_tenant_id,'cash_transactions','create')
      or not private.has_tenant_permission(p_tenant_id,'journal_entries','create') then
      raise exception 'مجوز ثبت خروج صندوق و سند حسابداری وجود ندارد';
    end if;
    select ca.chart_account_id,
      round(ca.opening_balance+coalesce((select sum(case when ct.transaction_type='in' then ct.amount else -ct.amount end)
        from public.cash_transactions ct where ct.tenant_id=ca.tenant_id and ct.cash_account_id=ca.id),0),2)
    into v_cash_chart_account,v_cash_balance
    from public.cash_accounts ca where ca.id=p_cash_account_id and ca.tenant_id=p_tenant_id and ca.is_active
      and ca.chart_account_id is not null for update;
    if not found then raise exception 'حساب صندوق یا بانک معتبر نیست'; end if;
    if v_cash_balance<v_amount then raise exception 'موجودی حساب برای ثبت هزینه کافی نیست'; end if;
    v_expense_code:=case when lower(p_expense_type) in ('transport','freight','loading','حمل','کرایه','بارگیری') then '5200' else '5100' end;
    if p_charged_to='owner' then
      select id into v_offset_account from public.chart_of_accounts
      where tenant_id=p_tenant_id and account_code='2100' and is_active and allow_posting;
    else
      select id into v_offset_account from public.chart_of_accounts
      where tenant_id=p_tenant_id and account_code=v_expense_code and is_active and allow_posting;
    end if;
    if v_cash_chart_account is null or v_offset_account is null then raise exception 'سرفصل حسابداری هزینه یا صندوق فعال نیست'; end if;
  end if;

  insert into public.consignment_expenses(
    tenant_id,consignment_id,expense_type,amount,paid_by,charged_to,incurred_at,
    receipt_no,notes,created_by,cash_account_id,idempotency_key
  ) values(
    p_tenant_id,p_consignment_id,trim(p_expense_type),v_amount,p_paid_by,p_charged_to,
    coalesce(p_incurred_at,now()),nullif(trim(p_receipt_no),''),nullif(trim(p_notes),''),
    auth.uid(),case when p_paid_by='shop' then p_cash_account_id else null end,v_key
  ) returning id into v_expense_id;

  if p_paid_by='shop' then
    if p_charged_to='owner' then
      perform public.post_balanced_journal_entry(
        p_tenant_id,coalesce(p_incurred_at::date,current_date),'هزینه بارنامه به عهده صاحب بار',
        jsonb_build_array(
          jsonb_build_object('account_id',v_offset_account,'debit',v_amount,'credit',0,'party_id',v_owner_party_id,'consignment_id',p_consignment_id,'memo',trim(p_expense_type)),
          jsonb_build_object('account_id',v_cash_chart_account,'debit',0,'credit',v_amount,'cash_account_id',p_cash_account_id,'memo',trim(p_expense_type))
        ),'consignment_expense',v_expense_id,null,case when v_key is null then null else 'consignment-expense:'||v_key end
      );
    else
      perform public.post_balanced_journal_entry(
        p_tenant_id,coalesce(p_incurred_at::date,current_date),'هزینه حجره بابت بارنامه',
        jsonb_build_array(
          jsonb_build_object('account_id',v_offset_account,'debit',v_amount,'credit',0,'consignment_id',p_consignment_id,'memo',trim(p_expense_type)),
          jsonb_build_object('account_id',v_cash_chart_account,'debit',0,'credit',v_amount,'cash_account_id',p_cash_account_id,'memo',trim(p_expense_type))
        ),'consignment_expense',v_expense_id,null,case when v_key is null then null else 'consignment-expense:'||v_key end
      );
    end if;
  end if;
  return v_expense_id;
end;
$function$;

revoke all on function public.record_consignment_expense(uuid,uuid,text,numeric,text,text,uuid,timestamptz,text,text,text) from public;
grant execute on function public.record_consignment_expense(uuid,uuid,text,numeric,text,text,uuid,timestamptz,text,text,text) to authenticated;
