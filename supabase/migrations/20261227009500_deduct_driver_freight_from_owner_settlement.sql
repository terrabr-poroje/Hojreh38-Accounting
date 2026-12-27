do $$
declare
  v_def text;
  v_next text;
begin
  v_def:=pg_get_functiondef('public.record_consignment_owner_settlement(uuid,jsonb,timestamptz,text,text)'::regprocedure);
  v_next:=replace(v_def,'v_owner_expenses numeric(18,2) := 0;','v_owner_expenses numeric(18,2) := 0;'||chr(10)||'  v_owner_freight numeric(18,2) := 0;');
  v_next:=replace(v_next,
    'v_total_due := round(v_sales_net-v_commission-v_owner_expenses-v_prior_paid-v_returned_owner_share,2);',
    'v_owner_freight := case when v_consignment.freight_charged_to=''owner'' then coalesce(v_consignment.freight_amount,0) else 0 end;'||chr(10)||
    '  v_total_due := round(v_sales_net-v_commission-v_owner_expenses-v_owner_freight-v_prior_paid-v_returned_owner_share,2);');
  if v_next=v_def or position('v_owner_freight' in v_next)=0 then raise exception 'owner freight settlement patch did not match'; end if;
  execute v_next;
end;
$$;