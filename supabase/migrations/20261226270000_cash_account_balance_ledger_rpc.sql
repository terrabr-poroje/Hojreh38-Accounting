create or replace function public.get_cash_account_balances(p_tenant_id uuid)
returns table(cash_account_id uuid,account_name text,account_type text,opening_balance numeric,current_balance numeric,chart_account_id uuid)
language sql security invoker set search_path=public,private,pg_temp
as $function$
 select ca.id,ca.name,ca.account_type,ca.opening_balance,
   round(ca.opening_balance+coalesce(sum(case when ct.transaction_type='in' then ct.amount else -ct.amount end),0),2),
   ca.chart_account_id
 from public.cash_accounts ca
 left join public.cash_transactions ct on ct.cash_account_id=ca.id and ct.tenant_id=ca.tenant_id
 where ca.tenant_id=p_tenant_id and ca.is_active
 group by ca.id,ca.name,ca.account_type,ca.opening_balance,ca.chart_account_id
 order by ca.name
$function$;
revoke all on function public.get_cash_account_balances(uuid) from public;
grant execute on function public.get_cash_account_balances(uuid) to authenticated;
