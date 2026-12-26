-- The final lifecycle uses reopen_consignment_clearance, which sets the guarded audit context.
drop function if exists public.reopen_consignment(uuid,text);
