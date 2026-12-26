-- 2210 was introduced by an intermediate check-accounting draft.
-- The final check lifecycle uses 2400; retain the unused code but disable posting.
update public.chart_of_accounts ca
set is_active=false,allow_posting=false
where ca.account_code='2210'
  and exists(select 1 from public.tenants t where t.id=ca.tenant_id)
  and not exists(select 1 from public.journal_lines jl where jl.account_id=ca.id);
