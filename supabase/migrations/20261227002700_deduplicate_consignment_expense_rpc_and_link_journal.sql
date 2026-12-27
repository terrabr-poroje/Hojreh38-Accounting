drop function if exists public.record_consignment_expense(uuid,uuid,text,numeric,text,uuid,uuid,uuid,timestamptz,text,text,text);
alter table public.consignment_expenses drop column if exists party_id;
alter table public.consignment_expenses drop column if exists expense_account_id;

do $$
declare
  v_def text;
  v_next text;
begin
  v_def:=pg_get_functiondef('public.record_consignment_expense(uuid,uuid,text,numeric,text,text,uuid,timestamptz,text,text,text)'::regprocedure);
  v_next:=replace(v_def,'v_expense_code text;','v_expense_code text; v_journal_id uuid;');
  v_next:=replace(v_next,'perform public.post_balanced_journal_entry(','v_journal_id:=public.post_balanced_journal_entry(');
  v_next:=replace(v_next,'  return v_expense_id;','  update public.consignment_expenses set journal_entry_id=v_journal_id where id=v_expense_id and tenant_id=p_tenant_id;'||chr(10)||'  return v_expense_id;');
  if v_next=v_def or position('v_journal_id' in v_next)=0 then
    raise exception 'consignment expense journal link patch did not match';
  end if;
  execute v_next;
end;
$$;