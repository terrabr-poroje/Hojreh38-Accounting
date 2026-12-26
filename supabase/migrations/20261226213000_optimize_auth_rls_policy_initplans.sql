drop policy if exists platform_owners_self_read on public.platform_owners;
create policy platform_owners_self_read
on public.platform_owners for select to authenticated
using (user_id = (select auth.uid()) and is_active);

drop policy if exists staff_profiles_select on public.staff_profiles;
create policy staff_profiles_select
on public.staff_profiles for select to authenticated
using (
  user_id = (select auth.uid())
  or private.has_tenant_role(tenant_id, array['manager']::text[])
);

drop policy if exists tenant_applications_read on public.tenant_applications;
create policy tenant_applications_read
on public.tenant_applications for select to authenticated
using (
  requester_user_id = (select auth.uid())
  or private.is_platform_owner()
);

drop policy if exists tenant_applications_submit on public.tenant_applications;
create policy tenant_applications_submit
on public.tenant_applications for insert to authenticated
with check (
  requester_user_id = (select auth.uid())
  and status = 'pending'
  and reviewed_by is null
  and reviewed_at is null
);

drop policy if exists memberships_select on public.tenant_memberships;
create policy memberships_select
on public.tenant_memberships for select to authenticated
using (
  user_id = (select auth.uid())
  or private.has_tenant_role(tenant_id, array['manager']::text[])
);