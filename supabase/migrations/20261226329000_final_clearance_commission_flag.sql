do $$
declare v_def text; v_old text; v_new text;
begin
 v_def:=pg_get_functiondef('public.finalize_consignment_clearance(uuid,text)'::regprocedure);
 v_old:=$old$coalesce(sum(case when cs.commission_percent_rate>0 then round((cs.gross_amount-cs.discount_amount)*cs.commission_percent_rate/100,2)
    else round(cs.weight_kg*cs.commission_per_kg+cs.units*cs.commission_per_unit,2) end),0)$old$;
 v_new:=$new$coalesce(sum(case when cs.use_consignment_commission then
    case when cs.commission_percent_rate>0 then round((cs.gross_amount-cs.discount_amount)*cs.commission_percent_rate/100,2)
    else round(cs.weight_kg*cs.commission_per_kg+cs.units*cs.commission_per_unit,2) end
    else 0 end),0)$new$;
 if position(v_old in v_def)=0 then raise exception 'final clearance commission expression not found'; end if;
 v_def:=replace(v_def,v_old,v_new);

 v_old:=$old$select coalesce(sum(srl.amount - case when cs.commission_percent_rate>0
   then round(srl.amount*cs.commission_percent_rate/100,2)
   else round(srl.weight_kg*cs.commission_per_kg+srl.quantity*cs.commission_per_unit,2) end),0)$old$;
 v_new:=$new$select coalesce(sum(srl.amount - case when cs.use_consignment_commission then
   case when cs.commission_percent_rate>0
     then round(srl.amount*cs.commission_percent_rate/100,2)
     else round(srl.weight_kg*cs.commission_per_kg+srl.quantity*cs.commission_per_unit,2) end
   else 0 end),0)$new$;
 if position(v_old in v_def)=0 then raise exception 'final clearance returned commission expression not found'; end if;
 v_def:=replace(v_def,v_old,v_new);
 execute v_def;
end;
$$;
