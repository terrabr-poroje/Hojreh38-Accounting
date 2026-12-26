create or replace function private.guard_cash_transaction_against_closed_day()
returns trigger language plpgsql security definer set search_path='' as $function$
declare v_account_tenant uuid;v_active boolean;v_closed_date date;v_cutoff timestamptz;
begin
 select ca.tenant_id,ca.is_active into v_account_tenant,v_active from public.cash_accounts ca where ca.id=new.cash_account_id for update;
 if not found or v_account_tenant<>new.tenant_id or not v_active then raise exception 'حساب نقدی تراکنش معتبر یا فعال نیست'; end if;
 select max(cc.closure_date) into v_closed_date from public.cashbox_closures cc where cc.tenant_id=new.tenant_id and cc.cash_account_id=new.cash_account_id;
 if v_closed_date is not null then
  v_cutoff:=((v_closed_date+1)::timestamp at time zone 'Asia/Tehran');
  if new.transaction_at<v_cutoff then raise exception 'روز مالی این حساب بسته شده است؛ ثبت یا تغییر گردش با تاریخ بسته مجاز نیست'; end if;
 end if;
 return new;
end;$function$;
drop trigger if exists guard_cash_transaction_closed_day on public.cash_transactions;
create trigger guard_cash_transaction_closed_day before insert or update of cash_account_id,tenant_id,transaction_at on public.cash_transactions for each row execute function private.guard_cash_transaction_against_closed_day();
