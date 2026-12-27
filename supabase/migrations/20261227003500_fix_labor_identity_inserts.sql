do $$
declare v_def text; v_next text; v_old text; v_new text;
begin
 v_def:=pg_get_functiondef('public.record_credit_labor_aggregate(uuid,date,uuid[],jsonb,text,text)'::regprocedure);
 v_old:='insert into public.labor_entries(
  tenant_id,entry_no,entry_type,entry_date,amount,source_invoice_ids,notes,status,created_by,voucher_id,idempotency_key
 ) values(
  p_tenant_id,nextval(''public.labor_entries_entry_no_seq''),''credit_aggregate'',p_entry_date,
  round(v_expected,2),p_invoice_ids,nullif(trim(p_notes),''''),''posted'',auth.uid(),v_voucher_id,v_key
 ) returning id into v_entry_id;';
 v_new:='insert into public.labor_entries(
  tenant_id,entry_type,entry_date,amount,source_invoice_ids,notes,status,created_by,voucher_id,idempotency_key
 ) values(
  p_tenant_id,''credit_aggregate'',p_entry_date,
  round(v_expected,2),p_invoice_ids,nullif(trim(p_notes),''''),''posted'',auth.uid(),v_voucher_id,v_key
 ) returning id into v_entry_id;';
 v_next:=replace(v_def,v_old,v_new);
 if v_next=v_def then raise exception 'credit labor identity insert target not found'; end if;
 execute v_next;

 v_def:=pg_get_functiondef('public.issue_consignment_sales_invoice(uuid,timestamptz,text,jsonb,text,numeric,jsonb,text,text,text)'::regprocedure);
 v_old:='insert into public.labor_entries(tenant_id,entry_no,entry_type,entry_date,amount,source_invoice_ids,notes,status,created_by,idempotency_key)
    values(v_tenant_id,nextval(''public.labor_entries_entry_no_seq''),''cash_invoice_auto'',coalesce((p_invoice_at at time zone ''Asia/Tehran'')::date,current_date),v_labor,array[v_invoice_id],nullif(trim(p_notes),''''),''posted'',auth.uid(),case when v_key is null then null else ''cash-invoice-labor:''||v_key end);';
 v_new:='insert into public.labor_entries(tenant_id,entry_type,entry_date,amount,source_invoice_ids,notes,status,created_by,idempotency_key)
    values(v_tenant_id,''cash_invoice_auto'',coalesce((p_invoice_at at time zone ''Asia/Tehran'')::date,current_date),v_labor,array[v_invoice_id],nullif(trim(p_notes),''''),''posted'',auth.uid(),case when v_key is null then null else ''cash-invoice-labor:''||v_key end);';
 v_next:=replace(v_def,v_old,v_new);
 if v_next=v_def then raise exception 'cash labor identity insert target not found'; end if;
 execute v_next;
end;
$$;