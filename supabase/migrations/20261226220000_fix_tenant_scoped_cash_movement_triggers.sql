create or replace function public.record_settlement_cash()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.cash_account_id is not null then
    if not exists (
      select 1 from public.cash_accounts ca
      where ca.id = new.cash_account_id
        and ca.tenant_id = new.tenant_id
        and ca.is_active = true
    ) then
      raise exception 'حساب صندوق یا بانک معتبر و فعال نیست';
    end if;

    insert into public.cash_transactions(
      tenant_id, cash_account_id, transaction_type, amount, transaction_at,
      source_type, source_id, description, created_by
    )
    values (
      new.tenant_id, new.cash_account_id,
      case when new.direction = 'pay_to_party' then 'out' else 'in' end,
      new.amount, new.paid_at, 'settlement', new.id,
      case when new.direction = 'pay_to_party' then 'پرداخت به طرف حساب' else 'دریافت از طرف حساب' end,
      new.created_by
    );
  end if;
  return new;
end;
$function$;

create or replace function public.sync_consignment_expense_cash()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if tg_op in ('UPDATE','DELETE') then
    delete from public.cash_transactions
    where tenant_id = old.tenant_id
      and source_type = 'consignment_expense'
      and source_id = old.id;
  end if;

  if tg_op in ('INSERT','UPDATE')
     and new.paid_by = 'shop'
     and new.cash_account_id is not null then
    if not exists (
      select 1 from public.cash_accounts ca
      where ca.id = new.cash_account_id
        and ca.tenant_id = new.tenant_id
        and ca.is_active = true
    ) then
      raise exception 'حساب صندوق یا بانک معتبر و فعال نیست';
    end if;

    insert into public.cash_transactions(
      tenant_id, cash_account_id, transaction_type, amount, transaction_at,
      source_type, source_id, description, created_by
    )
    values (
      new.tenant_id, new.cash_account_id, 'out', new.amount, new.incurred_at,
      'consignment_expense', new.id,
      'پرداخت هزینه محموله: ' || new.expense_type, new.created_by
    );
  end if;

  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$function$;