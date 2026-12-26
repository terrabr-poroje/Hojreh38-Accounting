create or replace function public.create_counterparty_portal_link(
 p_tenant_id uuid,p_party_id uuid,p_expires_at timestamptz
) returns text language plpgsql
set search_path = public, private, extensions, pg_temp
as $$
declare v_token text;
begin
 if auth.uid() is null or p_tenant_id is null or p_party_id is null
   or p_expires_at is null or p_expires_at<=now() or p_expires_at>now()+interval '90 days' then
  raise exception 'تاریخ انقضای لینک باید حداکثر تا ۹۰ روز آینده باشد';
 end if;
 if not private.is_tenant_member(p_tenant_id)
   or not private.has_tenant_role(p_tenant_id,array['manager','accountant']::text[]) then
  raise exception 'فقط مدیر یا حسابدار مجاز به ایجاد لینک دسترسی است';
 end if;
 if not exists(select 1 from public.parties p where p.id=p_party_id and p.tenant_id=p_tenant_id and p.is_active) then
  raise exception 'شخص انتخاب‌شده در این حجره فعال نیست';
 end if;
 v_token:=encode(extensions.gen_random_bytes(32),'hex');
 insert into public.counterparty_portal_sessions(tenant_id,party_id,token_hash,expires_at,created_by)
 values(p_tenant_id,p_party_id,encode(extensions.digest(v_token,'sha256'),'hex'),p_expires_at,auth.uid());
 return v_token;
end;
$$;

create or replace function private.get_counterparty_portal_snapshot(p_token text)
returns jsonb language plpgsql security definer
set search_path = ''
as $$
declare v_session public.counterparty_portal_sessions%rowtype; v_party public.parties%rowtype; v_result jsonb;
begin
 if p_token is null or length(p_token)<>64 then raise exception 'لینک دسترسی معتبر نیست'; end if;
 select * into v_session from public.counterparty_portal_sessions s
 where s.token_hash=encode(extensions.digest(p_token,'sha256'),'hex')
  and s.revoked_at is null and s.expires_at>now();
 if not found then raise exception 'لینک دسترسی منقضی یا لغو شده است'; end if;
 select * into v_party from public.parties p
 where p.id=v_session.party_id and p.tenant_id=v_session.tenant_id and p.is_active;
 if not found then raise exception 'دسترسی این شخص غیرفعال شده است'; end if;
 update public.counterparty_portal_sessions set last_used_at=now()
 where id=v_session.id and (last_used_at is null or last_used_at<now()-interval '1 hour');

 select jsonb_build_object(
  'party',jsonb_build_object('display_name',v_party.display_name,'party_type',v_party.party_type,'phone',v_party.phone),
  'invoices',coalesce((select jsonb_agg(to_jsonb(x) order by x.invoice_at desc) from (
    select si.invoice_no,si.invoice_at,si.invoice_kind,si.status,si.payment_status,
     si.subtotal_amount,si.labor_amount,si.amount_paid,si.balance_amount
    from public.sales_invoices si where si.tenant_id=v_session.tenant_id
     and si.buyer_party_id=v_session.party_id and si.status='posted'
    order by si.invoice_at desc limit 50
  ) x),'[]'::jsonb),
  'consignments',coalesce((select jsonb_agg(to_jsonb(x) order by x.received_at desc) from (
    select c.consignment_no,c.received_at,c.origin,c.initial_weight_kg,c.remaining_weight_kg,c.status
    from public.consignments c where c.tenant_id=v_session.tenant_id
     and c.owner_party_id=v_session.party_id and c.status<>'cancelled'
    order by c.received_at desc limit 50
  ) x),'[]'::jsonb),
  'settlements',coalesce((select jsonb_agg(to_jsonb(x) order by x.paid_at desc) from (
    select s.settlement_no,s.amount,s.direction,s.paid_at,s.payment_method,s.reference_no
    from public.settlements s where s.tenant_id=v_session.tenant_id and s.party_id=v_session.party_id
    order by s.paid_at desc limit 50
  ) x),'[]'::jsonb),
  'ledger',coalesce((select jsonb_agg(to_jsonb(y) order by y.entry_date desc,y.entry_no desc) from (
    select x.entry_date,x.entry_no,x.description,x.debit,x.credit,x.running_balance
    from (
     select je.entry_date,je.entry_no,je.description,jl.debit,jl.credit,
      sum(jl.debit-jl.credit) over(order by je.entry_date,je.entry_no,jl.line_no rows unbounded preceding) as running_balance
     from public.journal_entries je join public.journal_lines jl on jl.journal_entry_id=je.id and jl.tenant_id=je.tenant_id
     where je.tenant_id=v_session.tenant_id and je.status='posted' and jl.party_id=v_session.party_id
    ) x order by x.entry_date desc,x.entry_no desc limit 100
  ) y),'[]'::jsonb)
 ) into v_result;
 return v_result;
end;
$$;

create or replace function public.get_counterparty_portal_snapshot(p_token text)
returns jsonb language sql security invoker
set search_path = public, private, pg_temp
as $$ select private.get_counterparty_portal_snapshot(p_token); $$;

create or replace function private.update_counterparty_portal_phone(p_token text,p_phone text)
returns text language plpgsql security definer
set search_path = ''
as $$
declare v_session public.counterparty_portal_sessions%rowtype; v_phone text;
begin
 if p_token is null or length(p_token)<>64 or p_phone is null
   or length(regexp_replace(p_phone,'[^0-9+]','','g'))<8
   or length(regexp_replace(p_phone,'[^0-9+]','','g'))>16 then
  raise exception 'شماره تلفن معتبر وارد کنید';
 end if;
 select * into v_session from public.counterparty_portal_sessions s
 where s.token_hash=encode(extensions.digest(p_token,'sha256'),'hex')
  and s.revoked_at is null and s.expires_at>now();
 if not found then raise exception 'لینک دسترسی منقضی یا لغو شده است'; end if;
 update public.parties set phone=trim(p_phone)
 where id=v_session.party_id and tenant_id=v_session.tenant_id and is_active
 returning phone into v_phone;
 if not found then raise exception 'شخص پیدا نشد یا غیرفعال است'; end if;
 return v_phone;
end;
$$;

create or replace function public.update_counterparty_portal_phone(p_token text,p_phone text)
returns text language sql security invoker
set search_path = public, private, pg_temp
as $$ select private.update_counterparty_portal_phone(p_token,p_phone); $$;

create or replace function public.revoke_counterparty_portal_link(
 p_tenant_id uuid,p_session_id uuid
) returns void language plpgsql
set search_path = public, private, pg_temp
as $$
begin
 if auth.uid() is null or not private.is_tenant_member(p_tenant_id)
  or not private.has_tenant_role(p_tenant_id,array['manager','accountant']::text[]) then
  raise exception 'فقط مدیر یا حسابدار مجاز به لغو لینک است';
 end if;
 update public.counterparty_portal_sessions set revoked_at=now()
 where id=p_session_id and tenant_id=p_tenant_id and revoked_at is null;
 if not found then raise exception 'لینک فعال پیدا نشد'; end if;
end;
$$;

revoke all on function private.get_counterparty_portal_snapshot(text) from public;
revoke all on function private.update_counterparty_portal_phone(text,text) from public;
grant execute on function private.get_counterparty_portal_snapshot(text) to anon,authenticated;
grant execute on function private.update_counterparty_portal_phone(text,text) to anon,authenticated;
revoke all on function public.create_counterparty_portal_link(uuid,uuid,timestamptz) from public,anon;
revoke all on function public.get_counterparty_portal_snapshot(text) from public;
revoke all on function public.update_counterparty_portal_phone(text,text) from public;
revoke all on function public.revoke_counterparty_portal_link(uuid,uuid) from public,anon;
grant execute on function public.create_counterparty_portal_link(uuid,uuid,timestamptz) to authenticated;
grant execute on function public.get_counterparty_portal_snapshot(text) to anon,authenticated;
grant execute on function public.update_counterparty_portal_phone(text,text) to anon,authenticated;
grant execute on function public.revoke_counterparty_portal_link(uuid,uuid) to authenticated;
