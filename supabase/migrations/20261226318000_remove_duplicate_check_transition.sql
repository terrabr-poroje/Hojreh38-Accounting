-- Keep one authoritative check transition RPC. The four-argument function uses checks.cash_account_id,
-- which is selected at check creation and is part of the idempotent check record.
drop function if exists public.transition_check_status(uuid,text,text,timestamptz,uuid);
