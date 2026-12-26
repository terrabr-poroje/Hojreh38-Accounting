-- Idempotency keys are internal server-side coordination data.
-- Clients must use the authenticated RPCs, never access this table directly.
revoke all on table public.document_idempotency from anon, authenticated;
grant all on table public.document_idempotency to service_role;
