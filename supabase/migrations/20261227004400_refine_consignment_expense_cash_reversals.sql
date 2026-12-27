-- Preserve append-only cash history when an already-paid consignment expense is edited.
-- The old cash outflow is reversed, then the new full outflow is recorded.
create or replace function public.sync_consignment_expense_cash()
returns trigger
language plpgsql
security definer
set search_path=''
as $function$
declare
  v_cash_fields_changed boolean:=tg_op='INSERT';
begin
  if tg_op='UPDATE' then
    v_cash_fields_changed :=
      row(old.paid_by,old.cash_account_id,old.amount,old.incurred_at,old.expense_type)
      is distinct from
      row(new.paid_by,new.cash_account_id,new.amount,new.incurred_at,new.expense_type);
  end if;

  if tg_op in ('UPDATE','DELETE')
     and old.paid_by='shop'
     and old.cash_account_id is not null
     and (tg_op='DELETE' or v_cash_fields_changed) then
    insert into public.cash_transactions(
      tenant_id,cash_account_id,transaction_type,amount,transaction_at,
      source_type,source_id,description,created_by
    ) values (
      old.tenant_id,old.cash_account_id,'in',old.amount,now(),
      'consignment_expense_reversal',old.id,
      'برگشت اثر گردش قبلی هزینه بارنامه: '||old.expense_type,
      coalesce(auth.uid(),old.created_by)
    );
  end if;

  if tg_op in ('INSERT','UPDATE')
     and new.paid_by='shop'
     and new.cash_account_id is not null
     and v_cash_fields_changed then
    if not exists (
      select 1 from public.cash_accounts ca
      where ca.id=new.cash_account_id
        and ca.tenant_id=new.tenant_id
        and ca.is_active=true
    ) then
      raise exception 'حساب صندوق یا بانک معتبر و فعال نیست';
    end if;
    insert into public.cash_transactions(
      tenant_id,cash_account_id,transaction_type,amount,transaction_at,
      source_type,source_id,description,created_by
    ) values (
      new.tenant_id,new.cash_account_id,'out',new.amount,new.incurred_at,
      'consignment_expense',new.id,
      'پرداخت هزینه محموله: '||new.expense_type,new.created_by
    );
  end if;

  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

-- The AFTER UPDATE trigger owns the cash movement reversal/replacement.
-- Post only the delta journal here; do not insert a second cash movement.
create or replace function public.update_consignment_expense(
 p_tenant_id uuid,p_expense_id uuid,p_expense_type text,p_amount numeric,p_paid_by text,p_charged_to text,
 p_cash_account_id uuid,p_incurred_at timestamptz,p_receipt_no text,p_notes text,p_idempotency_key text
) returns uuid language plpgsql security definer set search_path=public,private,pg_temp as $function$
declare
 v_old public.consignment_expenses%rowtype; v_new_amount numeric(20,2):=round(coalesce(p_amount,0),2);
 v_cash_balance numeric(20,2); v_cash_chart uuid; v_offset uuid; v_expense_code text;
 v_delta numeric(20,2); v_journal uuid; v_owner uuid; v_consignment_status text;
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
 or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
 or not private.has_tenant_permission(p_tenant_id,'consignment_expenses','update') then
 raise exception 'مجوز ویرایش هزینه بارنامه وجود ندارد'; end if;
 if v_new_amount<=0 or nullif(trim(p_expense_type),'') is null or p_paid_by not in ('shop','owner')
 or p_charged_to not in ('owner','shop') or (p_paid_by='owner' and p_charged_to<>'owner') then
 raise exception 'اطلاعات هزینه معتبر نیست'; end if;
 select * into v_old from public.consignment_expenses where id=p_expense_id and tenant_id=p_tenant_id for update;
 if not found then raise exception 'هزینه بارنامه پیدا نشد'; end if;
 select owner_party_id,status into v_owner,v_consignment_status from public.consignments where id=v_old.consignment_id and tenant_id=p_tenant_id for update;
 if v_consignment_status in ('closed','cancelled') then raise exception 'بارنامه بسته‌شده قابل ویرایش نیست'; end if;

 if v_old.paid_by='shop' then
   if p_paid_by<>'shop' or p_cash_account_id is distinct from v_old.cash_account_id then
     raise exception 'روش یا حساب پرداخت هزینه پرداخت‌شده حجره قابل تغییر مستقیم نیست؛ ابتدا سند اصلاحی ثبت کنید';
   end if;
   if p_charged_to is distinct from v_old.charged_to or p_expense_type is distinct from v_old.expense_type or p_incurred_at::date is distinct from v_old.incurred_at::date then
     raise exception 'نوع، تاریخ و ذی‌نفع هزینه پرداخت‌شده حجره از طریق ویرایش ساده تغییر نمی‌کند؛ سند اصلاحی جداگانه لازم است';
   end if;
   v_delta:=v_new_amount-v_old.amount;
   if v_delta<>0 then
    select ca.chart_account_id,round(ca.opening_balance+coalesce((select sum(case when ct.transaction_type='in' then ct.amount else -ct.amount end) from public.cash_transactions ct where ct.tenant_id=ca.tenant_id and ct.cash_account_id=ca.id),0),2)
    into v_cash_chart,v_cash_balance from public.cash_accounts ca where ca.id=v_old.cash_account_id and ca.tenant_id=p_tenant_id and ca.is_active for update;
    if not found then raise exception 'حساب پرداخت قبلی معتبر نیست'; end if;
    if v_delta>0 and v_cash_balance<v_delta then raise exception 'موجودی حساب برای افزایش هزینه کافی نیست'; end if;
    v_expense_code:=case when lower(p_expense_type) in ('transport','freight','loading','حمل','کرایه','بارگیری') then '5200' else '5100' end;
    select id into v_offset from public.chart_of_accounts where tenant_id=p_tenant_id and account_code=case when p_charged_to='owner' then '2100' else v_expense_code end and is_active and allow_posting;
    if v_offset is null or v_cash_chart is null then raise exception 'سرفصل حسابداری هزینه یا صندوق فعال نیست'; end if;
    v_journal:=public.post_balanced_journal_entry(p_tenant_id,timezone('Asia/Tehran',now())::date,'اصلاح هزینه بارنامه',
      case when v_delta>0 then jsonb_build_array(jsonb_build_object('account_id',v_offset,'debit',v_delta,'credit',0,'party_id',case when p_charged_to='owner' then v_owner else null end,'consignment_id',v_old.consignment_id),jsonb_build_object('account_id',v_cash_chart,'debit',0,'credit',v_delta,'cash_account_id',v_old.cash_account_id))
      else jsonb_build_array(jsonb_build_object('account_id',v_cash_chart,'debit',abs(v_delta),'credit',0,'cash_account_id',v_old.cash_account_id),jsonb_build_object('account_id',v_offset,'debit',0,'credit',abs(v_delta),'party_id',case when p_charged_to='owner' then v_owner else null end,'consignment_id',v_old.consignment_id)) end,
      'consignment_expense_adjustment',p_expense_id,null,'expense-edit:'||p_expense_id::text||':'||coalesce(p_idempotency_key,gen_random_uuid()::text));
   end if;
 elsif p_paid_by='shop' then
   raise exception 'هزینه صاحب بار را نمی‌توان به هزینه پرداختی حجره تبدیل کرد';
 end if;

 update public.consignment_expenses set expense_type=trim(p_expense_type),amount=v_new_amount,paid_by=p_paid_by,charged_to=p_charged_to,
 incurred_at=coalesce(p_incurred_at,now()),receipt_no=nullif(trim(p_receipt_no),''),notes=nullif(trim(p_notes),''),
 journal_entry_id=case when v_journal is not null then v_journal else journal_entry_id end
 where id=p_expense_id and tenant_id=p_tenant_id;
 return p_expense_id;
end $function$;

drop policy if exists consignment_expenses_tenant_update on public.consignment_expenses;
revoke all on function public.update_consignment_expense(uuid,uuid,text,numeric,text,text,uuid,timestamptz,text,text,text) from public;
grant execute on function public.update_consignment_expense(uuid,uuid,text,numeric,text,text,uuid,timestamptz,text,text,text) to authenticated;
