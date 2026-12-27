create or replace function public.get_profit_and_loss(p_tenant_id uuid,p_from date default null,p_to date default null)
returns table(account_id uuid,account_code text,account_name text,account_class text,debit numeric,credit numeric,net_amount numeric)
language plpgsql security invoker set search_path=public,private,pg_temp
as $function$
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
  or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
  or not private.has_tenant_permission(p_tenant_id,'chart_of_accounts','read')
  or not private.has_tenant_permission(p_tenant_id,'journal_entries','read')
  or not private.has_tenant_permission(p_tenant_id,'journal_lines','read') then
  raise exception 'دسترسی مشاهده صورت سود و زیان مجاز نیست';
 end if;
 if p_from is not null and p_to is not null and p_to<p_from then raise exception 'بازه تاریخ معتبر نیست'; end if;
 return query
 select ca.id,ca.account_code,ca.account_name,ca.account_class,
  coalesce(sum(case when je.id is not null then jl.debit else 0 end),0)::numeric,
  coalesce(sum(case when je.id is not null then jl.credit else 0 end),0)::numeric,
  case when ca.account_class='revenue'
   then coalesce(sum(case when je.id is not null then jl.credit-jl.debit else 0 end),0)::numeric
   else coalesce(sum(case when je.id is not null then jl.debit-jl.credit else 0 end),0)::numeric end
 from public.chart_of_accounts ca
 left join public.journal_lines jl on jl.account_id=ca.id and jl.tenant_id=ca.tenant_id
 left join public.journal_entries je on je.id=jl.journal_entry_id and je.tenant_id=jl.tenant_id and je.status='posted'
  and (p_from is null or je.entry_date>=p_from) and (p_to is null or je.entry_date<=p_to)
 where ca.tenant_id=p_tenant_id and ca.is_active and ca.account_class in ('revenue','expense')
 group by ca.id,ca.account_code,ca.account_name,ca.account_class
 having coalesce(sum(case when je.id is not null then jl.debit else 0 end),0)<>0
  or coalesce(sum(case when je.id is not null then jl.credit else 0 end),0)<>0
 order by ca.account_code;
end;
$function$;

create or replace function public.get_balance_sheet(p_tenant_id uuid,p_as_of date default current_date)
returns table(account_id uuid,account_code text,account_name text,account_class text,balance numeric)
language plpgsql security invoker set search_path=public,private,pg_temp
as $function$
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
  or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
  or not private.has_tenant_permission(p_tenant_id,'chart_of_accounts','read')
  or not private.has_tenant_permission(p_tenant_id,'journal_entries','read')
  or not private.has_tenant_permission(p_tenant_id,'journal_lines','read') then
  raise exception 'دسترسی مشاهده ترازنامه مجاز نیست';
 end if;
 return query
 with balances as (
  select ca.id,ca.account_code,ca.account_name,ca.account_class,
   case when ca.account_class='asset'
    then coalesce(sum(case when je.id is not null then jl.debit-jl.credit else 0 end),0)::numeric
    else coalesce(sum(case when je.id is not null then jl.credit-jl.debit else 0 end),0)::numeric end balance
  from public.chart_of_accounts ca
  left join public.journal_lines jl on jl.account_id=ca.id and jl.tenant_id=ca.tenant_id
  left join public.journal_entries je on je.id=jl.journal_entry_id and je.tenant_id=jl.tenant_id
   and je.status='posted' and je.entry_date<=p_as_of
  where ca.tenant_id=p_tenant_id and ca.is_active and ca.account_class in ('asset','liability','equity')
  group by ca.id,ca.account_code,ca.account_name,ca.account_class
 ), earnings as (
  select coalesce(sum(case when ca.account_class='revenue' then jl.credit-jl.debit else jl.debit-jl.credit end),0)::numeric amount
  from public.chart_of_accounts ca
  join public.journal_lines jl on jl.account_id=ca.id and jl.tenant_id=ca.tenant_id
  join public.journal_entries je on je.id=jl.journal_entry_id and je.tenant_id=jl.tenant_id and je.status='posted' and je.entry_date<=p_as_of
  where ca.tenant_id=p_tenant_id and ca.is_active and ca.account_class in ('revenue','expense')
 )
 select b.id,b.account_code,b.account_name,b.account_class,b.balance from balances b where b.balance<>0
 union all
 select null::uuid,'RETAINED-EARNINGS','سود (زیان) انباشته محاسباتی','equity',e.amount from earnings e where e.amount<>0
 order by 2;
end;
$function$;
revoke all on function public.get_profit_and_loss(uuid,date,date) from public;
grant execute on function public.get_profit_and_loss(uuid,date,date) to authenticated;
revoke all on function public.get_balance_sheet(uuid,date) from public;
grant execute on function public.get_balance_sheet(uuid,date) to authenticated;
