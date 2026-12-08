-- 0255: make the public job-board view run as the caller.
--
-- Supabase's security advisor flags public_job_postings because a normal view
-- executes with its owner's rights. The view is intentionally public, but the
-- organization join does not need owner rights: anon only needs the id and
-- name of organizations that currently have an active posting, and only for
-- the board's join. Column-scoped grants keep the rest of both base tables
-- closed to anon.

revoke select on public.organizations from anon;
grant select (id, name) on public.organizations to anon;

drop policy if exists "Anon can read organizations with active job postings"
  on public.organizations;
create policy "Anon can read organizations with active job postings"
  on public.organizations for select
  to anon
  using (
    id in (
      select organization_id
      from public.hr_job_postings
      where status = 'active'
    )
  );

alter view public.public_job_postings set (security_invoker = true);
