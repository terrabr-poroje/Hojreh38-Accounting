-- Record split owner settlements as one voucher with linked settlement/cash movements and a balanced journal.
alter table public.settlements
  add column if not exists voucher_id uuid references public.financial_vouchers(id) on delete restrict,
  add column if not exists voucher_part_id uuid references public.financial_voucher_parts(id) on delete restrict;

create index if not exists idx_settlements_voucher_id on public.settlements(voucher_id);
create unique index if not exists uq_settlements_voucher_part on public.settlements(voucher_part_id) where voucher_part_id is not null;

create or replace function public.record_consignment_owner_settlement(
  p_consignment_id uuid,
  p_parts jsonb,
  p_paid_at timestamptz default now(),
  p_notes text default null,
  p_idempotency_key text default null
) returns uuid
language plpgsql
security invoker
set search_path = public, private, pg_temp
as $function$
declare
  v_consignment public.consignments%rowtype;
  v_tenant_id uuid;
  v_total_due numeric(18,2) := 0;
  v_total_paid numeric(18,2) := 0;
  v_sales_net numeric(18,2) := 0;
  v_commission numeric(18,2) := 0;
  v_owner_expenses numeric(18,2) := 0;
  v_prior_paid numeric(18,2) := 0;
  v_part jsonb;
  v_amount numeric(18,2);
  v_method text;
  v_cash_id uuid;
  v_cash_chart_id uuid;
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

  v_total_due := round(v_sales_net-v_commission-v_owner_expenses-v_prior_paid,2);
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
$function$;

revoke all on function public.record_consignment_owner_settlement(uuid,jsonb,timestamptz,text,text) from public;
grant execute on function public.record_consignment_owner_settlement(uuid,jsonb,timestamptz,text,text) to authenticated;
