/* 0281_hiring_application_admin_writes.sql
   ADR-0020's role rule places employer-side application writes with owners
   and admins. Migration 0268 correctly scoped reads by the hiring module but
   left status updates open to every active member in that module, including
   viewer and consultant seats through org_member_has_module's unscoped
   branch. Keep the read scope; narrow the write to the same role boundary the
   native core enforces. Candidate self-withdrawal is governed by the separate
   ownership policies and guard trigger and is unchanged. */

drop policy if exists "Org members can update application status"
  on public.candidate_applications;

create policy "Org admins can update application status"
  on public.candidate_applications for update to authenticated
  using (
    exists (
      select 1 from public.hr_job_postings jp
      where jp.id = candidate_applications.job_posting_id
        and public.is_org_admin(jp.organization_id, (select auth.uid()))
    )
  )
  with check (
    exists (
      select 1 from public.hr_job_postings jp
      where jp.id = candidate_applications.job_posting_id
        and public.is_org_admin(jp.organization_id, (select auth.uid()))
    )
  );
