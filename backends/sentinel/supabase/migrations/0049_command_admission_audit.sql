-- ADR-0037 migration 0049: signed-command admission audit. These rows record
-- accepted, exact-retry and refused database admission operations as evidence
-- only. They do not authorize dispatch and do not prove network delivery,
-- device execution, device stop/rollback, data access or production
-- connectivity. The actor is the narrow command-verifier database boundary;
-- PostgreSQL still cannot validate Ed25519 itself. Signature bytes are not
-- duplicated into audit detail.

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
    or (action='set_execution_paused' and outcome in ('paused','already_paused','resumed','already_resumed','refused'))
    or (action='cancel_command' and outcome in ('cancelled','already_cancelled','refused'))
    or (action='record_receipt' and outcome in ('recorded','already_recorded','refused'))
    or (action='admit_command' and outcome in ('admitted','already_admitted','refused'))
  );

create or replace function sentinel_private.sentinel_managed_admit_command(
  p_org uuid,
  p_plan uuid,
  p_command uuid,
  p_asset uuid,
  p_enrollment uuid,
  p_actor uuid,
  p_grant uuid,
  p_approval uuid,
  p_capability text,
  p_policy_version bigint,
  p_parameters_digest text,
  p_signer_key_id text,
  p_nonce text,
  p_command_digest text,
  p_signature_hex text,
  p_signer_key_fingerprint text,
  p_issued_at timestamptz,
  p_expires_at timestamptz
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_plan public.sentinel_managed_plans%rowtype;
  v_enrollment public.sentinel_managed_enrollments%rowtype;
  v_grant public.sentinel_managed_grants%rowtype;
  v_approval public.sentinel_managed_approvals%rowtype;
  v_signer_key public.sentinel_managed_signer_keys%rowtype;
  v_existing public.sentinel_managed_commands%rowtype;
  v_now timestamptz;
  v_people uuid[];
  v_admitted_at timestamptz;
  v_subject_membership uuid;
  v_detail jsonb;
  v_actor_role text := 'sentinel_command_verifier';
begin
  v_detail := pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'target_organization_id',p_org::text,
    'target_plan_id',p_plan::text,
    'target_command_id',p_command::text,
    'target_asset_id',p_asset::text,
    'target_enrollment_id',p_enrollment::text,
    'target_grant_id',p_grant::text,
    'target_approval_id',p_approval::text,
    'policy_capability',p_capability,
    'policy_version',p_policy_version,
    'parameters_digest',p_parameters_digest,
    'signer_key_id',p_signer_key_id,
    'signer_key_fingerprint',p_signer_key_fingerprint,
    'command_nonce',p_nonce,
    'command_digest',p_command_digest,
    'issued_at',p_issued_at::text,
    'expires_at',p_expires_at::text
  ));

  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or p_org is null or p_plan is null or p_command is null
     or p_asset is null or p_enrollment is null or p_actor is null
     or p_grant is null or p_approval is null
     or p_capability is null or p_capability not in (
       'host_firewall','disk_encryption','endpoint_protection','security_patch',
       'backup_protection','certificate_management','dns_filtering','endpoint_containment')
     or p_policy_version is null or p_policy_version <= 0
     or p_parameters_digest is null or p_parameters_digest !~ '^[0-9a-f]{64}$'
     or p_signer_key_id is null or p_signer_key_id !~ '^[A-Za-z0-9_-]{1,128}$'
     or p_nonce is null or p_nonce !~ '^[0-9a-f]{64}$'
     or p_command_digest is null or p_command_digest !~ '^[0-9a-f]{64}$'
     or p_signature_hex is null or p_signature_hex !~ '^[0-9a-f]{128}$'
     or p_signer_key_fingerprint is null or p_signer_key_fingerprint !~ '^[0-9a-f]{64}$'
     or p_issued_at is null or p_expires_at is null
     or p_issued_at <> pg_catalog.date_trunc('second',p_issued_at)
     or p_expires_at <> pg_catalog.date_trunc('second',p_expires_at) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'admit_command','refused',v_actor_role,v_detail);
    return null;
  end if;

  select * into v_plan from public.sentinel_managed_plans
    where organization_id=p_org and id=p_plan;
  -- Every signed authority field is checked against the server's immutable
  -- plan inside this transaction. A valid signature over envelope A must
  -- never reserve a command under independently approved plan B.
  if not found or v_plan.asset_id<>p_asset
     or v_plan.enrollment_id<>p_enrollment or v_plan.grant_id<>p_grant
     or v_plan.actor_id<>p_actor or v_plan.capability<>p_capability
     or v_plan.policy_version<>p_policy_version
     or v_plan.parameters_digest<>p_parameters_digest then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'admit_command','refused',v_actor_role,v_detail);
    return null;
  end if;
  select id into v_subject_membership from public.organization_members
    where organization_id=p_org and user_id=v_plan.actor_id;
  v_detail := v_detail || pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'subject_membership_id',v_subject_membership::text));

  perform 1 from public.organizations
    where id=p_org and deletion_requested_at is null
      and managed_execution_paused_at is null for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'admit_command','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=v_plan.asset_id
      and archived_at is null and kind in ('host','device') for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'admit_command','refused',v_actor_role,v_detail);
    return null;
  end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=v_plan.asset_id
      and id=v_plan.enrollment_id for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'admit_command','refused',v_actor_role,v_detail);
    return null;
  end if;
  select * into v_grant from public.sentinel_managed_grants
    where organization_id=p_org and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and id=v_plan.grant_id for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'admit_command','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_managed_plans
    where organization_id=p_org and id=p_plan and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and grant_id=v_plan.grant_id
      and actor_id=v_plan.actor_id and capability=v_plan.capability
      and policy_version=v_plan.policy_version
      and parameters_digest=v_plan.parameters_digest and expires_at=v_plan.expires_at
    for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'admit_command','refused',v_actor_role,v_detail);
    return null;
  end if;
  select * into v_approval from public.sentinel_managed_approvals
    where organization_id=p_org and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and plan_id=p_plan for update;
  if not found or v_approval.id<>p_approval then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'admit_command','refused',v_actor_role,v_detail);
    return null;
  end if;

  -- The review reservation is sequencing evidence only. Command admission
  -- still revalidates every authority fact here, in the same transaction.
  perform 1 from public.sentinel_managed_review_reservations
    where organization_id=p_org and plan_id=p_plan
      and actor_id=v_plan.actor_id
      and parameters_digest=v_plan.parameters_digest;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'admit_command','refused',v_actor_role,v_detail);
    return null;
  end if;

  -- Trust anchors are tenant-scoped and revocable. Admission locks the signer
  -- row so a revocation update serializes with new use; PostgreSQL still does
  -- not verify the Ed25519 signature itself.
  select * into v_signer_key from public.sentinel_managed_signer_keys
    where organization_id=p_org and key_id=p_signer_key_id for share;
  if not found or v_signer_key.revoked_at is not null
     or v_signer_key.key_fingerprint<>p_signer_key_fingerprint then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'admit_command','refused',v_actor_role,v_detail);
    return null;
  end if;

  v_people := array[v_plan.actor_id,v_enrollment.enrolled_by,v_grant.granted_by,v_approval.approved_by];
  perform 1 from public.organization_members
    where organization_id=p_org and user_id=any(v_people)
    order by user_id for share;
  if exists (select 1 from pg_catalog.unnest(v_people) as person(user_id)
    where not exists (select 1 from public.organization_members m
      where m.organization_id=p_org and m.user_id=person.user_id
        and m.role in ('owner','admin'))) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'admit_command','refused',v_actor_role,v_detail);
    return null;
  end if;

  v_now := pg_catalog.clock_timestamp();
  if p_issued_at > v_now + interval '5 minutes'
     or p_expires_at <= v_now or p_expires_at <= p_issued_at
     or p_expires_at > p_issued_at + interval '5 minutes'
     or p_expires_at > v_enrollment.expires_at or p_expires_at > v_grant.expires_at
     or p_expires_at > v_plan.expires_at or p_expires_at > v_approval.expires_at
     or v_now >= v_enrollment.expires_at or v_now >= v_grant.expires_at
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
         and not exists (select 1 from public.sentinel_managed_enrollment_revocations r
           where r.organization_id=p_org and r.enrollment_id=e.id)) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'admit_command','refused',v_actor_role,v_detail);
    return null;
  end if;

  select * into v_existing from public.sentinel_managed_commands
    where organization_id=p_org and id=p_command;
  if found then
    if v_existing.asset_id=v_plan.asset_id
       and v_existing.enrollment_id=v_plan.enrollment_id
       and v_existing.plan_id=p_plan
       and v_existing.approval_id=v_approval.id
       and v_existing.nonce=p_nonce
       and v_existing.command_digest=p_command_digest
       and v_existing.signature_hex=p_signature_hex
       and v_existing.signer_key_id=p_signer_key_id
       and v_existing.signer_key_fingerprint=p_signer_key_fingerprint
       and v_existing.issued_at=p_issued_at
       and v_existing.expires_at=p_expires_at then
      perform sentinel_private.sentinel_managed_action_audit(
        p_org,p_command,'admit_command','already_admitted',v_actor_role,
        v_detail || pg_catalog.jsonb_build_object(
          'evidence_command_id',v_existing.id::text,
          'evidence_admitted_at',v_existing.admitted_at::text));
      return v_existing.id;
    end if;
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'admit_command','refused',v_actor_role,v_detail);
    return null;
  end if;

  begin
    insert into public.sentinel_managed_commands
      (organization_id,id,asset_id,enrollment_id,plan_id,approval_id,nonce,
       command_digest,signature_hex,signer_key_id,signer_key_fingerprint,issued_at,expires_at,admitted_at)
      values (p_org,p_command,v_plan.asset_id,v_plan.enrollment_id,p_plan,
        v_approval.id,p_nonce,p_command_digest,p_signature_hex,p_signer_key_id,p_signer_key_fingerprint,
        p_issued_at,p_expires_at,v_now)
      returning admitted_at into v_admitted_at;
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'admit_command','admitted',v_actor_role,
      v_detail || pg_catalog.jsonb_build_object(
        'evidence_command_id',p_command::text,
        'evidence_admitted_at',v_admitted_at::text));
    return p_command;
  exception when unique_violation then
    -- A concurrent exact retry may have won. Reconcile by immutable content;
    -- never treat a conflicting id, nonce or plan reservation as success.
  end;

  select * into v_existing from public.sentinel_managed_commands
    where organization_id=p_org and id=p_command;
  if found
     and v_existing.asset_id=v_plan.asset_id
     and v_existing.enrollment_id=v_plan.enrollment_id
     and v_existing.plan_id=p_plan
     and v_existing.approval_id=v_approval.id
     and v_existing.nonce=p_nonce
     and v_existing.command_digest=p_command_digest
     and v_existing.signature_hex=p_signature_hex
     and v_existing.signer_key_id=p_signer_key_id
     and v_existing.signer_key_fingerprint=p_signer_key_fingerprint
     and v_existing.issued_at=p_issued_at
     and v_existing.expires_at=p_expires_at then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'admit_command','already_admitted',v_actor_role,
      v_detail || pg_catalog.jsonb_build_object(
        'evidence_command_id',v_existing.id::text,
        'evidence_admitted_at',v_existing.admitted_at::text));
    return v_existing.id;
  end if;
  perform sentinel_private.sentinel_managed_action_audit(
    p_org,p_command,'admit_command','refused',v_actor_role,v_detail);
  return null;
end;
$$;

comment on function public.sentinel_managed_admit_command(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,bigint,text,text,text,text,text,text,timestamptz,timestamptz) is
  'ADR-0037 audited inert command admission boundary for the dedicated verifier role; no production credential, dispatch or execution exists.';
