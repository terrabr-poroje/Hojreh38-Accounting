create or replace function public.record_internal_cash_transfer(
  p_tenant_id uuid,
  p_from_cash_account_id uuid,
  p_to_cash_account_id uuid,
  p_amount numeric,
  p_transfer_at timestamptz default now(),
  p_notes text default null,
  p_idempotency_key text default null
) returns uuid
language plpgsql
set search_path = public, private, pg_temp
as $function$
declare
  v_from_chart uuid;
  v_to_chart uuid;
  v_voucher_id uuid;
  v_key text := nullif(trim(p_idempotency_key),'');
  v_amount numeric(18,2) := round(coalesce(p_amount,0),2);
  v_lines jsonb;
  v_from_balance numeric(18,2);
  v_account record;
begin
  if auth.uid() is null
     or not private.is_tenant_member(p_tenant_id)
     or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
     or not private.has_tenant_permission(p_tenant_id,'financial_vouchers','create')
     or not private.has_tenant_permission(p_tenant_id,'cash_transactions','create')
     or not private.has_tenant_permission(p_tenant_id,'journal_entries','create') then
    raise exception 'دسترسی انتقال داخلی مجاز نیست';
  end if;
  if v_amount<=0 or p_from_cash_account_id is null or p_to_cash_account_id is null
     or p_from_cash_account_id=p_to_cash_account_id then
    raise exception 'مبدأ، مقصد و مبلغ انتقال معتبر نیست';
  end if;

  if v_key is not null then
    perform pg_advisory_xact_lock(hashtextextended(p_tenant_id::text||':cash-transfer:'||v_key,0));
    select id into v_voucher_id from public.financial_vouchers
    where tenant_id=p_tenant_id and idempotency_key=v_key;
    if v_voucher_id is not null then return v_voucher_id; end if;
  end if;

  for v_account in
    select id, chart_account_id
    from public.cash_accounts
    where tenant_id=p_tenant_id and is_active
      and id in (p_from_cash_account_id,p_to_cash_account_id)
    order by id
    for update
  loop
    if v_account.id=p_from_cash_account_id then v_from_chart:=v_account.chart_account_id; end if;
    if v_account.id=p_to_cash_account_id then v_to_chart:=v_account.chart_account_id; end if;
  end loop;

  if v_from_chart is null or v_to_chart is null then
    raise exception 'هر دو حساب مبدأ و مقصد باید فعال و به سرفصل حسابداری متصل باشند';
  end if;
  if v_from_chart=v_to_chart then
    raise exception 'حساب مبدأ و مقصد باید سرفصل‌های متفاوت داشته باشند';
  end if;

  select round(ca.opening_balance + coalesce(sum(case when ct.transaction_type='in' then ct.amount else -ct.amount end),0),2)
    into v_from_balance
  from public.cash_accounts ca
  left join public.cash_transactions ct on ct.cash_account_id=ca.id and ct.tenant_id=ca.tenant_id
  where ca.id=p_from_cash_account_id and ca.tenant_id=p_tenant_id
  group by ca.opening_balance;

  if coalesce(v_from_balance,0)<v_amount then
    raise exception 'موجودی حساب مبدأ کافی نیست. مانده فعلی: %', coalesce(v_from_balance,0);
  end if;

  insert into public.financial_vouchers(
    tenant_id,voucher_type,voucher_date,party_id,description,total_amount,status,
    source_document_type,created_by,posted_by,posted_at,idempotency_key
  ) values (
    p_tenant_id,'transfer',coalesce(p_transfer_at,now()),null,
    coalesce(nullif(trim(p_notes),''),'انتقال داخلی بین صندوق و بانک'),
    v_amount,'posted','cash_transfer',auth.uid(),auth.uid(),now(),v_key
  ) returning id into v_voucher_id;

  insert into public.financial_voucher_parts(
    tenant_id,voucher_id,part_no,flow_direction,payment_method,cash_account_id,amount,notes
  ) values
    (p_tenant_id,v_voucher_id,1,'outflow','other',p_from_cash_account_id,v_amount,'حساب مبدأ انتقال'),
    (p_tenant_id,v_voucher_id,2,'inflow','other',p_to_cash_account_id,v_amount,'حساب مقصد انتقال');

  insert into public.cash_transactions(
    tenant_id,cash_account_id,transaction_type,amount,transaction_at,
    source_type,source_id,description,created_by
  ) values
    (p_tenant_id,p_from_cash_account_id,'out',v_amount,coalesce(p_transfer_at,now()),
     'financial_voucher',v_voucher_id,'انتقال به حساب دیگر',auth.uid()),
    (p_tenant_id,p_to_cash_account_id,'in',v_amount,coalesce(p_transfer_at,now()),
     'financial_voucher',v_voucher_id,'دریافت انتقال داخلی',auth.uid());

  v_lines:=jsonb_build_array(
    jsonb_build_object('account_id',v_to_chart,'debit',v_amount,'credit',0,
      'cash_account_id',p_to_cash_account_id,'memo','ورود انتقال داخلی'),
    jsonb_build_object('account_id',v_from_chart,'debit',0,'credit',v_amount,
      'cash_account_id',p_from_cash_account_id,'memo','خروج انتقال داخلی')
  );

  perform public.post_balanced_journal_entry(
    p_tenant_id,coalesce(p_transfer_at::date,current_date),
    'انتقال داخلی - سند '||v_voucher_id::text,v_lines,
    'financial_voucher',v_voucher_id,null,
    case when v_key is null then null else 'cash-transfer:'||v_key end
  );
  return v_voucher_id;
end;
$function$;

revoke all on function public.record_internal_cash_transfer(uuid,uuid,uuid,numeric,timestamptz,text,text) from public;
grant execute on function public.record_internal_cash_transfer(uuid,uuid,uuid,numeric,timestamptz,text,text) to authenticated;
