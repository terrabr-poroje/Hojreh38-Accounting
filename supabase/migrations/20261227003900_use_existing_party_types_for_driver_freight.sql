do $$
declare v_def text; v_next text;
begin
 v_def:=pg_get_functiondef('public.set_consignment_driver_freight(uuid,uuid,uuid,numeric,text,text,text)'::regprocedure);
 v_next:=replace(v_def,'party_type in (''driver'',''both'')','party_type in (''other'',''both'')');
 if v_next=v_def then raise exception 'driver party type validation patch did not match'; end if;
 execute v_next;
end;
$$;