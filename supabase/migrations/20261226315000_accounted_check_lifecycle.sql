insert into public.chart_of_accounts(
 tenant_id,account_code,account_name,parent_id,account_class,normal_balance,allow_posting,is_system,is_active
)
select t.id,'1210','اسناد دریافتنی',p.id,'asset','debit',true,true,true
from public.tenants t join public.chart_of_accounts p on p.tenant_id=t.id and p.account_code='1200'
on conflict(tenant_id,account_code) do nothing;

insert into public.chart_of_accounts(
 tenant_id,account_code,account_name,parent_id,account_class,normal_balance,allow_posting,is_system,is_active
)
select t.id,'2210','چک‌های پرداختنی',p.id,'liability','credit',true,true,true
from public.tenants t join public.chart_of_accounts p on p.tenant_id=t.id and p.account_code='2000'
on conflict(tenant_id,account_code) do nothing;

create or replace function public.create_check_with_event(
 p_tenant_id uuid,p_check_type text,p_check_number text,p_party_id uuid,p_amount numeric,
 p_bank_name text default null,p_branch_name text default null,p_issue_date date default null,
 p_due_date date default null,p_notes text default null
) returns uuid
language plpgsql
set search_path=public,private,pg_temp
as $$
declare
 v_check_id uuid; v_event_id uuid; v_check_account uuid; v_counter_account uuid;
 v_amount numeric(18,2):=round(coalesce(p_amount,0),2);
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
   or not private.has_tenant_permission(p_tenant_id,'checks','create')
   or not private.has_tenant_permission(p_tenant_id,'journal_entries','create') then
   raise exception 'دسترسی ثبت چک مجاز نیست';
 end if;
 if p_check_type not in ('received','issued') or nullif(trim(p_check_number),'') is null
   or v_amount<=0 or (p_issue_date is not null and p_due_date is not null and p_due_date<p_issue_date) then
   raise exception 'اطلاعات چک معتبر نیست';
 end if;
 if not exists(select 1 from public.parties p where p.id=p_party_id and p.tenant_id=p_tenant_id and p.is_active) then
   raise exception 'طرف حساب چک معتبر نیست';
 end if;
 select id into v_check_account from public.chart_of_accounts
 where tenant_id=p_tenant_id and account_code=case when p_check_type='received' then '1210' else '2210' end and is_active and allow_posting;
 select id into v_counter_account from public.chart_of_accounts
 where tenant_id=p_tenant_id and account_code=case when p_check_type='received' then '1200' else '2300' end and is_active and allow_posting;
 if v_check_account is null or v_counter_account is null then raise exception 'سرفصل حسابداری چک فعال نیست'; end if;

 insert into public.checks(tenant_id,check_type,check_number,bank_name,branch_name,issue_date,due_date,amount,party_id,status,notes,created_by)
 values(p_tenant_id,p_check_type,trim(p_check_number),nullif(trim(p_bank_name),''),nullif(trim(p_branch_name),''),p_issue_date,p_due_date,v_amount,p_party_id,'in_circulation',nullif(trim(p_notes),''),auth.uid())
 returning id into v_check_id;

 insert into public.check_events(tenant_id,check_id,old_status,new_status,event_at,description,related_party_id,created_by)
 values(p_tenant_id,v_check_id,null,'in_circulation',now(),'ثبت اولیه چک',p_party_id,auth.uid())
 returning id into v_event_id;

 perform public.post_balanced_journal_entry(
   p_tenant_id,coalesce(p_issue_date,current_date),
   case when p_check_type='received' then 'ثبت چک دریافتی ' else 'ثبت چک پرداختی ' end||trim(p_check_number),
   case when p_check_type='received' then
     jsonb_build_array(
       jsonb_build_object('account_id',v_check_account,'debit',v_amount,'credit',0,'party_id',p_party_id,'memo','ثبت سند دریافتنی'),
       jsonb_build_object('account_id',v_counter_account,'debit',0,'credit',v_amount,'party_id',p_party_id,'memo','کاهش مطالبات خریدار')
     )
   else
     jsonb_build_array(
       jsonb_build_object('account_id',v_counter_account,'debit',v_amount,'credit',0,'party_id',p_party_id,'memo','ثبت بدهی پرداختنی'),
       jsonb_build_object('account_id',v_check_account,'debit',0,'credit',v_amount,'party_id',p_party_id,'memo','ثبت چک پرداختنی')
     )
   end,
   'check_event',v_event_id,null,null
 );
 return v_check_id;
end;
$$;

drop function if exists public.transition_check_status(uuid,text,text,timestamptz);
create function public.transition_check_status(
 p_check_id uuid,p_new_status text,p_description text default null,
 p_event_at timestamptz default now(),p_cash_account_id uuid default null
) returns void
language plpgsql
set search_path=public,private,pg_temp
as $$
declare
 v_check public.checks%rowtype; v_allowed boolean:=false; v_event_id uuid;
 v_check_account uuid; v_counter_account uuid; v_cash_chart_account uuid;
 v_cash_balance numeric(18,2); v_needs_cash boolean:=false;
 v_lines jsonb; v_amount numeric(18,2); v_description text;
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
   v_allowed:=(v_check.status='in_circulation' and p_new_status in ('collected','bounced','transferred','returned_to_issuer'))
    or (v_check.status='bounced' and p_new_status in ('in_circulation','collected','returned_to_issuer'))
    or (v_check.status='transferred' and p_new_status in ('collected','bounced','returned_to_issuer'));
   v_needs_cash:=p_new_status='collected';
 elsif v_check.check_type='issued' then
   v_allowed:=(v_check.status='in_circulation' and p_new_status in ('paid','bounced','voided'))
    or (v_check.status='bounced' and p_new_status in ('in_circulation','paid','voided'));
   v_needs_cash:=p_new_status='paid';
 end if;
 if not v_allowed then raise exception 'تغییر وضعیت انتخاب‌شده مجاز نیست'; end if;
 if v_needs_cash and p_cash_account_id is null then raise exception 'برای وصول یا پرداخت چک، حساب صندوق/بانک را انتخاب کنید'; end if;
 if not v_needs_cash and p_cash_account_id is not null then raise exception 'انتخاب حساب صندوق/بانک فقط برای وصول یا پرداخت چک مجاز است'; end if;
 if not private.has_tenant_permission(v_check.tenant_id,'journal_entries','create') then raise exception 'مجوز ثبت سند حسابداری چک وجود ندارد'; end if;
 if v_needs_cash and not private.has_tenant_permission(v_check.tenant_id,'cash_transactions','create') then raise exception 'مجوز ثبت گردش صندوق/بانک وجود ندارد'; end if;

 select id into v_check_account from public.chart_of_accounts where tenant_id=v_check.tenant_id
  and account_code=case when v_check.check_type='received' then '1210' else '2210' end and is_active and allow_posting;
 select id into v_counter_account from public.chart_of_accounts where tenant_id=v_check.tenant_id
  and account_code=case when v_check.check_type='received' then '1200' else '2300' end and is_active and allow_posting;
 if v_check_account is null or v_counter_account is null then raise exception 'سرفصل حسابداری چک فعال نیست'; end if;

 if v_needs_cash then
   select ca.chart_account_id into v_cash_chart_account from public.cash_accounts ca
   where ca.id=p_cash_account_id and ca.tenant_id=v_check.tenant_id and ca.is_active and ca.chart_account_id is not null
   for update;
   if v_cash_chart_account is null then raise exception 'حساب صندوق یا بانک معتبر نیست'; end if;
   if v_check.check_type='issued' then
     select round(ca.opening_balance+coalesce(sum(case when ct.transaction_type='in' then ct.amount else -ct.amount end),0),2)
     into v_cash_balance from public.cash_accounts ca left join public.cash_transactions ct
       on ct.cash_account_id=ca.id and ct.tenant_id=ca.tenant_id
     where ca.id=p_cash_account_id and ca.tenant_id=v_check.tenant_id group by ca.id;
     if coalesce(v_cash_balance,0)<v_check.amount then raise exception 'موجودی حساب برای پرداخت چک کافی نیست'; end if;
   end if;
 end if;

 insert into public.check_events(tenant_id,check_id,old_status,new_status,event_at,description,related_party_id,created_by)
 values(v_check.tenant_id,p_check_id,v_check.status,p_new_status,coalesce(p_event_at,now()),nullif(trim(p_description),''),v_check.party_id,auth.uid())
 returning id into v_event_id;
 update public.checks set status=p_new_status,updated_at=now() where id=p_check_id and tenant_id=v_check.tenant_id;

 v_amount:=round(v_check.amount,2);
 v_description:='تغییر وضعیت چک '||v_check.check_number||' به '||p_new_status;

 if v_needs_cash then
   insert into public.cash_transactions(tenant_id,cash_account_id,transaction_type,amount,transaction_at,source_type,source_id,description,created_by)
   values(v_check.tenant_id,p_cash_account_id,case when v_check.check_type='received' then 'in' else 'out' end,
    v_amount,coalesce(p_event_at,now()),case when v_check.check_type='received' then 'check_collection' else 'check_payment' end,p_check_id,v_description,auth.uid());
   v_lines:=case when v_check.check_type='received' then
     jsonb_build_array(
       jsonb_build_object('account_id',v_cash_chart_account,'debit',v_amount,'credit',0,'cash_account_id',p_cash_account_id,'party_id',v_check.party_id,'memo','وصول چک به حساب بانکی'),
       jsonb_build_object('account_id',v_check_account,'debit',0,'credit',v_amount,'party_id',v_check.party_id,'memo','تسویه اسناد دریافتنی')
     )
   else
     jsonb_build_array(
       jsonb_build_object('account_id',v_check_account,'debit',v_amount,'credit',0,'party_id',v_check.party_id,'memo','تسویه چک پرداختنی'),
       jsonb_build_object('account_id',v_cash_chart_account,'debit',0,'credit',v_amount,'cash_account_id',p_cash_account_id,'party_id',v_check.party_id,'memo','پرداخت از صندوق/بانک')
     )
   end;
 elsif (v_check.check_type='received' and v_check.status='bounced' and p_new_status in ('in_circulation','collected'))
    or (v_check.check_type='issued' and v_check.status='bounced' and p_new_status in ('in_circulation','paid')) then
   v_lines:=case when v_check.check_type='received' then
     jsonb_build_array(
       jsonb_build_object('account_id',v_check_account,'debit',v_amount,'credit',0,'party_id',v_check.party_id,'memo','برگشت چک دریافتی به اسناد دریافتنی'),
       jsonb_build_object('account_id',v_counter_account,'debit',0,'credit',v_amount,'party_id',v_check.party_id,'memo','کاهش مجدد مطالبات')
     )
   else
     jsonb_build_array(
       jsonb_build_object('account_id',v_counter_account,'debit',v_amount,'credit',0,'party_id',v_check.party_id,'memo','بازگشت بدهی چک پرداختنی'),
       jsonb_build_object('account_id',v_check_account,'debit',0,'credit',v_amount,'party_id',v_check.party_id,'memo','بازگشت چک پرداختنی')
     )
   end;
 elsif (v_check.check_type='received' and p_new_status in ('bounced','returned_to_issuer') and v_check.status<>'bounced')
    or (v_check.check_type='issued' and p_new_status in ('bounced','voided') and v_check.status<>'bounced') then
   v_lines:=case when v_check.check_type='received' then
     jsonb_build_array(
       jsonb_build_object('account_id',v_counter_account,'debit',v_amount,'credit',0,'party_id',v_check.party_id,'memo','بازگشت مطالبه پس از برگشت چک'),
       jsonb_build_object('account_id',v_check_account,'debit',0,'credit',v_amount,'party_id',v_check.party_id,'memo','حذف اسناد دریافتنی برگشتی')
     )
   else
     jsonb_build_array(
       jsonb_build_object('account_id',v_check_account,'debit',v_amount,'credit',0,'party_id',v_check.party_id,'memo','ابطال چک پرداختنی'),
       jsonb_build_object('account_id',v_counter_account,'debit',0,'credit',v_amount,'party_id',v_check.party_id,'memo','بازگشت بدهی به طرف حساب')
     )
   end;
 end if;

 if v_lines is not null then
   perform public.post_balanced_journal_entry(v_check.tenant_id,coalesce(p_event_at::date,current_date),v_description,
    v_lines,'check_event',v_event_id,null,null);
 end if;
end;
$$;

revoke all on function public.create_check_with_event(uuid,text,text,uuid,numeric,text,text,date,date,text) from public,anon;
grant execute on function public.create_check_with_event(uuid,text,text,uuid,numeric,text,text,date,date,text) to authenticated;
revoke all on function public.transition_check_status(uuid,text,text,timestamptz,uuid) from public,anon;
grant execute on function public.transition_check_status(uuid,text,text,timestamptz,uuid) to authenticated;
