-- Secure check registration and status transitions with an append-only event trail.
drop policy if exists check_events_insert on public.check_events;
create policy check_events_insert on public.check_events for insert to authenticated
with check (private.has_tenant_permission(tenant_id,'checks','create') or private.has_tenant_permission(tenant_id,'checks','update'));
create or replace function public.create_check_with_event(
  p_tenant_id uuid,
  p_check_type text,
  p_check_number text,
  p_party_id uuid,
  p_amount numeric,
  p_bank_name text default null,
  p_branch_name text default null,
  p_issue_date date default null,
  p_due_date date default null,
  p_notes text default null
) returns uuid
language plpgsql
security invoker
set search_path = public, private, pg_temp
as $function$
declare
  v_check_id uuid;
begin
  if auth.uid() is null
     or not private.is_tenant_member(p_tenant_id)
     or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
     or not private.has_tenant_permission(p_tenant_id,'checks','create') then
    raise exception 'دسترسی ثبت چک مجاز نیست';
  end if;
  if p_check_type not in ('received','issued')
     or nullif(trim(p_check_number),'') is null
     or p_amount is null or p_amount<=0
     or (p_issue_date is not null and p_due_date is not null and p_due_date<p_issue_date) then
    raise exception 'اطلاعات چک معتبر نیست';
  end if;
  if not exists(select 1 from public.parties p where p.id=p_party_id and p.tenant_id=p_tenant_id and p.is_active) then
    raise exception 'طرف حساب چک معتبر نیست';
  end if;

  insert into public.checks(
    tenant_id,check_type,check_number,bank_name,branch_name,issue_date,due_date,
    amount,party_id,status,notes,created_by
  ) values (
    p_tenant_id,p_check_type,trim(p_check_number),nullif(trim(p_bank_name),''),
    nullif(trim(p_branch_name),''),p_issue_date,p_due_date,p_amount,p_party_id,
    'in_circulation',nullif(trim(p_notes),''),auth.uid()
  ) returning id into v_check_id;

  insert into public.check_events(
    tenant_id,check_id,old_status,new_status,event_at,description,related_party_id,created_by
  ) values (
    p_tenant_id,v_check_id,null,'in_circulation',now(),'ثبت اولیه چک',p_party_id,auth.uid()
  );
  return v_check_id;
end;
$function$;

create or replace function public.transition_check_status(
  p_check_id uuid,
  p_new_status text,
  p_description text default null,
  p_event_at timestamptz default now()
) returns void
language plpgsql
security invoker
set search_path = public, private, pg_temp
as $function$
declare
  v_check public.checks%rowtype;
  v_allowed boolean := false;
begin
  if auth.uid() is null or p_check_id is null or nullif(trim(p_new_status),'') is null then
    raise exception 'اطلاعات تغییر وضعیت چک معتبر نیست';
  end if;

  select * into v_check from public.checks where id=p_check_id for update;
  if not found then raise exception 'چک پیدا نشد'; end if;

  if not private.is_tenant_member(v_check.tenant_id)
     or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=v_check.tenant_id and sp.is_active)
     or not private.has_tenant_permission(v_check.tenant_id,'checks','update') then
    raise exception 'دسترسی تغییر وضعیت چک مجاز نیست';
  end if;

  if v_check.check_type='received' then
    v_allowed := (v_check.status='in_circulation' and p_new_status in ('collected','bounced','transferred','returned_to_issuer'))
      or (v_check.status='bounced' and p_new_status in ('in_circulation','collected','returned_to_issuer'))
      or (v_check.status='transferred' and p_new_status in ('collected','bounced','returned_to_issuer'));
  elsif v_check.check_type='issued' then
    v_allowed := (v_check.status='in_circulation' and p_new_status in ('paid','bounced','voided'))
      or (v_check.status='bounced' and p_new_status in ('in_circulation','paid','voided'));
  end if;

  if not v_allowed then raise exception 'تغییر وضعیت انتخاب‌شده مجاز نیست'; end if;

  update public.checks set status=p_new_status,updated_at=now()
  where id=p_check_id and tenant_id=v_check.tenant_id;

  insert into public.check_events(
    tenant_id,check_id,old_status,new_status,event_at,description,related_party_id,created_by
  ) values (
    v_check.tenant_id,p_check_id,v_check.status,p_new_status,
    coalesce(p_event_at,now()),nullif(trim(p_description),''),v_check.party_id,auth.uid()
  );
end;
$function$;

revoke all on function public.create_check_with_event(uuid,text,text,uuid,numeric,text,text,date,date,text) from public;
grant execute on function public.create_check_with_event(uuid,text,text,uuid,numeric,text,text,date,date,text) to authenticated;
revoke all on function public.transition_check_status(uuid,text,text,timestamptz) from public;
grant execute on function public.transition_check_status(uuid,text,text,timestamptz) to authenticated;
