CREATE OR REPLACE FUNCTION public.record_consignment_owner_settlement(p_consignment_id uuid, p_parts jsonb, p_paid_at timestamp with time zone DEFAULT now(), p_notes text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
declare
  v_consignment public.consignments%rowtype;
  v_tenant_id uuid;
  v_total_due numeric(18,2) := 0;
  v_total_paid numeric(18,2) := 0;
  v_sales_net numeric(18,2) := 0;
  v_commission numeric(18,2) := 0;
  v_owner_expenses numeric(18,2) := 0;
  v_prior_paid numeric(18,2) := 0;
  v_returned_owner_share numeric(18,2) := 0;
  v_part jsonb;
  v_amount numeric(18,2);
  v_method text;
  v_cash_id uuid;
  v_cash_chart_id uuid;
  v_available numeric(18,2);
  v_requested numeric(18,2);
  v_part_no integer := 0;
  v_part_id uuid;
  v_voucher_id uuid;
  v_owner_account uuid;
  v_journal_lines jsonb := '[]'::jsonb;
  v_key text := nullif(trim(p_idempotency_key),'');
begin
  if auth.uid() is null or p_consignment_id is null
     or jsonb_typeof(p_parts)<>'array' or jsonb_array_length(p_parts)=0 then
    raise exception 'اطلاعات تسویه معتبر نیست';
  end if;

  select * into v_consignment from public.consignments
  where id=p_consignment_id for update;
  if not found then raise exception 'بارنامه پیدا نشد'; end if;
  v_tenant_id := v_consignment.tenant_id;

  if not private.is_tenant_member(v_tenant_id)
     or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=v_tenant_id and sp.is_active)
     or not private.has_tenant_permission(v_tenant_id,'settlements','create')
     or not private.has_tenant_permission(v_tenant_id,'financial_vouchers','create')
     or not private.has_tenant_permission(v_tenant_id,'journal_entries','create') then
    raise exception 'دسترسی ثبت تسویه مجاز نیست';
  end if;

  if v_consignment.status in ('cancelled') then raise exception 'بارنامه لغوشده قابل تسویه نیست'; end if;
  if v_key is not null then
    perform pg_advisory_xact_lock(hashtextextended(v_tenant_id::text||':owner-settlement:'||v_key,0));
    select id into v_voucher_id from public.financial_vouchers
    where tenant_id=v_tenant_id and idempotency_key=v_key;
    if v_voucher_id is not null then return v_voucher_id; end if;
  end if;

  for v_cash_id in
    select ca.id from public.cash_accounts ca
    join (select distinct (value->>'cash_account_id')::uuid id from jsonb_array_elements(p_parts)) x on x.id=ca.id
    where ca.tenant_id=v_tenant_id and ca.is_active
    order by ca.id for update of ca
  loop null; end loop;

  select
    coalesce(sum(round(cs.gross_amount-cs.discount_amount,2)),0),
    coalesce(sum(case when cs.commission_percent_rate>0
      then round((cs.gross_amount-cs.discount_amount)*cs.commission_percent_rate/100,2)
      else round(cs.weight_kg*cs.commission_per_kg+cs.units*cs.commission_per_unit,2) end),0)
  into v_sales_net,v_commission
  from public.consignment_sales cs
  where cs.tenant_id=v_tenant_id and cs.consignment_id=p_consignment_id and cs.status='posted';

  select coalesce(sum(ce.amount),0) into v_owner_expenses
  from public.consignment_expenses ce
  where ce.tenant_id=v_tenant_id and ce.consignment_id=p_consignment_id and ce.charged_to='owner' and ce.paid_by='shop';

  select coalesce(sum(s.amount),0) into v_prior_paid
  from public.settlements s
  where s.tenant_id=v_tenant_id and s.consignment_id=p_consignment_id
    and s.party_id=v_consignment.owner_party_id and s.direction='pay_to_party';

  select coalesce(sum(srl.amount - case when cs.commission_percent_rate>0
      then round(srl.amount*cs.commission_percent_rate/100,2)
      else round(srl.weight_kg*cs.commission_per_kg+srl.quantity*cs.commission_per_unit,2) end),0)
  into v_returned_owner_share
  from public.sales_return_lines srl
  join public.sales_returns sr on sr.id=srl.return_id and sr.tenant_id=srl.tenant_id
  join public.sales_line_allocations sla on sla.id=srl.source_allocation_id and sla.tenant_id=srl.tenant_id
  join public.consignment_items ci on ci.id=sla.consignment_item_id and ci.tenant_id=sla.tenant_id
  join public.sales_invoice_lines sil on sil.id=srl.invoice_line_id and sil.tenant_id=srl.tenant_id
  join public.consignment_sales cs on cs.invoice_id=sr.invoice_id and cs.invoice_line_no=sil.line_no
    and cs.consignment_item_id=ci.id and cs.tenant_id=sr.tenant_id and cs.status='posted'
  where sr.tenant_id=v_tenant_id and sr.status='posted' and cs.consignment_id=p_consignment_id;

  v_total_due := round(v_sales_net-v_commission-v_owner_expenses-v_prior_paid-v_returned_owner_share,2);
  if v_total_due<=0 then raise exception 'مانده قابل پرداخت صاحب بار وجود ندارد'; end if;

  for v_part in select value from jsonb_array_elements(p_parts)
  loop
    v_amount := round(coalesce((v_part->>'amount')::numeric,0),2);
    v_method := v_part->>'payment_method';
    v_cash_id := nullif(v_part->>'cash_account_id','')::uuid;
    if v_amount<=0 or v_method not in ('cash','pos','bank_transfer','other') or v_cash_id is null then
      raise exception 'هر جزء پرداخت باید مبلغ مثبت، روش معتبر و حساب صندوق/بانک داشته باشد';
    end if;
    select ca.chart_account_id into v_cash_chart_id
    from public.cash_accounts ca
    where ca.id=v_cash_id and ca.tenant_id=v_tenant_id and ca.is_active and ca.chart_account_id is not null;
    if v_cash_chart_id is null then raise exception 'حساب پرداخت فعال یا متصل به سرفصل نیست'; end if;
    v_total_paid := v_total_paid+v_amount;
  end loop;

  if v_total_paid>v_total_due then raise exception 'مبلغ تسویه از مانده قابل پرداخت بیشتر است'; end if;

  for v_cash_id,v_requested in
    select (value->>'cash_account_id')::uuid,sum((value->>'amount')::numeric)
    from jsonb_array_elements(p_parts)
    group by (value->>'cash_account_id')::uuid
    order by (value->>'cash_account_id')::uuid
  loop
    select round(ca.opening_balance+coalesce((select sum(case when ct.transaction_type='in' then ct.amount else -ct.amount end)
      from public.cash_transactions ct where ct.cash_account_id=ca.id and ct.tenant_id=ca.tenant_id),0),2)
    into v_available from public.cash_accounts ca
    where ca.id=v_cash_id and ca.tenant_id=v_tenant_id and ca.is_active;
    if coalesce(v_available,0)<coalesce(v_requested,0) then
      raise exception 'موجودی حساب تسویه کافی نیست؛ مانده فعلی: %، مبلغ درخواستی: %',v_available,v_requested;
    end if;
  end loop;

  select id into v_owner_account from public.chart_of_accounts
  where tenant_id=v_tenant_id and account_code='2100' and is_active and allow_posting;
  if v_owner_account is null then raise exception 'سرفصل بستانکاری صاحبان بار فعال نیست'; end if;

  insert into public.financial_vouchers(
    tenant_id,voucher_type,voucher_date,party_id,description,total_amount,status,
    source_document_type,created_by,posted_by,posted_at,idempotency_key
  ) values (
    v_tenant_id,'payment',coalesce(p_paid_at,now()),v_consignment.owner_party_id,
    coalesce(nullif(trim(p_notes),''),'تسویه صاحب بار - بارنامه '||v_consignment.consignment_no),
    v_total_paid,'posted','consignment_settlement',auth.uid(),auth.uid(),now(),v_key
  ) returning id into v_voucher_id;

  v_journal_lines := jsonb_build_array(jsonb_build_object(
    'account_id',v_owner_account,'debit',v_total_paid,'credit',0,
    'party_id',v_consignment.owner_party_id,'consignment_id',p_consignment_id,
    'memo','کاهش بدهی صاحب بار بابت تسویه'
  ));

  for v_part in select value from jsonb_array_elements(p_parts)
  loop
    v_part_no:=v_part_no+1;
    v_amount:=round((v_part->>'amount')::numeric,2);
    v_method:=v_part->>'payment_method';
    v_cash_id:=(v_part->>'cash_account_id')::uuid;

    insert into public.financial_voucher_parts(
      tenant_id,voucher_id,part_no,flow_direction,payment_method,cash_account_id,
      amount,reference_number,notes
    ) values (
      v_tenant_id,v_voucher_id,v_part_no,'outflow',v_method,v_cash_id,v_amount,
      nullif(trim(v_part->>'reference_number'),''),
      nullif(trim(v_part->>'notes'),'')
    ) returning id into v_part_id;

    insert into public.settlements(
      tenant_id,party_id,consignment_id,amount,direction,paid_at,payment_method,
      reference_no,cash_account_id,notes,created_by,voucher_id,voucher_part_id
    ) values (
      v_tenant_id,v_consignment.owner_party_id,p_consignment_id,v_amount,'pay_to_party',
      coalesce(p_paid_at,now()),v_method,
      nullif(trim(v_part->>'reference_number'),''),v_cash_id,
      coalesce(nullif(trim(v_part->>'notes'),''),nullif(trim(p_notes),'')),
      auth.uid(),v_voucher_id,v_part_id
    );

    select ca.chart_account_id into v_cash_chart_id
    from public.cash_accounts ca where ca.id=v_cash_id and ca.tenant_id=v_tenant_id and ca.is_active;

    v_journal_lines:=v_journal_lines||jsonb_build_array(jsonb_build_object(
      'account_id',v_cash_chart_id,'debit',0,'credit',v_amount,
      'cash_account_id',v_cash_id,'memo','پرداخت به صاحب بار'
    ));
  end loop;

  perform public.post_balanced_journal_entry(
    v_tenant_id,coalesce(p_paid_at::date,current_date),
    'ثبت تسویه صاحب بار - سند '||v_voucher_id::text,
    v_journal_lines,'financial_voucher',v_voucher_id,null,
    case when v_key is null then null else 'owner-settlement:'||v_key end
  );

  return v_voucher_id;
end;
$function$
