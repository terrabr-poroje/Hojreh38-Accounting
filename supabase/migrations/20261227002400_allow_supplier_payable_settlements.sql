do $$
declare
  v_def text;
  v_next text;
begin
  v_def:=pg_get_functiondef('public.record_general_financial_voucher(uuid,text,uuid,uuid,numeric,jsonb,timestamptz,text,text)'::regprocedure);
  v_next:=replace(v_def,
    'and account_class=v_required_class;',
    'and (account_class=v_required_class or (p_voucher_type=''payment'' and account_class=''liability''));');
  v_next:=replace(v_next,
    'if not found then raise exception ''سرفصل هزینه یا درآمد معتبر انتخاب نشده است''; end if;',
    'if not found then raise exception ''سرفصل هزینه، درآمد یا بدهی معتبر انتخاب نشده است''; end if;'||chr(10)||
    ' if p_voucher_type=''payment'' and v_category.account_class=''liability'' and p_party_id is null then raise exception ''طرف حساب برای پرداخت بدهی الزامی است''; end if;');
  if v_next=v_def then raise exception 'general voucher liability settlement patch did not match'; end if;
  execute v_next;
end;
$$;