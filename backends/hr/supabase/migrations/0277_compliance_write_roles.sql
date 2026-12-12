-- Close the compliance write path to read-only seats.
--
-- The role contract is explicit: a viewer writes nothing, and a consultant
-- is a read/scoped outside adviser. compliance_tasks and
-- compliance_findings nevertheless used is_org_member, so either seat could
-- create, change and delete compliance records directly through REST when
-- their scope included Compliance. Workspace members ('member',
-- 'professional', 'manager', 'admin' and 'owner') keep the collaborative
-- write access the product documents for these two tables.
--
-- Rollback:
--   alter policy "Members can manage compliance findings" on public.compliance_findings
--     using (public.is_org_member(organization_id, (select auth.uid())))
--     with check (public.is_org_member(organization_id, (select auth.uid())));
--   restore the prior compliance_tasks predicate from the schema archive;
--   drop function public.is_org_workspace_writer(uuid, uuid);

create or replace function public.is_org_workspace_writer(
  check_org_id uuid,
  check_user_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select public.is_admin(check_user_id) or exists (
    select 1 from public.organization_members om
    where om.organization_id = check_org_id
      and om.user_id = check_user_id
      and om.status = 'active'
      and om.role not in ('consultant', 'viewer')
      and (om.access_expires_at is null or om.access_expires_at > now())
  );
$$;

revoke all on function public.is_org_workspace_writer(uuid, uuid) from public, anon;
grant execute on function public.is_org_workspace_writer(uuid, uuid) to authenticated;

alter table public.compliance_findings enable row level security;
alter table public.compliance_tasks enable row level security;

drop policy if exists "Members can manage compliance findings" on public.compliance_findings;
drop policy if exists "Members can read compliance findings" on public.compliance_findings;
drop policy if exists "Workspace members can insert compliance findings" on public.compliance_findings;
drop policy if exists "Workspace members can update compliance findings" on public.compliance_findings;
drop policy if exists "Workspace members can delete compliance findings" on public.compliance_findings;
create policy "Members can read compliance findings"
  on public.compliance_findings
  for select
  to authenticated
  using (public.is_org_member(organization_id, (select auth.uid())));
create policy "Workspace members can insert compliance findings"
  on public.compliance_findings
  for insert
  to authenticated
  with check (public.is_org_workspace_writer(organization_id, (select auth.uid())));
create policy "Workspace members can update compliance findings"
  on public.compliance_findings
  for update
  to authenticated
  using (public.is_org_workspace_writer(organization_id, (select auth.uid())))
  with check (public.is_org_workspace_writer(organization_id, (select auth.uid())));
create policy "Workspace members can delete compliance findings"
  on public.compliance_findings
  for delete
  to authenticated
  using (public.is_org_workspace_writer(organization_id, (select auth.uid())));

drop policy if exists "Org members can manage compliance tasks" on public.compliance_tasks;
drop policy if exists "Org members can read compliance tasks" on public.compliance_tasks;
drop policy if exists "Workspace members can insert compliance tasks" on public.compliance_tasks;
drop policy if exists "Workspace members can update compliance tasks" on public.compliance_tasks;
drop policy if exists "Workspace members can delete compliance tasks" on public.compliance_tasks;
create policy "Org members can read compliance tasks"
  on public.compliance_tasks
  for select
  to authenticated
  using (public.is_org_member(organization_id, (select auth.uid())));
create policy "Workspace members can insert compliance tasks"
  on public.compliance_tasks
  for insert
  to authenticated
  with check (public.is_org_workspace_writer(organization_id, (select auth.uid())));
create policy "Workspace members can update compliance tasks"
  on public.compliance_tasks
  for update
  to authenticated
  using (public.is_org_workspace_writer(organization_id, (select auth.uid())))
  with check (public.is_org_workspace_writer(organization_id, (select auth.uid())));
create policy "Workspace members can delete compliance tasks"
  on public.compliance_tasks
  for delete
  to authenticated
  using (public.is_org_workspace_writer(organization_id, (select auth.uid())));
