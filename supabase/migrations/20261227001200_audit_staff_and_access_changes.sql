drop trigger if exists audit_staff_profiles on public.staff_profiles;
create trigger audit_staff_profiles after insert or update or delete on public.staff_profiles
for each row execute function public.audit_row_change();

drop trigger if exists audit_tenant_memberships on public.tenant_memberships;
create trigger audit_tenant_memberships after insert or update or delete on public.tenant_memberships
for each row execute function public.audit_row_change();

drop trigger if exists audit_member_permissions on public.member_permissions;
create trigger audit_member_permissions after insert or update or delete on public.member_permissions
for each row execute function public.audit_row_change();

drop trigger if exists audit_device_registry on public.device_registry;
create trigger audit_device_registry after insert or update or delete on public.device_registry
for each row execute function public.audit_row_change();

drop trigger if exists audit_counterparty_portal_sessions on public.counterparty_portal_sessions;
create trigger audit_counterparty_portal_sessions after insert or update or delete on public.counterparty_portal_sessions
for each row execute function public.audit_row_change();
