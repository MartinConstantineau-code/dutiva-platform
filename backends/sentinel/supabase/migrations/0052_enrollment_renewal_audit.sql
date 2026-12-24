-- ADR-0037 migration 0052: enrollment-renewal audit. These rows record
-- accepted, exact-retry and refused database renewal operations as evidence
-- only. They do not prove that the trusted verifier validated device
-- possession correctly, and they do not prove dispatch, execution, device
-- stop/rollback, data access or production connectivity. PostgreSQL still
-- cannot validate Ed25519 itself. Signature bytes are not duplicated into
-- audit detail.

alter table public.sentinel_managed_audit_events
  drop constraint if exists sentinel_managed_audit_events_action_outcome;
alter table public.sentinel_managed_audit_events
  add constraint sentinel_managed_audit_events_action_outcome check (
    (action='begin_dispatch' and outcome in ('claimed','already_claimed','refused'))
    or (action='recheck_execution' and outcome in ('ready','refused'))
    or (action='dispatch_work' and outcome in ('returned','refused'))
    or (action='issue_grant' and outcome in ('issued','refused'))
    or (action='revoke_grant' and outcome in ('revoked','already_revoked','refused'))
    or (action='create_plan' and outcome in ('created','already_created','refused'))
    or (action='approve_plan' and outcome in ('approved','already_approved','refused'))
    or (action='withdraw_approval' and outcome in ('withdrawn','already_withdrawn','refused'))
    or (action='reserve_review' and outcome in ('reserved_for_review','already_reserved','refused'))
    or (action='set_execution_paused' and outcome in ('paused','already_paused','resumed','already_resumed','refused'))
    or (action='cancel_command' and outcome in ('cancelled','already_cancelled','refused'))
    or (action='record_receipt' and outcome in ('recorded','already_recorded','refused'))
    or (action='admit_command' and outcome in ('admitted','already_admitted','refused'))
    or (action='issue_invitation' and outcome in ('issued','refused'))
    or (action='withdraw_invitation' and outcome in ('withdrawn','already_withdrawn','refused'))
    or (action='issue_rotation_invitation' and outcome in ('issued','refused'))
    or (action='withdraw_rotation_invitation' and outcome in ('withdrawn','already_withdrawn','refused'))
    or (action='consume_invitation' and outcome in ('consumed','already_consumed','refused'))
    or (action='renew_enrollment' and outcome in ('renewed','already_renewed','refused'))
  );

create or replace function sentinel_private.sentinel_managed_renew_enrollment(
  p_org uuid,
  p_asset uuid,
  p_enrollment uuid,
  p_renewal uuid,
  p_key_fingerprint text,
  p_renewal_digest text,
  p_signature_hex text,
  p_issued_at timestamptz,
  p_proof_expires_at timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor_role constant text := 'sentinel_enrollment_verifier';
  v_enrollment public.sentinel_managed_enrollments%rowtype;
  v_existing public.sentinel_managed_enrollment_renewals%rowtype;
  v_now timestamptz;
  v_through timestamptz;
  v_detail jsonb;
begin
  v_detail := pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'target_organization_id',p_org::text,
    'target_asset_id',p_asset::text,
    'target_enrollment_id',p_enrollment::text,
    'target_renewal_id',p_renewal::text,
    'provided_device_key_fingerprint',p_key_fingerprint,
    'renewal_digest',p_renewal_digest,
    'issued_at',p_issued_at::text,
    'proof_expires_at',p_proof_expires_at::text));
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or p_org is null or p_asset is null or p_enrollment is null or p_renewal is null
     or p_key_fingerprint is null or p_key_fingerprint !~ '^[0-9a-f]{64}$'
     or p_renewal_digest is null or p_renewal_digest !~ '^[0-9a-f]{64}$'
     or p_signature_hex is null or p_signature_hex !~ '^[0-9a-f]{128}$'
     or p_issued_at is null or p_proof_expires_at is null
     or p_issued_at <> pg_catalog.date_trunc('second',p_issued_at)
     or p_proof_expires_at <> pg_catalog.date_trunc('second',p_proof_expires_at) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'renew_enrollment','refused',v_actor_role,v_detail);
    return null;
  end if;

  perform 1 from public.organizations where id=p_org for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'renew_enrollment','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'renew_enrollment','refused',v_actor_role,v_detail);
    return null;
  end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=p_asset and id=p_enrollment for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'renew_enrollment','refused',v_actor_role,v_detail);
    return null;
  end if;

  select * into v_existing from public.sentinel_managed_enrollment_renewals
    where renewal_digest=p_renewal_digest;
  if found then
    if v_existing.organization_id=p_org and v_existing.asset_id=p_asset
       and v_existing.enrollment_id=p_enrollment and v_existing.id=p_renewal
       and v_existing.key_fingerprint=p_key_fingerprint
       and v_existing.signature_hex=p_signature_hex
       and v_existing.issued_at=p_issued_at
       and v_existing.proof_expires_at=p_proof_expires_at then
      perform sentinel_private.sentinel_managed_action_audit(
        p_org,null,'renew_enrollment','already_renewed',v_actor_role,
        v_detail || pg_catalog.jsonb_build_object(
          'evidence_renewal_id',v_existing.id::text,
          'evidence_recorded_at',v_existing.recorded_at::text,
          'evidence_renewed_through',v_existing.renewed_through::text));
      return pg_catalog.jsonb_build_object(
        'renewal',v_existing.id,'renewed_through',v_existing.renewed_through);
    end if;
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'renew_enrollment','refused',v_actor_role,v_detail);
    return null;
  end if;

  v_now := pg_catalog.clock_timestamp();
  if p_issued_at > v_now
     or p_proof_expires_at <= v_now or p_proof_expires_at <= p_issued_at
     or p_proof_expires_at > p_issued_at + interval '5 minutes' then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'renew_enrollment','refused',v_actor_role,v_detail);
    return null;
  end if;

  if v_enrollment.key_fingerprint<>p_key_fingerprint
     or v_enrollment.expires_at<=v_now
     or exists (select 1 from public.sentinel_managed_enrollment_revocations r
       where r.organization_id=p_org and r.enrollment_id=p_enrollment)
     or exists (select 1 from public.organizations o
       where o.id=p_org and o.deletion_requested_at is not null)
     or exists (select 1 from public.sentinel_assets a
       where a.organization_id=p_org and a.id=p_asset
         and (a.archived_at is not null or a.kind not in ('host','device'))) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'renew_enrollment','refused',v_actor_role,v_detail);
    return null;
  end if;

  perform 1 from public.sentinel_managed_enrollment_renewals
    where organization_id=p_org and id=p_renewal;
  if found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'renew_enrollment','refused',v_actor_role,v_detail);
    return null;
  end if;

  if v_enrollment.expires_at > v_now + interval '30 days' then
    v_through := v_enrollment.expires_at;
  else
    v_through := v_now + interval '30 days';
  end if;
  begin
    insert into public.sentinel_managed_enrollment_renewals
      (organization_id,asset_id,enrollment_id,id,renewal_digest,key_fingerprint,
       signature_hex,issued_at,proof_expires_at,renewed_through,recorded_at)
      values (p_org,p_asset,p_enrollment,p_renewal,p_renewal_digest,p_key_fingerprint,
        p_signature_hex,p_issued_at,p_proof_expires_at,v_through,v_now);
    update public.sentinel_managed_enrollments
      set expires_at=v_through
      where organization_id=p_org and asset_id=p_asset and id=p_enrollment;
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'renew_enrollment','renewed',v_actor_role,
      v_detail || pg_catalog.jsonb_build_object(
        'evidence_renewal_id',p_renewal::text,
        'evidence_recorded_at',v_now::text,
        'evidence_renewed_through',v_through::text));
    return pg_catalog.jsonb_build_object('renewal',p_renewal,'renewed_through',v_through);
  exception when unique_violation then
    -- Reconcile exact immutable content below; never treat conflicting reuse
    -- as success.
  end;

  select * into v_existing from public.sentinel_managed_enrollment_renewals
    where renewal_digest=p_renewal_digest;
  if found
     and v_existing.organization_id=p_org and v_existing.asset_id=p_asset
     and v_existing.enrollment_id=p_enrollment and v_existing.id=p_renewal
     and v_existing.key_fingerprint=p_key_fingerprint
     and v_existing.signature_hex=p_signature_hex
     and v_existing.issued_at=p_issued_at
     and v_existing.proof_expires_at=p_proof_expires_at then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'renew_enrollment','already_renewed',v_actor_role,
      v_detail || pg_catalog.jsonb_build_object(
        'evidence_renewal_id',v_existing.id::text,
        'evidence_recorded_at',v_existing.recorded_at::text,
        'evidence_renewed_through',v_existing.renewed_through::text));
    return pg_catalog.jsonb_build_object(
      'renewal',v_existing.id,'renewed_through',v_existing.renewed_through);
  end if;
  perform sentinel_private.sentinel_managed_action_audit(
    p_org,null,'renew_enrollment','refused',v_actor_role,v_detail);
  return null;
end;
$$;
