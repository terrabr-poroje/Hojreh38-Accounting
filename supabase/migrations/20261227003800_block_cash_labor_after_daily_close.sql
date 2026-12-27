do $$
declare v_def text; v_next text; v_old text; v_new text;
begin
 v_def:=pg_get_functiondef('public.issue_consignment_sales_invoice(uuid,timestamptz,text,jsonb,text,numeric,jsonb,text,text,text)'::regprocedure);
 v_old:='if p_invoice_kind=''cash'' and v_labor>0 then';
 v_new:='if p_invoice_kind=''cash'' and v_labor>0 then
    if exists(select 1 from public.daily_labor_closures dlc where dlc.tenant_id=v_tenant_id and dlc.closure_date=coalesce((p_invoice_at at time zone ''Asia/Tehran'')::date,current_date) and dlc.status=''posted'') then
      raise exception ''روز کارگری بسته است؛ برای ثبت فاکتور نقدی جدید ابتدا گزارش کارگری را با دلیل بازگشایی کنید'';
    end if;';
 v_next:=replace(v_def,v_old,v_new);
 if v_next=v_def then raise exception 'cash labor closed-day guard target not found'; end if;
 execute v_next;
end;
$$;