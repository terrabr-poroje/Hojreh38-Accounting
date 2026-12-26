create or replace function public.get_party_ledger(
 p_tenant_id uuid,p_party_id uuid,p_from date default null,p_to date default null
) returns table(entry_date date,entry_no bigint,journal_entry_id uuid,description text,debit numeric,credit numeric,opening_balance numeric,running_balance numeric,source_type text)
language plpgsql security invoker set search_path=public,private,pg_temp as $function$
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
   or not private.has_tenant_permission(p_tenant_id,'journal_entries','read')
   or not private.has_tenant_permission(p_tenant_id,'journal_lines','read') then
  raise exception 'دسترسی مشاهده گردش حساب اشخاص مجاز نیست';
 end if;
 if not exists(select 1 from public.parties p where p.id=p_party_id and p.tenant_id=p_tenant_id) then raise exception 'شخص متعلق به این حجره نیست'; end if;
 if p_from is not null and p_to is not null and p_to<p_from then raise exception 'بازه تاریخ معتبر نیست'; end if;
 return query
 with all_rows as (
  select je.entry_date,je.entry_no,je.id journal_entry_id,je.description,jl.debit,jl.credit,je.source_type,je.created_at,jl.line_no
  from public.journal_lines jl join public.journal_entries je on je.id=jl.journal_entry_id and je.tenant_id=jl.tenant_id
  where jl.tenant_id=p_tenant_id and jl.party_id=p_party_id and je.status='posted'
 ), opening as (
  select coalesce(sum(debit-credit),0)::numeric opening_balance from all_rows
  where p_from is not null and entry_date<p_from
 ), ranged as (
  select * from all_rows where (p_from is null or entry_date>=p_from) and (p_to is null or entry_date<=p_to)
 )
 select r.entry_date,r.entry_no,r.journal_entry_id,r.description,r.debit,r.credit,o.opening_balance,
   o.opening_balance+sum(r.debit-r.credit) over(order by r.entry_date,r.created_at,r.entry_no,r.line_no rows between unbounded preceding and current row),
   r.source_type
 from ranged r cross join opening o
 order by r.entry_date,r.created_at,r.entry_no,r.line_no;
end;$function$;
revoke all on function public.get_party_ledger(uuid,uuid,date,date) from public;
grant execute on function public.get_party_ledger(uuid,uuid,date,date) to authenticated;
