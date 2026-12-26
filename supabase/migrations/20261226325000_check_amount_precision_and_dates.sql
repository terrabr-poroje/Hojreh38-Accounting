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
 if v_amount<=0 then raise exception 'مبلغ چک پس از گرد کردن باید بیشتر از صفر باشد'; end if;
 if p_issue_date is not null and p_due_date is not null and p_due_date<p_issue_date then raise exception 'تاریخ سررسید نمی‌تواند قبل از تاریخ صدور باشد'; end if;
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
   jsonb_build_object('account_id',v_party_account,'debit',v_amount,'credit',0,'party_id',p_party_id,'memo','ثبت چک صادره شماره '||p_check_number),
   jsonb_build_object('account_id',v_check_account,'debit',0,'credit',v_amount,'memo','ایجاد تعهد چک پرداختنی')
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
