drop trigger if exists guard_cash_transaction_closed_day on public.cash_transactions;
create trigger guard_cash_transaction_closed_day before insert or update on public.cash_transactions
for each row execute function private.guard_cash_transaction_against_closed_day();
