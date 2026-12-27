create or replace function public.get_cash_account_ledger(
  p_tenant_id uuid,
  p_cash_account_id uuid,
  p_from date default null,
  p_to date default null
)
returns table(
  transaction_at timestamptz,
  transaction_id uuid,
  transaction_type text,
  amount numeric,
  description text,
  opening_balance numeric,
  running_balance numeric,
  source_type text
)
language plpgsql
security invoker
set search_path=public,private,pg_temp
as $$
declare
  v_from timestamptz;
  v_until timestamptz;
begin
  if auth.uid() is null
     or not private.is_tenant_member(p_tenant_id)
     or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
     or not private.has_tenant_permission(p_tenant_id,'cash_accounts','read')
     or not private.has_tenant_permission(p_tenant_id,'cash_transactions','read') then
    raise exception 'دسترسی مشاهده گردش صندوق و بانک مجاز نیست';
  end if;
  if p_cash_account_id is null or not exists(
    select 1 from public.cash_accounts ca where ca.id=p_cash_account_id and ca.tenant_id=p_tenant_id
  ) then
    raise exception 'حساب صندوق یا بانک متعلق به این حجره نیست';
  end if;
  if p_from is not null and p_to is not null and p_to<p_from then
    raise exception 'بازه تاریخ معتبر نیست';
  end if;
  v_from:=case when p_from is null then null else p_from::timestamp at time zone 'Asia/Tehran' end;
  v_until:=case when p_to is null then null else (p_to+1)::timestamp at time zone 'Asia/Tehran' end;

  return query
  with all_rows as (
    select ct.transaction_at,ct.id,ct.transaction_type,ct.amount,ct.description,ct.source_type,ct.created_at
    from public.cash_transactions ct
    where ct.tenant_id=p_tenant_id and ct.cash_account_id=p_cash_account_id
  ),
  opening as (
    select round(ca.opening_balance+coalesce(sum(
      case when a.transaction_type='in' then a.amount else -a.amount end
    ) filter(where v_from is not null and a.transaction_at<v_from),0),2)::numeric opening_balance
    from public.cash_accounts ca
    left join all_rows a on true
    where ca.id=p_cash_account_id and ca.tenant_id=p_tenant_id
    group by ca.id,ca.opening_balance
  ),
  ranged as (
    select a.* from all_rows a
    where (v_from is null or a.transaction_at>=v_from)
      and (v_until is null or a.transaction_at<v_until)
  ),
  output_rows as (
    select r.transaction_at,r.id transaction_id,r.transaction_type,r.amount,r.description,o.opening_balance,
      round(o.opening_balance+sum(case when r.transaction_type='in' then r.amount else -r.amount end)
        over(order by r.transaction_at,r.created_at,r.id rows between unbounded preceding and current row),2) running_balance,
      r.source_type,r.created_at,false synthetic
    from ranged r cross join opening o
    union all
    select v_from,null::uuid,null::text,0::numeric,'مانده ابتدای دوره',o.opening_balance,o.opening_balance,
      'opening'::text,v_from,true
    from opening o where v_from is not null
  )
  select x.transaction_at,x.transaction_id,x.transaction_type,x.amount,x.description,x.opening_balance,x.running_balance,x.source_type
  from output_rows x
  order by x.transaction_at,x.synthetic desc,x.created_at,x.transaction_id;
end;
$$;

revoke all on function public.get_cash_account_ledger(uuid,uuid,date,date) from public;
grant execute on function public.get_cash_account_ledger(uuid,uuid,date,date) to authenticated;