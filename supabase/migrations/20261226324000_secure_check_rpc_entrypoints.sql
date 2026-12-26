drop policy if exists checks_insert on public.checks;
drop policy if exists checks_update on public.checks;
drop function if exists public.create_check_with_event(uuid,text,text,uuid,numeric,text,text,date,date,text,uuid,text);
drop function if exists public.transition_check_status(uuid,text,text,timestamptz);
create or replace function private.create_check_with_event(
 p_tenant_id uuid,p_check_type text,p_check_number text,p_party_id uuid,p_amount numeric,
 p_bank_name text,p_branch_name text,p_issue_date date,p_due_date date,p_notes text,
 p_cash_account_id uuid,p_idempotency_key text
) returns uuid language plpgsql security definer
set search_path = public, private, pg_temp
as $$
declare
 v_check_id uuid; v_key text:=nullif(trim(p_idempotency_key),'');
 v_party_account uuid; v_check_account uuid; v_cash_chart uuid;
 v_lines jsonb; v_entry_id uuid; v_amount numeric(18,2);
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
   or not private.has_tenant_permission(p_tenant_id,'checks','create')
   or not private.has_tenant_permission(p_tenant_id,'journal_entries','create') then
  raise exception 'دسترسی ثبت چک مجاز نیست';
 end if;
 if p_check_type not in ('received','issued') or nullif(trim(p_check_number),'') is null or p_party_id is null or p_amount is null or p_amount<=0 or p_cash_account_id is null then
  raise exception 'نوع، شماره، طرف حساب، مبلغ و حساب بانکی چک الزامی است';
 end if;
 if not exists(select 1 from public.parties p where p.id=p_party_id and p.tenant_id=p_tenant_id and p.is_active) then
  raise exception 'طرف حساب چک معتبر نیست';
 end if;
 v_amount:=round(p_amount,2);
 select chart_account_id into v_cash_chart from public.cash_accounts
 where id=p_cash_account_id and tenant_id=p_tenant_id and is_active and chart_account_id is not null;
 if v_cash_chart is null then raise exception 'حساب صندوق یا بانک چک معتبر یا متصل به سرفصل نیست'; end if;
 if v_key is not null then
  perform pg_advisory_xact_lock(hashtextextended(p_tenant_id::text||':check:'||v_key,0));
  select id into v_check_id from public.checks where tenant_id=p_tenant_id and idempotency_key=v_key;
  if v_check_id is not null then return v_check_id; end if;
 end if;
 select id into v_party_account from public.chart_of_accounts
 where tenant_id=p_tenant_id and account_code=case when p_check_type='received' then '1200' else '2300' end and is_active and allow_posting;
 select id into v_check_account from public.chart_of_accounts
 where tenant_id=p_tenant_id and account_code=case when p_check_type='received' then '1210' else '2400' end and is_active and allow_posting;
 if v_party_account is null or v_check_account is null then raise exception 'سرفصل حساب طرف مقابل یا چک فعال نیست'; end if;

 insert into public.checks(tenant_id,check_type,check_number,bank_name,branch_name,issue_date,due_date,amount,party_id,status,notes,created_by,cash_account_id,idempotency_key)
 values(p_tenant_id,p_check_type,trim(p_check_number),nullif(trim(p_bank_name),''),nullif(trim(p_branch_name),''),p_issue_date,p_due_date,v_amount,p_party_id,'in_circulation',nullif(trim(p_notes),''),auth.uid(),p_cash_account_id,v_key)
 returning id into v_check_id;

 if p_check_type='received' then
  v_lines:=jsonb_build_array(
   jsonb_build_object('account_id',v_check_account,'debit',v_amount,'credit',0,'memo','ثبت چک دریافتی شماره '||p_check_number),
   jsonb_build_object('account_id',v_party_account,'debit',0,'credit',v_amount,'party_id',p_party_id,'memo','کاهش مطالبات بابت دریافت چک')
  );
 else
  v_lines:=jsonb_build_array(
   jsonb_build_object('account_id',v_party_account,'debit',p_amount,'credit',0,'party_id',p_party_id,'memo','ثبت چک صادره شماره '||p_check_number),
   jsonb_build_object('account_id',v_check_account,'debit',0,'credit',p_amount,'memo','ایجاد تعهد چک پرداختنی')
  );
 end if;
 v_entry_id:=public.post_balanced_journal_entry(p_tenant_id,coalesce(p_issue_date,current_date),
  'ثبت چک '||case when p_check_type='received' then 'دریافتی' else 'صادره' end||' شماره '||p_check_number,
  v_lines,'check',v_check_id,null,case when v_key is null then null else 'check-create:'||v_key end);
 insert into public.check_events(tenant_id,check_id,old_status,new_status,event_at,description,related_party_id,created_by)
 values(p_tenant_id,v_check_id,null,'in_circulation',now(),'ثبت اولیه چک و صدور سند حسابداری',p_party_id,auth.uid());
 return v_check_id;
end;
$$;
create or replace function private.transition_check_status(
 p_check_id uuid,p_new_status text,p_description text default null,p_event_at timestamptz default now()
) returns void language plpgsql security definer
set search_path = public, private, pg_temp
as $$
declare
 v_check public.checks%rowtype; v_allowed boolean:=false; v_event_id uuid;
 v_party_account uuid; v_check_account uuid; v_cash_chart uuid;
 v_cash_balance numeric; v_lines jsonb:='[]'::jsonb; v_tx_type text;
begin
 if auth.uid() is null or p_check_id is null or nullif(trim(p_new_status),'') is null then
  raise exception 'اطلاعات تغییر وضعیت چک معتبر نیست';
 end if;
 select * into v_check from public.checks where id=p_check_id for update;
 if not found then raise exception 'چک پیدا نشد'; end if;
 if not private.is_tenant_member(v_check.tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=v_check.tenant_id and sp.is_active)
   or not private.has_tenant_permission(v_check.tenant_id,'checks','update')
   or not private.has_tenant_permission(v_check.tenant_id,'journal_entries','create') then
  raise exception 'دسترسی تغییر وضعیت چک مجاز نیست';
 end if;
 if v_check.check_type='received' then
  v_allowed:=(v_check.status='in_circulation' and p_new_status in ('collected','bounced','transferred','returned_to_issuer'))
   or (v_check.status='bounced' and p_new_status in ('in_circulation','collected','returned_to_issuer'))
   or (v_check.status='transferred' and p_new_status in ('collected','bounced','returned_to_issuer'));
 else
  v_allowed:=(v_check.status='in_circulation' and p_new_status in ('paid','bounced','voided'))
   or (v_check.status='bounced' and p_new_status in ('in_circulation','paid','voided'));
 end if;
 if not v_allowed then raise exception 'تغییر وضعیت انتخاب‌شده مجاز نیست'; end if;

 if p_new_status in ('collected','paid') then
  if v_check.cash_account_id is null then raise exception 'حساب صندوق یا بانک برای چک تعیین نشده است'; end if;
  select chart_account_id into v_cash_chart from public.cash_accounts
  where id=v_check.cash_account_id and tenant_id=v_check.tenant_id and is_active and chart_account_id is not null
  for update;
  if v_cash_chart is null then raise exception 'حساب صندوق یا بانک چک فعال یا متصل به سرفصل نیست'; end if;
  if p_new_status='paid' then
   select round(ca.opening_balance+coalesce(sum(case when ct.transaction_type='in' then ct.amount else -ct.amount end),0),2)
   into v_cash_balance from public.cash_accounts ca left join public.cash_transactions ct
    on ct.cash_account_id=ca.id and ct.tenant_id=ca.tenant_id
   where ca.id=v_check.cash_account_id and ca.tenant_id=v_check.tenant_id and ca.is_active
   group by ca.id,ca.opening_balance;
   if coalesce(v_cash_balance,0)<v_check.amount then raise exception 'موجودی حساب برای پرداخت چک کافی نیست'; end if;
  end if;
 end if;

 select id into v_party_account from public.chart_of_accounts
 where tenant_id=v_check.tenant_id and account_code=case when v_check.check_type='received' then '1200' else '2300' end and is_active and allow_posting;
 select id into v_check_account from public.chart_of_accounts
 where tenant_id=v_check.tenant_id and account_code=case when v_check.check_type='received' then '1210' else '2400' end and is_active and allow_posting;
 if v_party_account is null or v_check_account is null then raise exception 'سرفصل حساب طرف مقابل یا چک فعال نیست'; end if;

 update public.checks set status=p_new_status,updated_at=now() where id=p_check_id and tenant_id=v_check.tenant_id;
 insert into public.check_events(tenant_id,check_id,old_status,new_status,event_at,description,related_party_id,created_by)
 values(v_check.tenant_id,p_check_id,v_check.status,p_new_status,coalesce(p_event_at,now()),
  nullif(trim(p_description),''),v_check.party_id,auth.uid()) returning id into v_event_id;

 if v_check.check_type='received' then
  if p_new_status='bounced' or (p_new_status='returned_to_issuer' and v_check.status<>'bounced') then
   v_lines:=jsonb_build_array(
    jsonb_build_object('account_id',v_party_account,'debit',v_check.amount,'credit',0,'party_id',v_check.party_id,'memo','برگشت چک دریافتی و احیای طلب'),
    jsonb_build_object('account_id',v_check_account,'debit',0,'credit',v_check.amount,'memo','خروج چک از اسناد دریافتنی')
   );
  elsif p_new_status='in_circulation' and v_check.status='bounced' then
   v_lines:=jsonb_build_array(
    jsonb_build_object('account_id',v_check_account,'debit',v_check.amount,'credit',0,'memo','ثبت مجدد چک دریافتی'),
    jsonb_build_object('account_id',v_party_account,'debit',0,'credit',v_check.amount,'party_id',v_check.party_id,'memo','ثبت مجدد مطالبه چک')
   );
  elsif p_new_status='collected' then
   v_tx_type:='in';
   if v_check.status='bounced' then
    v_lines:=jsonb_build_array(
     jsonb_build_object('account_id',v_cash_chart,'debit',v_check.amount,'credit',0,'cash_account_id',v_check.cash_account_id,'memo','وصول مجدد چک برگشتی'),
     jsonb_build_object('account_id',v_party_account,'debit',0,'credit',v_check.amount,'party_id',v_check.party_id,'memo','تسویه طلب با وصول مجدد چک')
    );
   else
    v_lines:=jsonb_build_array(
     jsonb_build_object('account_id',v_cash_chart,'debit',v_check.amount,'credit',0,'cash_account_id',v_check.cash_account_id,'memo','وصول چک دریافتی'),
     jsonb_build_object('account_id',v_check_account,'debit',0,'credit',v_check.amount,'memo','تسویه سند چک دریافتی')
    );
   end if;
  end if;
 else
  if p_new_status='bounced' or (p_new_status='voided' and v_check.status='in_circulation') then
   v_lines:=jsonb_build_array(
    jsonb_build_object('account_id',v_check_account,'debit',v_check.amount,'credit',0,'memo','ابطال تعهد چک صادره'),
    jsonb_build_object('account_id',v_party_account,'debit',0,'credit',v_check.amount,'party_id',v_check.party_id,'memo','بازگشت بدهی به طرف حساب')
   );
  elsif p_new_status='in_circulation' and v_check.status='bounced' then
   v_lines:=jsonb_build_array(
    jsonb_build_object('account_id',v_party_account,'debit',v_check.amount,'credit',0,'party_id',v_check.party_id,'memo','ثبت مجدد چک صادره'),
    jsonb_build_object('account_id',v_check_account,'debit',0,'credit',v_check.amount,'memo','ایجاد مجدد تعهد چک')
   );
  elsif p_new_status='paid' then
   v_tx_type:='out';
   if v_check.status='bounced' then
    v_lines:=jsonb_build_array(
     jsonb_build_object('account_id',v_party_account,'debit',v_check.amount,'credit',0,'party_id',v_check.party_id,'memo','تسویه بدهی با پرداخت مجدد چک'),
     jsonb_build_object('account_id',v_cash_chart,'debit',0,'credit',v_check.amount,'cash_account_id',v_check.cash_account_id,'memo','پرداخت چک صادره')
    );
   else
    v_lines:=jsonb_build_array(
     jsonb_build_object('account_id',v_check_account,'debit',v_check.amount,'credit',0,'memo','تسویه چک پرداختنی'),
     jsonb_build_object('account_id',v_cash_chart,'debit',0,'credit',v_check.amount,'cash_account_id',v_check.cash_account_id,'memo','پرداخت چک صادره')
    );
   end if;
  end if;
 end if;

 if v_tx_type is not null then
  if not private.has_tenant_permission(v_check.tenant_id,'cash_transactions','create') then raise exception 'مجوز ثبت گردش صندوق/بانک برای وصول یا پرداخت چک وجود ندارد'; end if;
  insert into public.cash_transactions(tenant_id,cash_account_id,transaction_type,amount,transaction_at,source_type,source_id,description,created_by)
  values(v_check.tenant_id,v_check.cash_account_id,v_tx_type,v_check.amount,coalesce(p_event_at,now()),'check_event',v_event_id,
   case when v_tx_type='in' then 'وصول چک شماره '||v_check.check_number else 'پرداخت چک شماره '||v_check.check_number end,auth.uid());
 end if;

 if jsonb_array_length(v_lines)>0 then
  perform public.post_balanced_journal_entry(v_check.tenant_id,coalesce(p_event_at::date,current_date),
   'تغییر وضعیت چک شماره '||v_check.check_number||' به '||p_new_status,
   v_lines,'check_event',v_event_id,null,'check-event:'||v_event_id::text);
 end if;
end;
$$;
grant usage on schema private to authenticated;
grant execute on function private.create_check_with_event(uuid,text,text,uuid,numeric,text,text,date,date,text,uuid,text) to authenticated;
grant execute on function private.transition_check_status(uuid,text,text,timestamptz) to authenticated;
create or replace function public.create_check_with_event(
 p_tenant_id uuid,p_check_type text,p_check_number text,p_party_id uuid,p_amount numeric,
 p_bank_name text,p_branch_name text,p_issue_date date,p_due_date date,p_notes text,
 p_cash_account_id uuid,p_idempotency_key text
) returns uuid language sql security invoker
set search_path = public, private, pg_temp
as $$ select private.create_check_with_event($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12); $$;
create or replace function public.transition_check_status(
 p_check_id uuid,p_new_status text,p_description text default null,p_event_at timestamptz default now()
) returns void language sql security invoker
set search_path = public, private, pg_temp
as $$ select private.transition_check_status($1,$2,$3,$4); $$;
revoke all on function public.create_check_with_event(uuid,text,text,uuid,numeric,text,text,date,date,text,uuid,text) from public,anon;
revoke all on function public.transition_check_status(uuid,text,text,timestamptz) from public,anon;
grant execute on function public.create_check_with_event(uuid,text,text,uuid,numeric,text,text,date,date,text,uuid,text) to authenticated;
grant execute on function public.transition_check_status(uuid,text,text,timestamptz) to authenticated;
