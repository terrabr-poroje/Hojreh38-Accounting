create or replace function public.post_balanced_journal_entry(
  p_tenant_id uuid,
  p_entry_date date,
  p_description text,
  p_lines jsonb,
  p_source_type text default null,
  p_source_id uuid default null,
  p_financial_period_id uuid default null,
  p_idempotency_key text default null
)
returns uuid
language plpgsql
security invoker
set search_path = public, private, pg_temp
as $function$
declare
  v_entry_id uuid;
  v_line jsonb;
  v_line_no integer := 0;
  v_account public.chart_of_accounts%rowtype;
  v_debit numeric(20,2);
  v_credit numeric(20,2);
  v_total_debit numeric(20,2) := 0;
  v_total_credit numeric(20,2) := 0;
  v_entry_date date := coalesce(p_entry_date, current_date);
  v_period_id uuid := p_financial_period_id;
  v_party_id uuid;
  v_consignment_id uuid;
  v_cash_account_id uuid;
begin
  if auth.uid() is null
     or not private.is_tenant_member(p_tenant_id)
     or not exists (
       select 1 from public.staff_profiles sp
       where sp.user_id = auth.uid()
         and sp.tenant_id = p_tenant_id
         and sp.is_active = true
     )
     or not private.has_tenant_permission(p_tenant_id, 'journal_entries', 'create') then
    raise exception 'دسترسی ثبت سند حسابداری مجاز نیست';
  end if;

  if nullif(trim(p_description), '') is null
     or jsonb_typeof(p_lines) <> 'array'
     or jsonb_array_length(p_lines) < 2 then
    raise exception 'شرح سند و حداقل دو ردیف الزامی است';
  end if;

  if nullif(trim(p_idempotency_key), '') is not null then
    select id into v_entry_id
    from public.journal_entries
    where tenant_id = p_tenant_id
      and idempotency_key = trim(p_idempotency_key);
    if v_entry_id is not null then return v_entry_id; end if;
  end if;

  if v_period_id is not null then
    if not exists (
      select 1 from public.financial_periods fp
      where fp.id = v_period_id
        and fp.tenant_id = p_tenant_id
        and fp.status = 'open'
        and v_entry_date between fp.starts_on and fp.ends_on
    ) then
      raise exception 'دوره مالی انتخاب‌شده باز نیست یا تاریخ سند خارج از محدوده آن است';
    end if;
  else
    select fp.id into v_period_id
    from public.financial_periods fp
    where fp.tenant_id = p_tenant_id
      and fp.status = 'open'
      and v_entry_date between fp.starts_on and fp.ends_on
    order by fp.starts_on desc
    limit 1;
  end if;

  for v_line in select value from jsonb_array_elements(p_lines)
  loop
    v_line_no := v_line_no + 1;
    v_debit := round(coalesce((v_line->>'debit')::numeric, 0), 2);
    v_credit := round(coalesce((v_line->>'credit')::numeric, 0), 2);

    if (v_debit > 0 and v_credit > 0)
       or (v_debit = 0 and v_credit = 0)
       or v_debit < 0 or v_credit < 0 then
      raise exception 'هر ردیف باید فقط بدهکار یا فقط بستانکار باشد';
    end if;

    select * into v_account
    from public.chart_of_accounts ca
    where ca.id = nullif(v_line->>'account_id','')::uuid
      and ca.tenant_id = p_tenant_id
      and ca.is_active = true
      and ca.allow_posting = true;

    if not found then raise exception 'حساب معین معتبر و فعال برای ثبت پیدا نشد'; end if;

    v_party_id := nullif(v_line->>'party_id','')::uuid;
    v_consignment_id := nullif(v_line->>'consignment_id','')::uuid;
    v_cash_account_id := nullif(v_line->>'cash_account_id','')::uuid;

    if v_party_id is not null and not exists (
      select 1 from public.parties p where p.id=v_party_id and p.tenant_id=p_tenant_id
    ) then raise exception 'طرف حساب ردیف متعلق به این حجره نیست'; end if;

    if v_consignment_id is not null and not exists (
      select 1 from public.consignments c where c.id=v_consignment_id and c.tenant_id=p_tenant_id
    ) then raise exception 'بارنامه ردیف متعلق به این حجره نیست'; end if;

    if v_cash_account_id is not null and not exists (
      select 1 from public.cash_accounts ca where ca.id=v_cash_account_id and ca.tenant_id=p_tenant_id and ca.is_active
    ) then raise exception 'حساب صندوق یا بانک ردیف معتبر نیست'; end if;

    v_total_debit := v_total_debit + v_debit;
    v_total_credit := v_total_credit + v_credit;
  end loop;

  if v_total_debit <= 0 or v_total_debit <> v_total_credit then
    raise exception 'جمع بدهکار و بستانکار سند باید برابر و بیشتر از صفر باشد';
  end if;

  insert into public.journal_entries(
    tenant_id, entry_date, description, source_type, source_id,
    status, created_by, posted_by, posted_at, financial_period_id, idempotency_key
  ) values (
    p_tenant_id, v_entry_date, trim(p_description), p_source_type, p_source_id,
    'posted', auth.uid(), auth.uid(), now(), v_period_id,
    nullif(trim(p_idempotency_key), '')
  ) returning id into v_entry_id;

  v_line_no := 0;
  for v_line in select value from jsonb_array_elements(p_lines)
  loop
    v_line_no := v_line_no + 1;
    select * into v_account
    from public.chart_of_accounts ca
    where ca.id = (v_line->>'account_id')::uuid
      and ca.tenant_id = p_tenant_id;

    insert into public.journal_lines(
      journal_entry_id, tenant_id, line_no, account_id, account_code, account_name,
      debit, credit, party_id, consignment_id, cash_account_id, memo,
      source_document_type, source_document_id
    ) values (
      v_entry_id, p_tenant_id, v_line_no, v_account.id, v_account.account_code, v_account.account_name,
      round(coalesce((v_line->>'debit')::numeric,0),2),
      round(coalesce((v_line->>'credit')::numeric,0),2),
      nullif(v_line->>'party_id','')::uuid,
      nullif(v_line->>'consignment_id','')::uuid,
      nullif(v_line->>'cash_account_id','')::uuid,
      nullif(trim(v_line->>'memo'),''),
      p_source_type, p_source_id
    );
  end loop;

  return v_entry_id;
exception
  when unique_violation then
    if nullif(trim(p_idempotency_key), '') is not null then
      select id into v_entry_id
      from public.journal_entries
      where tenant_id = p_tenant_id
        and idempotency_key = trim(p_idempotency_key);
      if v_entry_id is not null then return v_entry_id; end if;
    end if;
    raise;
end;
$function$;

revoke all on function public.post_balanced_journal_entry(uuid,date,text,jsonb,text,uuid,uuid,text) from public;
grant execute on function public.post_balanced_journal_entry(uuid,date,text,jsonb,text,uuid,uuid,text) to authenticated;