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

 if tg_op='UPDATE' then
  if old.financial_period_id is not null and exists(
    select 1 from public.financial_periods fp where fp.id=old.financial_period_id and fp.status='closed'
  ) then
   raise exception 'سند متعلق به دوره بسته است و قابل ویرایش یا انتقال به دوره دیگر نیست';
  end if;
  if exists(select 1 from public.financial_periods fp where fp.tenant_id=old.tenant_id
    and old.entry_date between fp.starts_on and fp.ends_on and fp.status='closed') then
   raise exception 'سند متعلق به دوره بسته است و قابل ویرایش یا انتقال به دوره دیگر نیست';
  end if;
 end if;

 if not exists(select 1 from public.financial_periods fp where fp.tenant_id=v_tenant) then
  if tg_op='DELETE' then return old; else return new; end if;
 end if;
 select * into v_period from public.financial_periods fp
 where fp.tenant_id=v_tenant and v_date between fp.starts_on and fp.ends_on
 order by fp.starts_on desc limit 1;
 if not found then raise exception 'تاریخ سند خارج از تمام دوره‌های مالی تعریف‌شده نیست'; end if;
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
before insert or update or delete on public.journal_entries
for each row execute function public.guard_journal_entry_period();
