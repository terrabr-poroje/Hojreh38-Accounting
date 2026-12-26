create or replace function public.get_trial_balance(
 p_tenant_id uuid,p_from date default null,p_to date default null
) returns table(account_id uuid,account_code text,account_name text,account_class text,opening_balance numeric,period_debit numeric,period_credit numeric,closing_balance numeric)
language plpgsql security invoker set search_path=public,private,pg_temp as $function$
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
   or not private.has_tenant_permission(p_tenant_id,'chart_of_accounts','read')
   or not private.has_tenant_permission(p_tenant_id,'journal_entries','read')
   or not private.has_tenant_permission(p_tenant_id,'journal_lines','read') then
  raise exception 'دسترسی مشاهده تراز آزمایشی مجاز نیست';
 end if;
 if p_from is not null and p_to is not null and p_to<p_from then raise exception 'بازه تاریخ معتبر نیست'; end if;
 return query
 with balances as (
  select ca.id,ca.account_code,ca.account_name,ca.account_class,
   coalesce(sum(jl.debit-jl.credit) filter(where p_from is not null and je.entry_date<p_from),0)::numeric opening_balance,
   coalesce(sum(jl.debit) filter(where (p_from is null or je.entry_date>=p_from) and (p_to is null or je.entry_date<=p_to)),0)::numeric period_debit,
   coalesce(sum(jl.credit) filter(where (p_from is null or je.entry_date>=p_from) and (p_to is null or je.entry_date<=p_to)),0)::numeric period_credit
  from public.chart_of_accounts ca
  left join public.journal_lines jl on jl.account_id=ca.id and jl.tenant_id=ca.tenant_id
  left join public.journal_entries je on je.id=jl.journal_entry_id and je.tenant_id=jl.tenant_id and je.status='posted'
  where ca.tenant_id=p_tenant_id and ca.is_active
  group by ca.id,ca.account_code,ca.account_name,ca.account_class
 )
 select b.id,b.account_code,b.account_name,b.account_class,b.opening_balance,b.period_debit,b.period_credit,b.opening_balance+b.period_debit-b.period_credit
 from balances b order by b.account_code;
end;$function$;
revoke all on function public.get_trial_balance(uuid,date,date) from public;
grant execute on function public.get_trial_balance(uuid,date,date) to authenticated;
