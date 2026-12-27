alter function public.update_consignment_expense(uuid,uuid,text,numeric,text,text,uuid,timestamptz,text,text,text)
  set schema private;
alter function private.update_consignment_expense(uuid,uuid,text,numeric,text,text,uuid,timestamptz,text,text,text)
  rename to update_consignment_expense_internal;

revoke all on function private.update_consignment_expense_internal(uuid,uuid,text,numeric,text,text,uuid,timestamptz,text,text,text) from public,anon;
grant execute on function private.update_consignment_expense_internal(uuid,uuid,text,numeric,text,text,uuid,timestamptz,text,text,text) to authenticated;

create or replace function public.update_consignment_expense(
 p_tenant_id uuid,p_expense_id uuid,p_expense_type text,p_amount numeric,p_paid_by text,p_charged_to text,
 p_cash_account_id uuid,p_incurred_at timestamptz,p_receipt_no text,p_notes text,p_idempotency_key text
) returns uuid
language sql
security invoker
set search_path=public,private,pg_temp
as $function$
  select private.update_consignment_expense_internal(
    p_tenant_id,p_expense_id,p_expense_type,p_amount,p_paid_by,p_charged_to,
    p_cash_account_id,p_incurred_at,p_receipt_no,p_notes,p_idempotency_key
  );
$function$;

revoke all on function public.update_consignment_expense(uuid,uuid,text,numeric,text,text,uuid,timestamptz,text,text,text) from public,anon;
grant execute on function public.update_consignment_expense(uuid,uuid,text,numeric,text,text,uuid,timestamptz,text,text,text) to authenticated;
