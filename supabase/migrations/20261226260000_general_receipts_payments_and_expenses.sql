alter table public.financial_vouchers drop constraint if exists financial_vouchers_check;
alter table public.financial_vouchers add constraint financial_vouchers_check
check (voucher_type='transfer' and party_id is null or voucher_type in ('receipt','payment'));

create or replace function public.record_general_financial_voucher(
 p_tenant_id uuid,p_voucher_type text,p_category_account_id uuid,p_party_id uuid,
 p_amount numeric,p_parts jsonb,p_voucher_at timestamptz default now(),
 p_description text default null,p_idempotency_key text default null
) returns uuid
language plpgsql
set search_path=public,private,pg_temp
as $function$
declare
 v_amount numeric(20,2):=round(coalesce(p_amount,0),2);
 v_sum numeric(20,2):=0;
 v_voucher_id uuid;
 v_key text:=nullif(trim(p_idempotency_key),'');
 v_category public.chart_of_accounts%rowtype;
 v_part jsonb;
 v_account record;
 v_lines jsonb:='[]'::jsonb;
 v_cash_id uuid;
 v_part_amount numeric(20,2);
 v_part_no integer:=0;
 v_direction text;
 v_balance numeric(20,2);
 v_required_class text;
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
   or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
   or not private.has_tenant_permission(p_tenant_id,'financial_vouchers','create')
   or not private.has_tenant_permission(p_tenant_id,'cash_transactions','create')
   or not private.has_tenant_permission(p_tenant_id,'journal_entries','create') then
  raise exception 'دسترسی ثبت دریافت یا پرداخت مجاز نیست';
 end if;
 if p_voucher_type not in ('receipt','payment') or v_amount<=0
   or nullif(trim(p_description),'') is null or jsonb_typeof(p_parts)<>'array'
   or jsonb_array_length(p_parts)=0 then
  raise exception 'اطلاعات سند دریافت یا پرداخت معتبر نیست';
 end if;
 if p_party_id is not null and not exists(select 1 from public.parties where id=p_party_id and tenant_id=p_tenant_id and is_active) then
  raise exception 'طرف حساب متعلق به این حجره نیست یا غیرفعال است';
 end if;
 v_required_class:=case when p_voucher_type='payment' then 'expense' else 'revenue' end;
 select * into v_category from public.chart_of_accounts
 where id=p_category_account_id and tenant_id=p_tenant_id and is_active and allow_posting
   and account_class=v_required_class;
 if not found then raise exception 'سرفصل هزینه یا درآمد معتبر انتخاب نشده است'; end if;

 if v_key is not null then
  perform pg_advisory_xact_lock(hashtextextended(p_tenant_id::text||':general-voucher:'||v_key,0));
  select id into v_voucher_id from public.financial_vouchers where tenant_id=p_tenant_id and idempotency_key=v_key;
  if v_voucher_id is not null then return v_voucher_id; end if;
 end if;

 for v_account in
  select distinct ca.id,ca.chart_account_id
  from public.cash_accounts ca
  join (select distinct (value->>'cash_account_id')::uuid id from jsonb_array_elements(p_parts)) x on x.id=ca.id
  where ca.tenant_id=p_tenant_id and ca.is_active
  order by ca.id for update of ca
 loop
  null;
 end loop;

 for v_part in select value from jsonb_array_elements(p_parts) loop
  v_part_no:=v_part_no+1;
  v_cash_id:=nullif(v_part->>'cash_account_id','')::uuid;
  v_part_amount:=round(coalesce((v_part->>'amount')::numeric,0),2);
  if v_cash_id is null or v_part_amount<=0
    or coalesce(v_part->>'payment_method','') not in ('cash','pos','bank_transfer','card_to_card','other') then
   raise exception 'روش پرداخت، حساب صندوق/بانک و مبلغ هر بخش الزامی است';
  end if;
  select ca.chart_account_id into v_cash_id from public.cash_accounts ca
   where ca.id=(v_part->>'cash_account_id')::uuid and ca.tenant_id=p_tenant_id and ca.is_active;
  if not found or v_cash_id is null then raise exception 'حساب صندوق یا بانک معتبر نیست'; end if;
  v_sum:=v_sum+v_part_amount;
 end loop;
 if v_sum<>v_amount then raise exception 'جمع بخش‌های پرداخت باید دقیقاً برابر مبلغ سند باشد'; end if;

 v_direction:=case when p_voucher_type='payment' then 'outflow' else 'inflow' end;
 if p_voucher_type='payment' then
  for v_part in select value from jsonb_array_elements(p_parts) loop
   v_cash_id:=(v_part->>'cash_account_id')::uuid;
   v_part_amount:=round((v_part->>'amount')::numeric,2);
   select round(ca.opening_balance+coalesce(sum(case when ct.transaction_type='in' then ct.amount else -ct.amount end),0),2)
    into v_balance from public.cash_accounts ca
    left join public.cash_transactions ct on ct.cash_account_id=ca.id and ct.tenant_id=ca.tenant_id
    where ca.id=v_cash_id and ca.tenant_id=p_tenant_id group by ca.opening_balance;
   if coalesce(v_balance,0)<v_part_amount then
    raise exception 'موجودی حساب پرداخت کافی نیست؛ مانده فعلی: %',coalesce(v_balance,0);
   end if;
  end loop;
 end if;

 insert into public.financial_vouchers(tenant_id,voucher_type,voucher_date,party_id,category_account_id,description,total_amount,status,source_document_type,created_by,posted_by,posted_at,idempotency_key)
 values(p_tenant_id,p_voucher_type,coalesce(p_voucher_at,now()),p_party_id,p_category_account_id,trim(p_description),v_amount,'posted','general',auth.uid(),auth.uid(),now(),v_key)
 returning id into v_voucher_id;

 v_part_no:=0;
 for v_part in select value from jsonb_array_elements(p_parts) loop
  v_part_no:=v_part_no+1;
  v_cash_id:=(v_part->>'cash_account_id')::uuid;
  v_part_amount:=round((v_part->>'amount')::numeric,2);
  insert into public.financial_voucher_parts(tenant_id,voucher_id,part_no,flow_direction,payment_method,cash_account_id,amount,reference_number,notes)
  values(p_tenant_id,v_voucher_id,v_part_no,v_direction,v_part->>'payment_method',v_cash_id,v_part_amount,nullif(trim(v_part->>'reference_number'),''),nullif(trim(v_part->>'notes'),''));
  insert into public.cash_transactions(tenant_id,cash_account_id,transaction_type,amount,transaction_at,source_type,source_id,description,created_by)
  values(p_tenant_id,v_cash_id,case when p_voucher_type='payment' then 'out' else 'in' end,v_part_amount,coalesce(p_voucher_at,now()),'financial_voucher',v_voucher_id,trim(p_description),auth.uid());
  select ca.chart_account_id into v_account from public.cash_accounts ca where ca.id=v_cash_id and ca.tenant_id=p_tenant_id;
  if p_voucher_type='payment' then
   v_lines:=v_lines||jsonb_build_array(jsonb_build_object('account_id',v_account.chart_account_id,'debit',0,'credit',v_part_amount,'cash_account_id',v_cash_id,'party_id',p_party_id,'memo',trim(p_description)));
  else
   v_lines:=v_lines||jsonb_build_array(jsonb_build_object('account_id',v_account.chart_account_id,'debit',v_part_amount,'credit',0,'cash_account_id',v_cash_id,'party_id',p_party_id,'memo',trim(p_description)));
  end if;
 end loop;
 if p_voucher_type='payment' then
  v_lines:=jsonb_build_array(jsonb_build_object('account_id',p_category_account_id,'debit',v_amount,'credit',0,'party_id',p_party_id,'memo',trim(p_description)))||v_lines;
 else
  v_lines:=v_lines||jsonb_build_array(jsonb_build_object('account_id',p_category_account_id,'debit',0,'credit',v_amount,'party_id',p_party_id,'memo',trim(p_description)));
 end if;
 perform public.post_balanced_journal_entry(p_tenant_id,coalesce(p_voucher_at::date,current_date),trim(p_description),v_lines,'financial_voucher',v_voucher_id,null,case when v_key is null then null else 'general-voucher:'||v_key end);
 return v_voucher_id;
end;
$function$;
revoke all on function public.record_general_financial_voucher(uuid,text,uuid,uuid,numeric,jsonb,timestamptz,text,text) from public;
grant execute on function public.record_general_financial_voucher(uuid,text,uuid,uuid,numeric,jsonb,timestamptz,text,text) to authenticated;
