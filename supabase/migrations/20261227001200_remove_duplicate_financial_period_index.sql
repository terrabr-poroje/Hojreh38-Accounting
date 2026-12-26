-- Keep the unique constraint-backed index and remove its identical standalone duplicate.
drop index if exists public.uq_financial_periods_tenant_name;
