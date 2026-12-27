drop policy if exists consignment_partners_update on public.consignment_partners;
drop policy if exists consignment_partners_delete on public.consignment_partners;
create policy consignment_partners_delete on public.consignment_partners
for delete to authenticated
using (private.has_tenant_permission(tenant_id,'consignments','update'));

create or replace function public.set_consignment_partner_shares(
  p_tenant_id uuid,
  p_consignment_id uuid,
  p_parts jsonb
)
returns integer
language plpgsql
security invoker
set search_path=public,private,pg_temp
as $function$
declare
  v_owner uuid;
  v_status text;
  v_part jsonb;
  v_partner uuid;
  v_share numeric(7,4);
  v_total numeric(9,4):=0;
  v_count integer:=0;
begin
  if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
    or not exists(select 1 from public.staff_profiles sp where sp.user_id=auth.uid() and sp.tenant_id=p_tenant_id and sp.is_active)
    or not private.has_tenant_permission(p_tenant_id,'consignments','update') then
    raise exception 'مجوز تعریف سهم شرکای بارنامه وجود ندارد';
  end if;
  if p_consignment_id is null or jsonb_typeof(p_parts)<>'array' then
    raise exception 'اطلاعات شرکای بارنامه معتبر نیست';
  end if;
  select c.owner_party_id,c.status into v_owner,v_status
  from public.consignments c where c.id=p_consignment_id and c.tenant_id=p_tenant_id for update;
  if not found or v_status in ('closed','cancelled') then raise exception 'بارنامه باز و معتبر پیدا نشد'; end if;
  if exists(select 1 from public.consignment_sales cs where cs.tenant_id=p_tenant_id and cs.consignment_id=p_consignment_id and cs.status='posted') then
    raise exception 'پس از ثبت فروش، سهم شرکا قابل تغییر نیست';
  end if;
  if exists(
    select 1 from jsonb_array_elements(p_parts) x
    group by x->>'partner_party_id' having count(*)>1
  ) then raise exception 'شریک تکراری در فهرست وجود دارد'; end if;
  for v_part in select value from jsonb_array_elements(p_parts) loop
    v_partner:=nullif(v_part->>'partner_party_id','')::uuid;
    v_share:=round(coalesce((v_part->>'share_percent')::numeric,0),4);
    if v_partner is null or v_share<=0 or v_share>100
      or v_partner=v_owner
      or not exists(select 1 from public.parties p where p.id=v_partner and p.tenant_id=p_tenant_id and p.is_active) then
      raise exception 'شریک یا درصد سهم معتبر نیست';
    end if;
    v_total:=v_total+v_share;
    v_count:=v_count+1;
  end loop;
  if v_total>100 then raise exception 'مجموع سهم شرکا نمی‌تواند بیشتر از ۱۰۰ درصد باشد'; end if;
  delete from public.consignment_partners where tenant_id=p_tenant_id and consignment_id=p_consignment_id;
  for v_part in select value from jsonb_array_elements(p_parts) loop
    insert into public.consignment_partners(tenant_id,consignment_id,partner_party_id,share_percent,created_by)
    values(p_tenant_id,p_consignment_id,(v_part->>'partner_party_id')::uuid,round((v_part->>'share_percent')::numeric,4),auth.uid());
  end loop;
  return v_count;
end;
$function$;
revoke all on function public.set_consignment_partner_shares(uuid,uuid,jsonb) from public;
grant execute on function public.set_consignment_partner_shares(uuid,uuid,jsonb) to authenticated;

do $$
declare
  v_def text;
  v_next text;
  v_start integer;
  v_end integer;
  v_tail text;
  v_old_declare text;
  v_new_declare text;
  v_old_account text;
  v_new_account text;
  v_old_commission text;
  v_new_commission text;
begin
  v_def:=pg_get_functiondef('public.issue_consignment_sales_invoice(uuid,timestamptz,text,jsonb,text,numeric,jsonb,text,text,text)'::regprocedure);
  v_old_declare:='v_sale record; v_own record; v_line_net numeric(18,2); v_commission numeric(18,2);';
  v_new_declare:='v_sale record; v_own record; v_partner record; v_line_net numeric(18,2); v_commission numeric(18,2); v_partner_account uuid; v_partner_percent numeric(9,4); v_partner_total numeric(18,2); v_partner_remaining numeric(18,2); v_partner_amount numeric(18,2); v_partner_count integer; v_partner_index integer;';
  v_next:=replace(v_def,v_old_declare,v_new_declare);

  v_old_account:='select id into v_commission_account from public.chart_of_accounts where tenant_id=v_tenant_id and account_code=''4100'' and is_active and allow_posting;';
  v_new_account:=v_old_account||chr(10)||'  select id into v_partner_account from public.chart_of_accounts where tenant_id=v_tenant_id and account_code=''2300'' and is_active and allow_posting;';
  v_next:=replace(v_next,v_old_account,v_new_account);

  v_start:=strpos(v_next,'if v_commission>0 then');
  if v_start=0 then raise exception 'commission block start not found'; end if;
  v_tail:=substring(v_next from v_start);
  v_end:=strpos(v_tail,'end if;')+length('end if;');
  if v_end<=length('end if;') then raise exception 'commission block end not found'; end if;
  v_new_commission:='
    select coalesce(sum(cp.share_percent),0),count(*) into v_partner_percent,v_partner_count
    from public.consignment_partners cp where cp.tenant_id=v_tenant_id and cp.consignment_id=v_sale.consignment_id;
    if v_partner_percent>100 then raise exception ''مجموع سهم شرکا از ۱۰۰ درصد بیشتر است''; end if;
    v_partner_total:=round(v_commission*v_partner_percent/100,2);
    v_partner_remaining:=v_partner_total;
    v_partner_index:=0;
    for v_partner in
      select cp.partner_party_id,cp.share_percent from public.consignment_partners cp
      where cp.tenant_id=v_tenant_id and cp.consignment_id=v_sale.consignment_id
      order by cp.partner_party_id
    loop
      v_partner_index:=v_partner_index+1;
      if v_partner_index=v_partner_count then v_partner_amount:=v_partner_remaining;
      else v_partner_amount:=least(v_partner_remaining,round(v_partner_total*v_partner.share_percent/nullif(v_partner_percent,0),2)); end if;
      v_partner_remaining:=v_partner_remaining-v_partner_amount;
      if v_partner_amount>0 then
        if v_partner_account is null then raise exception ''سرفصل بدهی به شرکا فعال نیست''; end if;
        v_lines:=v_lines||jsonb_build_array(jsonb_build_object(
          ''account_id'',v_partner_account,''debit'',0,''credit'',v_partner_amount,
          ''party_id'',v_partner.partner_party_id,''consignment_id'',v_sale.consignment_id,''memo'',''سهم شریک از حق‌العمل فروش''
        ));
      end if;
    end loop;
    if v_partner_total>v_commission then raise exception ''سهم شرکا از حق‌العمل بیشتر از مبلغ حق‌العمل است''; end if;
    if v_commission-v_partner_total>0 then
      v_lines:=v_lines||jsonb_build_array(jsonb_build_object(
        ''account_id'',v_commission_account,''debit'',0,''credit'',v_commission-v_partner_total,
        ''consignment_id'',v_sale.consignment_id,''memo'',''درآمد خالص حق‌العمل پس از سهم شرکا''
      ));
    end if;';
  v_next:=substring(v_next from 1 for v_start-1)||v_new_commission||substring(v_next from v_start+v_end);
  if v_next=v_def or position(v_new_declare in v_next)=0 or position(v_new_commission in v_next)=0 then
    raise exception 'partner commission allocation patch did not match invoice function';
  end if;
  execute v_next;
end;
$$;
