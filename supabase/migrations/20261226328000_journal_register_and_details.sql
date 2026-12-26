create or replace function public.get_journal_register(
 p_tenant_id uuid,p_from date default null,p_to date default null
) returns table(
 journal_entry_id uuid,entry_no bigint,entry_date date,description text,source_type text,
 total_debit numeric,total_credit numeric,line_count bigint,created_at timestamptz
) language plpgsql
set search_path=public,private,pg_temp
as $$
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
   or not private.has_tenant_permission(p_tenant_id,'journal_entries','read')
   or not private.has_tenant_permission(p_tenant_id,'journal_lines','read') then
  raise exception 'دسترسی مشاهده دفتر روزنامه مجاز نیست';
 end if;
 if p_from is not null and p_to is not null and p_to<p_from then raise exception 'بازه تاریخ معتبر نیست'; end if;
 return query
 select je.id,je.entry_no,je.entry_date,je.description,je.source_type,
  coalesce(sum(jl.debit),0)::numeric,coalesce(sum(jl.credit),0)::numeric,
  count(jl.id),je.created_at
 from public.journal_entries je
 left join public.journal_lines jl on jl.journal_entry_id=je.id and jl.tenant_id=je.tenant_id
 where je.tenant_id=p_tenant_id and je.status='posted'
   and (p_from is null or je.entry_date>=p_from) and (p_to is null or je.entry_date<=p_to)
 group by je.id,je.entry_no,je.entry_date,je.description,je.source_type,je.created_at
 order by je.entry_date desc,je.entry_no desc;
end;
$$;

create or replace function public.get_journal_entry_lines(
 p_tenant_id uuid,p_journal_entry_id uuid
) returns table(
 line_no integer,account_code text,account_name text,party_name text,
 debit numeric,credit numeric,memo text
) language plpgsql
set search_path=public,private,pg_temp
as $$
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
   or not private.has_tenant_permission(p_tenant_id,'journal_entries','read')
   or not private.has_tenant_permission(p_tenant_id,'journal_lines','read') then
  raise exception 'دسترسی مشاهده جزئیات سند روزنامه مجاز نیست';
 end if;
 if not exists(select 1 from public.journal_entries je where je.id=p_journal_entry_id and je.tenant_id=p_tenant_id and je.status='posted') then
  raise exception 'سند روزنامه متعلق به این حجره یا ثبت‌شده نیست';
 end if;
 return query
 select jl.line_no,ca.account_code,ca.account_name,p.display_name,jl.debit,jl.credit,jl.memo
 from public.journal_lines jl
 join public.chart_of_accounts ca on ca.id=jl.account_id and ca.tenant_id=jl.tenant_id
 left join public.parties p on p.id=jl.party_id and p.tenant_id=jl.tenant_id
 where jl.tenant_id=p_tenant_id and jl.journal_entry_id=p_journal_entry_id
 order by jl.line_no;
end;
$$;

revoke all on function public.get_journal_register(uuid,date,date) from public,anon;
grant execute on function public.get_journal_register(uuid,date,date) to authenticated;
revoke all on function public.get_journal_entry_lines(uuid,uuid) from public,anon;
grant execute on function public.get_journal_entry_lines(uuid,uuid) to authenticated;
