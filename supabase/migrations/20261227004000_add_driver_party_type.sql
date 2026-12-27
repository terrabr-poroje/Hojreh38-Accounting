alter table public.parties drop constraint if exists parties_party_type_check;
alter table public.parties add constraint parties_party_type_check
  check (party_type = any (array['supplier'::text,'buyer'::text,'both'::text,'other'::text,'driver'::text]));

do $$
declare v_def text; v_next text;
begin
 v_def:=pg_get_functiondef('public.set_consignment_driver_freight(uuid,uuid,uuid,numeric,text,text,text)'::regprocedure);
 v_next:=replace(v_def,'party_type in (''other'',''both'')','party_type in (''driver'',''both'')');
 if v_next=v_def then raise exception 'driver party type validation patch did not match'; end if;
 execute v_next;
end;
$$;