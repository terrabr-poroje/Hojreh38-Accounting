create or replace function public.audit_row_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  row_data jsonb;
  record_key text;
  v_tenant_id uuid;
begin
  if tg_op = 'DELETE' then
    row_data := to_jsonb(old);
  else
    row_data := to_jsonb(new);
  end if;

  record_key := coalesce(row_data->>'id', row_data->>'user_id');
  v_tenant_id := nullif(row_data->>'tenant_id', '')::uuid;

  if v_tenant_id is null then
    raise exception 'ثبت رویداد بدون شناسه حجره مجاز نیست';
  end if;

  insert into public.audit_log(
    tenant_id, table_name, record_id, operation, actor_id, old_data, new_data
  )
  values (
    v_tenant_id, tg_table_name, record_key, tg_op, auth.uid(),
    case when tg_op in ('UPDATE','DELETE') then to_jsonb(old) else null end,
    case when tg_op in ('INSERT','UPDATE') then to_jsonb(new) else null end
  );

  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$function$;