-- ADR-0037 migration 0045: managed review-reservation audit and exact retry
-- reconciliation while authority remains admissible. These rows record
-- accepted, refused and already-reserved
-- review outcomes as evidence only; they do not authorize dispatch, prove
-- network delivery, device execution, device stop/rollback, data access or
-- production connectivity. The current caller remains the broad service role;
-- naming that role in evidence is truthful but is not a production credential
-- or trust design.

alter table public.sentinel_managed_audit_events
  drop constraint if exists sentinel_managed_audit_events_action_outcome;
alter table public.sentinel_managed_audit_events
  add constraint sentinel_managed_audit_events_action_outcome check (
    (action='begin_dispatch' and outcome in ('claimed','already_claimed','refused'))
    or (action='recheck_execution' and outcome in ('ready','refused'))
    or (action='dispatch_work' and outcome in ('returned','refused'))
    or (action='issue_grant' and outcome in ('issued','refused'))
    or (action='revoke_grant' and outcome in ('revoked','already_revoked','refused'))
    or (action='approve_plan' and outcome in ('approved','already_approved','refused'))
    or (action='withdraw_approval' and outcome in ('withdrawn','already_withdrawn','refused'))
    or (action='create_plan' and outcome in ('created','already_created','refused'))
    or (action='reserve_review' and outcome in ('reserved_for_review','already_reserved','refused'))
  );

create or replace function sentinel_private.sentinel_managed_reserve_review(
  p_org uuid, p_plan uuid, p_actor uuid, p_digest text
) returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_plan public.sentinel_managed_plans%rowtype;
  v_enrollment public.sentinel_managed_enrollments%rowtype;
  v_grant public.sentinel_managed_grants%rowtype;
  v_approval public.sentinel_managed_approvals%rowtype;
  v_existing_reservation public.sentinel_managed_review_reservations%rowtype;
  v_now timestamptz;
  v_count integer;
  v_people uuid[];
  v_subject_membership uuid;
  v_existing_approval uuid;
  v_detail jsonb;
begin
  v_detail := pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'target_plan_id',p_plan::text,
    'parameters_digest',p_digest
  ));

  -- A fresh statement snapshot after lock acquisition is needed to see
  -- committed revocations. Do not support other isolation modes yet.
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or p_org is null or p_plan is null or p_actor is null
     or p_digest is null or p_digest !~ '^[0-9a-f]{64}$' then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'reserve_review','refused','service_role',v_detail);
    return 'refused';
  end if;

  select * into v_plan from public.sentinel_managed_plans
    where organization_id=p_org and id=p_plan;
  if not found or v_plan.actor_id <> p_actor or v_plan.parameters_digest <> p_digest then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'reserve_review','refused','service_role',v_detail);
    return 'refused';
  end if;
  select id into v_subject_membership from public.organization_members
    where organization_id=p_org and user_id=v_plan.actor_id;
  select id into v_existing_approval from public.sentinel_managed_approvals
    where organization_id=p_org and plan_id=p_plan;
  v_detail := v_detail || pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'subject_membership_id',v_subject_membership::text,
    'target_asset_id',v_plan.asset_id::text,
    'target_enrollment_id',v_plan.enrollment_id::text,
    'target_grant_id',v_plan.grant_id::text,
    'policy_capability',v_plan.capability,
    'policy_version',v_plan.policy_version,
    'evidence_approval_id',v_existing_approval::text
  ));

  -- Lock in parent-to-child order. FOR UPDATE on the referenced keys
  -- also conflicts with foreign-key key-share locks for revocation inserts.
  -- Runtime writers must follow this order; deadlock/serialization errors
  -- are not successes.
  perform 1 from public.organizations
    where id=p_org and deletion_requested_at is null for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'reserve_review','refused','service_role',v_detail);
    return 'refused';
  end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=v_plan.asset_id
      and archived_at is null and kind in ('host','device') for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'reserve_review','refused','service_role',v_detail);
    return 'refused';
  end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=v_plan.asset_id
      and id=v_plan.enrollment_id for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'reserve_review','refused','service_role',v_detail);
    return 'refused';
  end if;
  select * into v_grant from public.sentinel_managed_grants
    where organization_id=p_org and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and id=v_plan.grant_id for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'reserve_review','refused','service_role',v_detail);
    return 'refused';
  end if;
  -- Re-read immutable plan under lock and verify the original binding.
  perform 1 from public.sentinel_managed_plans
    where organization_id=p_org and id=p_plan and actor_id=p_actor
      and parameters_digest=p_digest and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and grant_id=v_plan.grant_id
      and capability=v_plan.capability and policy_version=v_plan.policy_version
      and expires_at=v_plan.expires_at for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'reserve_review','refused','service_role',v_detail);
    return 'refused';
  end if;
  select * into v_approval from public.sentinel_managed_approvals
    where organization_id=p_org and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and plan_id=p_plan for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'reserve_review','refused','service_role',v_detail);
    return 'refused';
  end if;
  v_detail := v_detail || pg_catalog.jsonb_build_object(
    'evidence_approval_id',v_approval.id::text
  );

  -- Conservative initial migration: every named actor must remain an
  -- owner/admin. Future delegated grant semantics are a separate change.
  v_people := array[p_actor,v_enrollment.enrolled_by,v_grant.granted_by,v_approval.approved_by];
  perform 1 from public.organization_members
    where organization_id=p_org and user_id=any(v_people)
    order by user_id for share;
  if exists (select 1 from pg_catalog.unnest(v_people) as person(user_id)
    where not exists (select 1 from public.organization_members m
      where m.organization_id=p_org and m.user_id=person.user_id
        and m.role in ('owner','admin'))) then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'reserve_review','refused','service_role',v_detail);
    return 'refused';
  end if;

  v_now := pg_catalog.clock_timestamp();
  if v_now >= v_enrollment.expires_at or v_now >= v_grant.expires_at
     or v_now >= v_plan.expires_at or v_now >= v_approval.expires_at
     or exists (select 1 from public.sentinel_managed_enrollment_revocations
       where organization_id=p_org and enrollment_id=v_plan.enrollment_id)
     or exists (select 1 from public.sentinel_managed_grant_revocations
       where organization_id=p_org and grant_id=v_plan.grant_id)
     or exists (select 1 from public.sentinel_managed_approval_withdrawals
       where organization_id=p_org and plan_id=p_plan)
     or exists (select 1 from public.sentinel_managed_enrollments e
       where e.organization_id=p_org and e.asset_id=v_plan.asset_id
         and e.id<>v_plan.enrollment_id and e.expires_at>v_now
         and not exists (
           select 1 from public.sentinel_managed_enrollment_revocations r
            where r.organization_id=p_org and r.enrollment_id=e.id)) then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'reserve_review','refused','service_role',v_detail);
    return 'refused';
  end if;

  insert into public.sentinel_managed_review_reservations
    (organization_id,plan_id,actor_id,parameters_digest,reserved_at)
    values (p_org,p_plan,p_actor,p_digest,v_now)
    on conflict (organization_id,plan_id) do nothing;
  get diagnostics v_count = row_count;
  if v_count=1 then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'reserve_review','reserved_for_review','service_role',
      v_detail || pg_catalog.jsonb_build_object('evidence_reservation_plan_id',p_plan::text));
    return 'reserved_for_review';
  end if;

  select * into v_existing_reservation from public.sentinel_managed_review_reservations
    where organization_id=p_org and plan_id=p_plan;
  if found and v_existing_reservation.actor_id=p_actor
     and v_existing_reservation.parameters_digest=p_digest then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'reserve_review','already_reserved','service_role',
      v_detail || pg_catalog.jsonb_build_object('evidence_reservation_plan_id',p_plan::text));
    return 'already_reserved';
  end if;
  perform sentinel_private.sentinel_managed_plan_audit(
    p_org,'reserve_review','refused','service_role',v_detail);
  return 'refused';
end;
$$;

comment on function public.sentinel_managed_reserve_review(uuid,uuid,uuid,text) is
  'ADR-0037: one audited review reservation only, never permission to execute; exact retries reconcile existing reservation evidence.';
