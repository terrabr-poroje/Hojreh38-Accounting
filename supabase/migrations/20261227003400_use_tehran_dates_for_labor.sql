do $$
declare v_def text; v_next text;
begin
 v_def:=pg_get_functiondef('public.record_credit_labor_aggregate(uuid,date,uuid[],jsonb,text,text)'::regprocedure);
 v_next:=replace(v_def,'si.invoice_at::date<>p_entry_date','(si.invoice_at at time zone ''Asia/Tehran'')::date<>p_entry_date');
 if v_next=v_def then raise exception 'credit labor business date target not found'; end if;
 execute v_next;

 v_def:=pg_get_functiondef('public.issue_consignment_sales_invoice(uuid,timestamptz,text,jsonb,text,numeric,jsonb,text,text,text)'::regprocedure);
 v_next:=replace(v_def,'p_invoice_at::date','(p_invoice_at at time zone ''Asia/Tehran'')::date');
 if v_next=v_def then raise exception 'invoice business date target not found'; end if;
 execute v_next;
end;
$$;