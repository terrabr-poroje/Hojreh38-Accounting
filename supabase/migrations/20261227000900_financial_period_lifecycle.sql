alter table public.financial_periods
 add column if not exists close_note text,
 add column if not exists reopened_at timestamptz,
 add column if not exists reopened_by uuid,
 add column if not exists reopen_reason text;

create unique index if not exists uq_financial_periods_tenant_name
 on public.financial_periods(tenant_id,period_name);

create or replace function public.guard_financial_period_mutations()
returns trigger language plpgsql
set search_path = public, private, pg_temp
as $$
begin
 if tg_op='INSERT' then
  if new.status<>'open' or new.closed_at is not null or new.closed_by is not null then
   raise exception 'دوره مالی فقط از وضعیت باز قابل ایجاد است';
  end if;
  if not private.is_tenant_member(new.tenant_id)
    or not private.has_tenant_permission(new.tenant_id,'financial_periods','create') then
   raise exception 'مجوز ایجاد دوره مالی وجود ندارد';
  end if;
  if new.starts_on>new.ends_on then raise exception 'تاریخ شروع دوره نباید بعد از تاریخ پایان باشد'; end if;
  if exists(select 1 from public.financial_periods fp where fp.tenant_id=new.tenant_id
    and daterange(fp.starts_on,fp.ends_on,'[]') && daterange(new.starts_on,new.ends_on,'[]')) then
   raise exception 'بازه دوره مالی با دوره دیگری هم‌پوشانی دارد';
  end if;
  return new;
 end if;

 if new.tenant_id<>old.tenant_id or new.starts_on<>old.starts_on or new.ends_on<>old.ends_on then
  raise exception 'هویت و بازه زمانی دوره مالی پس از ایجاد قابل تغییر نیست';
 end if;
 if old.status='open' and new.status='closed' then
  if current_setting('app.close_financial_period',true) is distinct from 'yes'
    or new.closed_at is null or new.closed_by is null or length(trim(coalesce(new.close_note,'')))<3 then
   raise exception 'بستن دوره فقط از مسیر مجاز و با توضیح انجام می‌شود';
  end if;
 elsif old.status='closed' and new.status='open' then
  if current_setting('app.reopen_financial_period',true) is distinct from 'yes'
    or new.reopened_at is null or new.reopened_by is null or length(trim(coalesce(new.reopen_reason,'')))<5 then
   raise exception 'بازگشایی دوره بسته‌شده فقط با مجوز و علت روشن مجاز است';
  end if;
 elsif new.status is distinct from old.status then
  raise exception 'تغییر وضعیت دوره مالی مجاز نیست';
 end if;
 return new;
end;
$$;

drop trigger if exists trg_guard_financial_period_mutations on public.financial_periods;
create trigger trg_guard_financial_period_mutations
before insert or update on public.financial_periods
for each row execute function public.guard_financial_period_mutations();

create or replace function public.guard_journal_entry_period()
returns trigger language plpgsql
set search_path = public, private, pg_temp
as $$
declare v_tenant uuid; v_date date; v_period public.financial_periods%rowtype;
begin
 if tg_op='DELETE' then
  v_tenant:=old.tenant_id; v_date:=old.entry_date;
 else
  v_tenant:=new.tenant_id; v_date:=new.entry_date;
 end if;
 if not exists(select 1 from public.financial_periods fp where fp.tenant_id=v_tenant) then
  if tg_op='DELETE' then return old; else return new; end if;
 end if;
 select * into v_period from public.financial_periods fp
 where fp.tenant_id=v_tenant and v_date between fp.starts_on and fp.ends_on
 order by fp.starts_on desc limit 1;
 if not found then raise exception 'تاریخ سند خارج از تمام دوره‌های مالی تعریف‌شده است'; end if;
 if v_period.status<>'open' then raise exception 'دوره مالی مربوط به این تاریخ بسته است؛ برای ثبت اصلاحات ابتدا دوره را با مجوز بازگشایی کنید'; end if;
 if tg_op='DELETE' then
  raise exception 'حذف سند روزنامه ممنوع است؛ سند معکوس یا اصلاحی ثبت کنید';
 end if;
 if new.financial_period_id is null then new.financial_period_id:=v_period.id;
 elsif new.financial_period_id<>v_period.id then raise exception 'دوره مالی سند با تاریخ آن همخوانی ندارد'; end if;
 return new;
end;
$$;

drop trigger if exists trg_guard_journal_entry_period on public.journal_entries;
create trigger trg_guard_journal_entry_period
before insert or update of entry_date,financial_period_id,status or delete
on public.journal_entries for each row execute function public.guard_journal_entry_period();

create or replace function public.create_financial_period(
 p_tenant_id uuid,p_period_name text,p_starts_on date,p_ends_on date
) returns uuid language plpgsql
set search_path = public, private, pg_temp
as $$
declare v_id uuid; v_previous uuid;
begin
 if auth.uid() is null or p_tenant_id is null or length(trim(coalesce(p_period_name,'')))<2
   or p_starts_on is null or p_ends_on is null or p_starts_on>p_ends_on then
  raise exception 'نام و بازه دوره مالی معتبر الزامی است';
 end if;
 if not private.is_tenant_member(p_tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
   or not private.has_tenant_permission(p_tenant_id,'financial_periods','create') then
  raise exception 'مجوز ایجاد دوره مالی وجود ندارد';
 end if;
 perform pg_advisory_xact_lock(hashtextextended(p_tenant_id::text||':financial-periods',0));
 if exists(select 1 from public.financial_periods fp where fp.tenant_id=p_tenant_id
   and daterange(fp.starts_on,fp.ends_on,'[]') && daterange(p_starts_on,p_ends_on,'[]')) then
  raise exception 'بازه دوره مالی با دوره دیگری هم‌پوشانی دارد';
 end if;
 select id into v_previous from public.financial_periods
 where tenant_id=p_tenant_id and status='closed' and ends_on=p_starts_on-1
 order by ends_on desc limit 1;
 insert into public.financial_periods(tenant_id,period_name,starts_on,ends_on,status,opening_period_id)
 values(p_tenant_id,trim(p_period_name),p_starts_on,p_ends_on,'open',v_previous)
 returning id into v_id;
 return v_id;
end;
$$;

create or replace function public.close_financial_period(
 p_period_id uuid,p_note text default null
) returns void language plpgsql
set search_path = public, private, pg_temp
as $$
declare v_period public.financial_periods%rowtype;
begin
 if auth.uid() is null or p_period_id is null or length(trim(coalesce(p_note,'')))<3 then
  raise exception 'دوره مالی و توضیح بستن دوره الزامی است';
 end if;
 select * into v_period from public.financial_periods where id=p_period_id for update;
 if not found then raise exception 'دوره مالی پیدا نشد'; end if;
 if not private.is_tenant_member(v_period.tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=v_period.tenant_id and sp.is_active)
   or not private.has_tenant_permission(v_period.tenant_id,'financial_periods','close') then
  raise exception 'مجوز بستن دوره مالی وجود ندارد';
 end if;
 if v_period.status<>'open' then raise exception 'دوره مالی قبلاً بسته شده است'; end if;
 if v_period.ends_on>current_date then raise exception 'تا قبل از پایان بازه دوره، امکان بستن آن وجود ندارد'; end if;
 if exists(select 1 from public.journal_entries je where je.tenant_id=v_period.tenant_id
   and je.entry_date between v_period.starts_on and v_period.ends_on and je.status<>'posted') then
  raise exception 'سند روزنامه پیش‌نویس در دوره وجود دارد؛ ابتدا تعیین تکلیف کنید';
 end if;
 perform set_config('app.close_financial_period','yes',true);
 update public.financial_periods set status='closed',closed_at=now(),closed_by=auth.uid(),close_note=trim(p_note)
 where id=v_period.id and tenant_id=v_period.tenant_id;
end;
$$;

create or replace function public.reopen_financial_period(
 p_period_id uuid,p_reason text
) returns void language plpgsql
set search_path = public, private, pg_temp
as $$
declare v_period public.financial_periods%rowtype;
begin
 if auth.uid() is null or p_period_id is null or length(trim(coalesce(p_reason,'')))<5 then
  raise exception 'دوره مالی و علت روشن برای بازگشایی الزامی است';
 end if;
 select * into v_period from public.financial_periods where id=p_period_id for update;
 if not found then raise exception 'دوره مالی پیدا نشد'; end if;
 if not private.is_tenant_member(v_period.tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=v_period.tenant_id and sp.is_active)
   or not private.has_tenant_permission(v_period.tenant_id,'financial_periods','reopen') then
  raise exception 'مجوز بازگشایی دوره مالی وجود ندارد';
 end if;
 if v_period.status<>'closed' then raise exception 'فقط دوره بسته‌شده قابل بازگشایی است'; end if;
 perform set_config('app.reopen_financial_period','yes',true);
 update public.financial_periods set status='open',closed_at=null,closed_by=null,
  reopened_at=now(),reopened_by=auth.uid(),reopen_reason=trim(p_reason)
 where id=v_period.id and tenant_id=v_period.tenant_id;
end;
$$;

revoke all on function public.create_financial_period(uuid,text,date,date) from public,anon;
revoke all on function public.close_financial_period(uuid,text) from public,anon;
revoke all on function public.reopen_financial_period(uuid,text) from public,anon;
grant execute on function public.create_financial_period(uuid,text,date,date) to authenticated;
grant execute on function public.close_financial_period(uuid,text) to authenticated;
grant execute on function public.reopen_financial_period(uuid,text) to authenticated;
