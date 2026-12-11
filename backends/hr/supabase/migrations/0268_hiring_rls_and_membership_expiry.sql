/* 0268: close the hiring tenancy hole and align organization bootstrap with
   scoped-access expiry.

   0118 attempted to enable row security before the hiring tables existed;
   every ALTER TABLE IF EXISTS was a no-op on a fresh schema and the later
   CREATE TABLE statements left the tables with RLS disabled. Enable it now
   and rebuild the policies on the same membership helpers the rest of the
   workspace uses: active, unexpired membership in a non-closing organization,
   with owner and admin both recognized as organization administrators.

   create_organization() also predates scoped consultant expiry in its
   duplicate-membership guard. An expired membership grants no access, so it
   must not make bootstrap return an organization the caller cannot enter.
   The same guard used composite IS NOT NULL tests; with access_expires_at
   null those tests are false even when a row exists, so FOUND is now the
   row-existence test.

   Rollback: no safe down migration. Re-disabling RLS or restoring the raw
   membership predicates would reopen the cross-tenant exposure. */

-- ── Hiring tables: enable the boundary 0118 meant to enable ──────────────

alter table public.hr_candidates enable row level security;
alter table public.hr_evidence_screening enable row level security;
alter table public.hr_work_samples enable row level security;
alter table public.hr_defense_interviews enable row level security;
alter table public.hr_authenticity_scores enable row level security;
alter table public.hr_job_postings enable row level security;

-- ── hr_candidates ────────────────────────────────────────────────────────

drop policy if exists "Org members can read candidates" on public.hr_candidates;
drop policy if exists "Org admins can insert candidates" on public.hr_candidates;
drop policy if exists "Org admins can update candidates" on public.hr_candidates;
drop policy if exists "Org admins can delete candidates" on public.hr_candidates;

create policy "Org members can read candidates"
  on public.hr_candidates for select to authenticated
  using (public.is_org_member(organization_id, (select auth.uid())));

create policy "Org admins can insert candidates"
  on public.hr_candidates for insert to authenticated
  with check (public.is_org_admin(organization_id, (select auth.uid())));

create policy "Org admins can update candidates"
  on public.hr_candidates for update to authenticated
  using (public.is_org_admin(organization_id, (select auth.uid())))
  with check (public.is_org_admin(organization_id, (select auth.uid())));

create policy "Org admins can delete candidates"
  on public.hr_candidates for delete to authenticated
  using (public.is_org_admin(organization_id, (select auth.uid())));

-- ── Evidence, work samples, interviews and scores through their candidate ─

drop policy if exists "Org members can read evidence screening" on public.hr_evidence_screening;
drop policy if exists "Org admins can manage evidence screening" on public.hr_evidence_screening;

create policy "Org members can read evidence screening"
  on public.hr_evidence_screening for select to authenticated
  using (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_evidence_screening.candidate_id
        and public.is_org_member(c.organization_id, (select auth.uid()))
    )
  );

create policy "Org admins can insert evidence screening"
  on public.hr_evidence_screening for insert to authenticated
  with check (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_evidence_screening.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  );

create policy "Org admins can update evidence screening"
  on public.hr_evidence_screening for update to authenticated
  using (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_evidence_screening.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  )
  with check (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_evidence_screening.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  );

create policy "Org admins can delete evidence screening"
  on public.hr_evidence_screening for delete to authenticated
  using (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_evidence_screening.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  );

drop policy if exists "Org members can read work samples" on public.hr_work_samples;
drop policy if exists "Org admins can manage work samples" on public.hr_work_samples;

create policy "Org members can read work samples"
  on public.hr_work_samples for select to authenticated
  using (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_work_samples.candidate_id
        and public.is_org_member(c.organization_id, (select auth.uid()))
    )
  );

create policy "Org admins can insert work samples"
  on public.hr_work_samples for insert to authenticated
  with check (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_work_samples.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  );

create policy "Org admins can update work samples"
  on public.hr_work_samples for update to authenticated
  using (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_work_samples.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  )
  with check (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_work_samples.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  );

create policy "Org admins can delete work samples"
  on public.hr_work_samples for delete to authenticated
  using (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_work_samples.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  );

drop policy if exists "Org members can read interviews" on public.hr_defense_interviews;
drop policy if exists "Org admins can manage interviews" on public.hr_defense_interviews;

create policy "Org members can read interviews"
  on public.hr_defense_interviews for select to authenticated
  using (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_defense_interviews.candidate_id
        and public.is_org_member(c.organization_id, (select auth.uid()))
    )
  );

create policy "Org admins can insert interviews"
  on public.hr_defense_interviews for insert to authenticated
  with check (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_defense_interviews.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  );

create policy "Org admins can update interviews"
  on public.hr_defense_interviews for update to authenticated
  using (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_defense_interviews.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  )
  with check (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_defense_interviews.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  );

create policy "Org admins can delete interviews"
  on public.hr_defense_interviews for delete to authenticated
  using (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_defense_interviews.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  );

drop policy if exists "Org members can read authenticity scores" on public.hr_authenticity_scores;
drop policy if exists "Org admins can manage authenticity scores" on public.hr_authenticity_scores;

create policy "Org members can read authenticity scores"
  on public.hr_authenticity_scores for select to authenticated
  using (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_authenticity_scores.candidate_id
        and public.is_org_member(c.organization_id, (select auth.uid()))
    )
  );

create policy "Org admins can insert authenticity scores"
  on public.hr_authenticity_scores for insert to authenticated
  with check (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_authenticity_scores.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  );

create policy "Org admins can update authenticity scores"
  on public.hr_authenticity_scores for update to authenticated
  using (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_authenticity_scores.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  )
  with check (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_authenticity_scores.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  );

create policy "Org admins can delete authenticity scores"
  on public.hr_authenticity_scores for delete to authenticated
  using (
    exists (
      select 1 from public.hr_candidates c
      where c.id = hr_authenticity_scores.candidate_id
        and public.is_org_admin(c.organization_id, (select auth.uid()))
    )
  );

-- ── Job postings ─────────────────────────────────────────────────────────
-- The separate anon policy from 0167 intentionally remains: it is limited to
-- active postings and column grants omit the employer-internal fields.

drop policy if exists "Org members can read job postings" on public.hr_job_postings;
drop policy if exists "Org admins can manage job postings" on public.hr_job_postings;

create policy "Org members can read job postings"
  on public.hr_job_postings for select to authenticated
  using (public.is_org_member(organization_id, (select auth.uid())));

create policy "Org admins can insert job postings"
  on public.hr_job_postings for insert to authenticated
  with check (public.is_org_admin(organization_id, (select auth.uid())));

create policy "Org admins can update job postings"
  on public.hr_job_postings for update to authenticated
  using (public.is_org_admin(organization_id, (select auth.uid())))
  with check (public.is_org_admin(organization_id, (select auth.uid())));

create policy "Org admins can delete job postings"
  on public.hr_job_postings for delete to authenticated
  using (public.is_org_admin(organization_id, (select auth.uid())));

-- ── Candidate portal employer access ─────────────────────────────────────
-- 0166 put this join behind a security-definer predicate because a direct
-- candidate_applications subquery recursively re-enters that table's
-- candidate-ownership policies. Keep that shape. Employer access uses the
-- hiring-module predicate everywhere here: these rows carry resumes and
-- cover letters, so a scoped member without hiring access must not reach
-- them merely because their organization membership is active.
create or replace function public.profile_applied_to_member_org(p_candidate_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.candidate_applications ca
    join public.hr_job_postings jp on jp.id = ca.job_posting_id
    where ca.candidate_id = p_candidate_id
      and public.org_member_has_module(jp.organization_id, (select auth.uid()), 'hiring')
  )
$$;

revoke execute on function public.profile_applied_to_member_org(uuid) from public, anon;
grant execute on function public.profile_applied_to_member_org(uuid) to authenticated;

drop policy if exists "Org members can read applications to their postings" on public.candidate_applications;
drop policy if exists "Org members can update application status" on public.candidate_applications;
drop policy if exists "Org members can read applicant profiles" on public.candidate_profiles;

create policy "Org members can read applications to their postings"
  on public.candidate_applications for select to authenticated
  using (
    exists (
      select 1 from public.hr_job_postings jp
      where jp.id = candidate_applications.job_posting_id
        and public.org_member_has_module(jp.organization_id, (select auth.uid()), 'hiring')
    )
  );

create policy "Org members can update application status"
  on public.candidate_applications for update to authenticated
  using (
    exists (
      select 1 from public.hr_job_postings jp
      where jp.id = candidate_applications.job_posting_id
        and public.org_member_has_module(jp.organization_id, (select auth.uid()), 'hiring')
    )
  )
  with check (
    exists (
      select 1 from public.hr_job_postings jp
      where jp.id = candidate_applications.job_posting_id
        and public.org_member_has_module(jp.organization_id, (select auth.uid()), 'hiring')
    )
  );

create policy "Org members can read applicant profiles"
  on public.candidate_profiles for select to authenticated
  using (public.profile_applied_to_member_org(id));

-- ── Expired memberships are not a usable duplicate organization ──────────

create or replace function public.create_organization(org_name text, org_legal_name text default null::text)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'auth'
as $$
declare
  cfg public.platform_capacity_config;
  current_count integer;
  new_org public.organizations;
  existing_membership public.organization_members;
  user_email text;
  existing_waiting uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'not authenticated';
  end if;

  -- Fast path: caller already has an active, unexpired membership in an
  -- organization that is not closing. An expired or closing-org membership
  -- grants no access and must not return an unusable org.
  select om.* into existing_membership
  from public.organization_members om
  join public.organizations o on o.id = om.organization_id
  where om.user_id = auth.uid()
    and om.status = 'active'
    and (om.access_expires_at is null or om.access_expires_at > now())
    and o.deletion_requested_at is null
  limit 1;

  if found then
    select * into new_org from public.organizations where id = existing_membership.organization_id;
    if found then
      return jsonb_build_object(
        'id', new_org.id,
        'name', new_org.name,
        'legal_name', new_org.legal_name,
        'created_by', new_org.created_by,
        'created_at', new_org.created_at,
        'member_role', existing_membership.role
      );
    end if;
  end if;

  select * into cfg from public.platform_capacity_config where id = 1 for update;
  if not found then
    raise exception 'capacity configuration missing';
  end if;

  -- Re-check inside the serialized section; this is the guard against the
  -- duplicate-tenant race documented in 0248, now with the same expiry rule.
  select om.* into existing_membership
  from public.organization_members om
  join public.organizations o on o.id = om.organization_id
  where om.user_id = auth.uid()
    and om.status = 'active'
    and (om.access_expires_at is null or om.access_expires_at > now())
    and o.deletion_requested_at is null
  limit 1;

  if found then
    select * into new_org from public.organizations where id = existing_membership.organization_id;
    if found then
      return jsonb_build_object(
        'id', new_org.id,
        'name', new_org.name,
        'legal_name', new_org.legal_name,
        'created_by', new_org.created_by,
        'created_at', new_org.created_at,
        'member_role', existing_membership.role
      );
    end if;
  end if;

  insert into public.organization_admission_log(event_type, user_id, details)
  values ('capacity_check', auth.uid(), jsonb_build_object(
    'capacity_limit', cfg.capacity_limit,
    'capacity_mode', cfg.capacity_mode,
    'enforcement_enabled', cfg.capacity_enforcement_enabled
  ));

  select count(*) into current_count from public.organizations;

  if cfg.capacity_enforcement_enabled and cfg.capacity_mode <> 'unlimited' and current_count >= cfg.capacity_limit then
    if cfg.capacity_mode = 'waitlist' then
      select id into existing_waiting
      from public.organization_admission_waitlist
      where user_id = auth.uid() and status = 'waiting';

      if existing_waiting is null then
        user_email := (select email from auth.users where id = auth.uid());
        insert into public.organization_admission_waitlist(user_id, email, requested_name, status, source)
        values (auth.uid(), user_email, org_name, 'waiting', 'create_organization');
      end if;

      insert into public.organization_admission_log(event_type, user_id, details)
      values ('waitlist_joined', auth.uid(), jsonb_build_object('requested_name', org_name));

      return jsonb_build_object('error', 'WAITLIST');
    end if;

    insert into public.organization_admission_log(event_type, user_id, details)
    values ('capacity_reached', auth.uid(), jsonb_build_object(
      'current_count', current_count,
      'capacity_limit', cfg.capacity_limit
    ));

    return jsonb_build_object('error', 'CAPACITY_REACHED');
  end if;

  insert into public.organizations(name, legal_name, created_by)
  values (org_name, org_legal_name, auth.uid())
  returning * into new_org;

  insert into public.organization_members(organization_id, user_id, role, status)
  values (new_org.id, auth.uid(), 'owner', 'active');

  insert into public.organization_admission_log(event_type, user_id, details)
  values ('organization_created', auth.uid(), jsonb_build_object(
    'organization_id', new_org.id,
    'organization_name', new_org.name
  ));

  return jsonb_build_object(
    'id', new_org.id,
    'name', new_org.name,
    'legal_name', new_org.legal_name,
    'created_by', new_org.created_by,
    'created_at', new_org.created_at,
    'member_role', 'owner'
  );
end;
$$;

revoke all on function public.create_organization(text, text) from public;
grant execute on function public.create_organization(text, text) to authenticated;
grant execute on function public.create_organization(text, text) to service_role;

-- An expired owner is not an active owner under the workspace invariant. Do
-- not use that stale row to block the person from severing it.
create or replace function public.leave_organization(p_organization_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_me public.organization_members%rowtype;
begin
  if auth.uid() is null then
    return jsonb_build_object('error', 'not_a_member');
  end if;
  select * into v_me
    from public.organization_members
   where organization_id = p_organization_id and user_id = auth.uid()
   for update;
  if not found then
    return jsonb_build_object('error', 'not_a_member');
  end if;
  if v_me.role = 'owner'
     and v_me.status = 'active'
     and (v_me.access_expires_at is null or v_me.access_expires_at > now())
     and not exists (
       select 1 from public.organization_members om
       where om.organization_id = p_organization_id
         and om.user_id <> auth.uid()
         and om.role = 'owner'
         and om.status = 'active'
         and (om.access_expires_at is null or om.access_expires_at > now())
     ) then
    return jsonb_build_object('error', 'last_owner');
  end if;
  delete from public.organization_members where id = v_me.id;
  return '{}'::jsonb;
end;
$$;

revoke all on function public.leave_organization(uuid) from public, anon;
grant execute on function public.leave_organization(uuid) to authenticated;
