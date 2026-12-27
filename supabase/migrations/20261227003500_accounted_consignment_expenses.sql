alter table public.consignment_expenses
  add column if not exists party_id uuid references public.parties(id),
  add column if not exists expense_account_id uuid references public.chart_of_accounts(id),
  add column if not exists journal_entry_id uuid references public.journal_entries(id),
  add column if not exists idempotency_key text;

create unique index if not exists consignment_expenses_tenant_idempotency_uidx
  on public.consignment_expenses(tenant_id,idempotency_key)
  where idempotency_key is not null;

create or replace function public.record_consignment_expense(
  p_tenant_id uuid,
  p_consignment_id uuid,
  p_expense_type text,
  p_amount numeric,
  p_charged_to text,
  p_cash_account_id uuid,
  p_expense_account_id uuid default null,
  p_party_id uuid default null,
  p_incurred_at timestamptz default now(),
  p_receipt_no text default null,
  p_notes text default null,
  p_idempotency_key text default null
)
returns uuid
language plpgsql
security invoker
set search_path=public,private,pg_temp
as $$
declare
  v_consignment public.consignments%rowtype;
  v_cash_chart uuid;
  v_debit_account uuid;
  v_debit_party uuid;
  v_expense_id uuid;
  v_journal_id uuid;
  v_key text:=nullif(trim(p_idempotency_key),'');
begin
  if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
     or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
     or not private.has_tenant_permission(p_tenant_id,'consignment_expenses','create')
     or not private.has_tenant_permission(p_tenant_id,'cash_transactions','create')
     or not private.has_tenant_permission(p_tenant_id,'journal_entries','create') then
    raise exception 'مجوز ثبت هزینه بارنامه وجود ندارد';
  end if;
  if p_amount is null or p_amount<=0
     or length(trim(coalesce(p_expense_type,'')))<2
     or p_charged_to is null or p_charged_to not in ('owner','shop','buyer')
     or p_cash_account_id is null then
    raise exception 'نوع هزینه، مبلغ، محل تحمل هزینه و حساب پرداخت معتبر الزامی است';
  end if;
  select * into v_consignment from public.consignments
  where id=p_consignment_id and tenant_id=p_tenant_id for update;
  if not found or v_consignment.status='closed' then
    raise exception 'بارنامه باز و متعلق به این حجره پیدا نشد';
  end if;
  select ca.chart_account_id into v_cash_chart
  from public.cash_accounts ca
  where ca.id=p_cash_account_id and ca.tenant_id=p_tenant_id and ca.is_active;
  if v_cash_chart is null then raise exception 'حساب پرداخت فعال و معتبر نیست'; end if;

  if p_charged_to='owner' then
    select id into v_debit_account from public.chart_of_accounts
    where tenant_id=p_tenant_id and account_code='2100' and is_active and allow_posting;
    v_debit_party:=v_consignment.owner_party_id;
  elsif p_charged_to='buyer' then
    if p_party_id is null or not exists(select 1 from public.parties where id=p_party_id and tenant_id=p_tenant_id and is_active) then
      raise exception 'برای هزینه قابل دریافت از خریدار، طرف حساب معتبر انتخاب کنید';
    end if;
    select id into v_debit_account from public.chart_of_accounts
    where tenant_id=p_tenant_id and account_code='1200' and is_active and allow_posting;
    v_debit_party:=p_party_id;
  else
    select id into v_debit_account from public.chart_of_accounts
    where id=p_expense_account_id and tenant_id=p_tenant_id and account_class='expense' and is_active and allow_posting;
    if v_debit_account is null then raise exception 'برای هزینه حجره، سرفصل هزینه معتبر انتخاب کنید'; end if;
  end if;
  if v_debit_account is null then raise exception 'سرفصل حسابداری هزینه فعال نیست'; end if;

  if v_key is not null then
    perform pg_advisory_xact_lock(hashtextextended(p_tenant_id::text||':consignment-expense:'||v_key,0));
    select id into v_expense_id from public.consignment_expenses
    where tenant_id=p_tenant_id and idempotency_key=v_key;
    if v_expense_id is not null then return v_expense_id; end if;
  end if;

  insert into public.consignment_expenses(
    tenant_id,consignment_id,expense_type,amount,paid_by,charged_to,incurred_at,
    receipt_no,notes,created_by,cash_account_id,party_id,expense_account_id,idempotency_key
  ) values(
    p_tenant_id,p_consignment_id,trim(p_expense_type),round(p_amount,2),'shop',p_charged_to,
    coalesce(p_incurred_at,now()),nullif(trim(p_receipt_no),''),nullif(trim(p_notes),''),auth.uid(),
    p_cash_account_id,case when p_charged_to='buyer' then p_party_id else null end,
    case when p_charged_to='shop' then p_expense_account_id else null end,v_key
  ) returning id into v_expense_id;

  v_journal_id:=public.post_balanced_journal_entry(
    p_tenant_id,coalesce(p_incurred_at::date,current_date),'ثبت هزینه بارنامه '||p_expense_type,
    jsonb_build_array(
      jsonb_build_object('account_id',v_debit_account,'debit',round(p_amount,2),'credit',0,'party_id',v_debit_party,'consignment_id',p_consignment_id,'memo','هزینه بارنامه'),
      jsonb_build_object('account_id',v_cash_chart,'debit',0,'credit',round(p_amount,2),'cash_account_id',p_cash_account_id,'consignment_id',p_consignment_id,'memo','پرداخت از صندوق/بانک')
    ),'consignment_expense',v_expense_id,null,
    case when v_key is null then null else 'consignment-expense:'||v_key end
  );
  update public.consignment_expenses set journal_entry_id=v_journal_id
  where id=v_expense_id and tenant_id=p_tenant_id;
  return v_expense_id;
end;
$$;

revoke all on function public.record_consignment_expense(uuid,uuid,text,numeric,text,uuid,uuid,uuid,timestamptz,text,text,text) from public;
grant execute on function public.record_consignment_expense(uuid,uuid,text,numeric,text,uuid,uuid,uuid,timestamptz,text,text,text) to authenticated;