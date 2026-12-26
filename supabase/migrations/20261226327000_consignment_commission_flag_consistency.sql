do $$
declare
 v_def text;
 v_old text;
 v_new text;
begin
 v_def:=pg_get_functiondef('public.record_consignment_owner_settlement(uuid,jsonb,timestamptz,text,text)'::regprocedure);
 v_old:=$old$coalesce(sum(case when cs.commission_percent_rate>0
      then round((cs.gross_amount-cs.discount_amount)*cs.commission_percent_rate/100,2)
      else round(cs.weight_kg*cs.commission_per_kg+cs.units*cs.commission_per_unit,2) end),0)$old$;
 v_new:=$new$coalesce(sum(case when cs.use_consignment_commission then
      case when cs.commission_percent_rate>0
        then round((cs.gross_amount-cs.discount_amount)*cs.commission_percent_rate/100,2)
        else round(cs.weight_kg*cs.commission_per_kg+cs.units*cs.commission_per_unit,2)
      end else 0 end),0)$new$;
 if position(v_old in v_def)=0 then raise exception 'settlement commission expression not found'; end if;
 v_def:=replace(v_def,v_old,v_new);

 v_old:=$old$select coalesce(sum(srl.amount - case when cs.commission_percent_rate>0
      then round(srl.amount*cs.commission_percent_rate/100,2)
      else round(srl.weight_kg*cs.commission_per_kg+srl.quantity*cs.commission_per_unit,2) end),0)$old$;
 v_new:=$new$select coalesce(sum(srl.amount - case when cs.use_consignment_commission then
      case when cs.commission_percent_rate>0
        then round(srl.amount*cs.commission_percent_rate/100,2)
        else round(srl.weight_kg*cs.commission_per_kg+srl.quantity*cs.commission_per_unit,2)
      end else 0 end),0)$new$;
 if position(v_old in v_def)=0 then raise exception 'settlement return commission expression not found'; end if;
 v_def:=replace(v_def,v_old,v_new);
 execute v_def;

 v_def:=pg_get_viewdef('public.v_consignment_financial_summary'::regclass,true);
 v_old:=$old$CASE
                    WHEN cs.commission_percent_rate > 0::numeric THEN round(x.amount * cs.commission_percent_rate / 100::numeric, 2)
                    ELSE round(x.weight_kg * cs.commission_per_kg + x.quantity * cs.commission_per_unit, 2)
                END$old$;
 v_new:=$new$CASE
                    WHEN cs.use_consignment_commission THEN
                      CASE
                        WHEN cs.commission_percent_rate > 0::numeric THEN round(x.amount * cs.commission_percent_rate / 100::numeric, 2)
                        ELSE round(x.weight_kg * cs.commission_per_kg + x.quantity * cs.commission_per_unit, 2)
                      END
                    ELSE 0::numeric
                END$new$;
 if position(v_old in v_def)=0 then raise exception 'financial summary return commission expression not found'; end if;
 v_def:=replace(v_def,v_old,v_new);
 execute 'create or replace view public.v_consignment_financial_summary with (security_invoker=true) as '||v_def;

 v_def:=pg_get_viewdef('public.v_consignment_clearance_preview'::regclass,true);
 v_old:=$old$CASE
                    WHEN cs.commission_percent_rate > 0::numeric THEN round(x.amount * cs.commission_percent_rate / 100::numeric, 2)
                    ELSE round(x.weight_kg * cs.commission_per_kg + x.quantity * cs.commission_per_unit, 2)
                END$old$;
 v_new:=$new$CASE
                    WHEN cs.use_consignment_commission THEN
                      CASE
                        WHEN cs.commission_percent_rate > 0::numeric THEN round(x.amount * cs.commission_percent_rate / 100::numeric, 2)
                        ELSE round(x.weight_kg * cs.commission_per_kg + x.quantity * cs.commission_per_unit, 2)
                      END
                    ELSE 0::numeric
                END$new$;
 if position(v_old in v_def)=0 then raise exception 'clearance preview return commission expression not found'; end if;
 v_def:=replace(v_def,v_old,v_new);
 execute 'create or replace view public.v_consignment_clearance_preview with (security_invoker=true) as '||v_def;
end;
$$;
