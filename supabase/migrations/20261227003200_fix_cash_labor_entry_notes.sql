do $$
declare v_def text; v_next text;
begin
 v_def:=pg_get_functiondef('public.issue_consignment_sales_invoice(uuid,timestamptz,text,jsonb,text,numeric,jsonb,text,text,text)'::regprocedure);
 v_next:=replace(v_def,'nullif(trim(p_notes),'' '')','nullif(trim(p_notes),'''')');
 if v_next=v_def then raise exception 'labor note normalization target not found'; end if;
 execute v_next;
end;
$$;