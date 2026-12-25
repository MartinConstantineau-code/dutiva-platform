-- ADR-0037 migration 0053: enrollment-key rotation audit. These rows record
-- accepted, exact-retry and refused database rotation operations as evidence
-- only. They do not prove that the trusted verifier validated either device
-- signature correctly, and they do not prove dispatch, execution, device
-- stop/rollback, data access, compromise recovery, offboarding or production
-- connectivity. PostgreSQL still cannot validate Ed25519 itself. Public keys,
-- signatures, invitation secrets and token digests are not duplicated into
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
    or (action='rotate_enrollment_key' and outcome in ('rotated','already_rotated','refused'))
  );

create or replace function sentinel_private.sentinel_managed_rotate_enrollment_key(
  p_org uuid,
  p_asset uuid,
  p_enrollment uuid,
  p_invitation uuid,
  p_rotation uuid,
  p_old_key_fingerprint text,
  p_new_key_fingerprint text,
  p_old_public_key_hex text,
  p_new_public_key_hex text,
  p_rotation_digest text,
  p_token_digest text,
  p_old_signature_hex text,
  p_new_signature_hex text,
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
  v_invitation public.sentinel_managed_rotation_invitations%rowtype;
  v_existing public.sentinel_managed_enrollment_key_rotations%rowtype;
  v_now timestamptz;
  v_detail jsonb;
begin
  v_detail := pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'target_organization_id',p_org::text,
    'target_asset_id',p_asset::text,
    'target_enrollment_id',p_enrollment::text,
    'target_invitation_id',p_invitation::text,
    'target_rotation_id',p_rotation::text,
    'old_key_fingerprint',p_old_key_fingerprint,
    'new_key_fingerprint',p_new_key_fingerprint,
    'rotation_digest',p_rotation_digest,
    'issued_at',p_issued_at::text,
    'proof_expires_at',p_proof_expires_at::text));
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or p_org is null or p_asset is null or p_enrollment is null
     or p_invitation is null or p_rotation is null
     or p_old_key_fingerprint is null or p_old_key_fingerprint !~ '^[0-9a-f]{64}$'
     or p_new_key_fingerprint is null or p_new_key_fingerprint !~ '^[0-9a-f]{64}$'
     or p_old_key_fingerprint=p_new_key_fingerprint
     or p_old_public_key_hex is null or p_old_public_key_hex !~ '^[0-9a-f]{64}$'
     or p_new_public_key_hex is null or p_new_public_key_hex !~ '^[0-9a-f]{64}$'
     or p_rotation_digest is null or p_rotation_digest !~ '^[0-9a-f]{64}$'
     or p_token_digest is null or p_token_digest !~ '^[0-9a-f]{64}$'
     or p_old_signature_hex is null or p_old_signature_hex !~ '^[0-9a-f]{128}$'
     or p_new_signature_hex is null or p_new_signature_hex !~ '^[0-9a-f]{128}$'
     or p_issued_at is null or p_proof_expires_at is null
     or p_issued_at <> pg_catalog.date_trunc('second',p_issued_at)
     or p_proof_expires_at <> pg_catalog.date_trunc('second',p_proof_expires_at)
     or p_old_key_fingerprint<>pg_catalog.encode(extensions.digest(
       pg_catalog.decode(p_old_public_key_hex,'hex'),'sha256'),'hex')
     or p_new_key_fingerprint<>pg_catalog.encode(extensions.digest(
       pg_catalog.decode(p_new_public_key_hex,'hex'),'sha256'),'hex') then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'rotate_enrollment_key','refused',v_actor_role,v_detail);
    return null;
  end if;

  perform 1 from public.organizations where id=p_org for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'rotate_enrollment_key','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'rotate_enrollment_key','refused',v_actor_role,v_detail);
    return null;
  end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=p_asset and id=p_enrollment for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'rotate_enrollment_key','refused',v_actor_role,v_detail);
    return null;
  end if;

  select * into v_existing from public.sentinel_managed_enrollment_key_rotations
    where rotation_digest=p_rotation_digest;
  if found then
    if v_existing.organization_id=p_org and v_existing.asset_id=p_asset
       and v_existing.enrollment_id=p_enrollment and v_existing.invitation_id=p_invitation
       and v_existing.id=p_rotation
       and v_existing.token_digest=p_token_digest
       and v_existing.old_key_fingerprint=p_old_key_fingerprint
       and v_existing.new_key_fingerprint=p_new_key_fingerprint
       and v_existing.old_public_key_hex=p_old_public_key_hex
       and v_existing.new_public_key_hex=p_new_public_key_hex
       and v_existing.old_signature_hex=p_old_signature_hex
       and v_existing.new_signature_hex=p_new_signature_hex
       and v_existing.issued_at=p_issued_at
       and v_existing.proof_expires_at=p_proof_expires_at then
      perform sentinel_private.sentinel_managed_action_audit(
        p_org,null,'rotate_enrollment_key','already_rotated',v_actor_role,
        v_detail || pg_catalog.jsonb_build_object(
          'evidence_rotation_id',v_existing.id::text,
          'evidence_rotated_at',v_existing.rotated_at::text,
          'evidence_new_key_fingerprint',v_existing.new_key_fingerprint));
      return pg_catalog.jsonb_build_object(
        'rotation',v_existing.id,'new_key_fingerprint',v_existing.new_key_fingerprint,
        'rotated_at',v_existing.rotated_at);
    end if;
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'rotate_enrollment_key','refused',v_actor_role,v_detail);
    return null;
  end if;

  select * into v_invitation from public.sentinel_managed_rotation_invitations
    where organization_id=p_org and asset_id=p_asset and enrollment_id=p_enrollment
      and id=p_invitation for update;
  if not found or v_invitation.token_digest<>p_token_digest
     or v_invitation.consumed_at is not null or v_invitation.withdrawn_at is not null then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'rotate_enrollment_key','refused',v_actor_role,v_detail);
    return null;
  end if;

  v_now := pg_catalog.clock_timestamp();
  if p_issued_at > v_now
     or p_proof_expires_at <= v_now or p_proof_expires_at <= p_issued_at
     or p_proof_expires_at > p_issued_at + interval '5 minutes'
     or v_invitation.expires_at<=v_now then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'rotate_enrollment_key','refused',v_actor_role,v_detail);
    return null;
  end if;

  if v_enrollment.key_fingerprint<>p_old_key_fingerprint
     or v_enrollment.public_key_hex<>p_old_public_key_hex
     or v_enrollment.expires_at<=v_now
     or exists (select 1 from public.sentinel_managed_enrollment_revocations r
       where r.organization_id=p_org and r.enrollment_id=p_enrollment)
     or exists (select 1 from public.organizations o
       where o.id=p_org and o.deletion_requested_at is not null)
     or exists (select 1 from public.sentinel_assets a
       where a.organization_id=p_org and a.id=p_asset
         and (a.archived_at is not null or a.kind not in ('host','device')))
     or not exists (select 1 from public.organization_members m
       where m.organization_id=p_org and m.user_id=v_invitation.issued_by
         and m.role in ('owner','admin'))
     or exists (select 1 from public.sentinel_managed_enrollments e
       where e.key_fingerprint=p_new_key_fingerprint)
     or exists (select 1 from public.sentinel_managed_enrollment_key_rotations h
       where h.old_key_fingerprint=p_new_key_fingerprint
         or h.new_key_fingerprint=p_new_key_fingerprint) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'rotate_enrollment_key','refused',v_actor_role,v_detail);
    return null;
  end if;

  perform 1 from public.sentinel_managed_enrollment_key_rotations
    where organization_id=p_org and id=p_rotation;
  if found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'rotate_enrollment_key','refused',v_actor_role,v_detail);
    return null;
  end if;

  begin
    insert into public.sentinel_managed_enrollment_key_rotations
      (organization_id,asset_id,enrollment_id,invitation_id,id,rotation_digest,
       token_digest,old_key_fingerprint,new_key_fingerprint,old_public_key_hex,
       new_public_key_hex,old_signature_hex,new_signature_hex,issued_at,
       proof_expires_at,rotated_at)
      values (p_org,p_asset,p_enrollment,p_invitation,p_rotation,p_rotation_digest,
        p_token_digest,p_old_key_fingerprint,p_new_key_fingerprint,p_old_public_key_hex,
        p_new_public_key_hex,p_old_signature_hex,p_new_signature_hex,p_issued_at,
        p_proof_expires_at,v_now);
    update public.sentinel_managed_enrollments
      set key_fingerprint=p_new_key_fingerprint, public_key_hex=p_new_public_key_hex
      where organization_id=p_org and asset_id=p_asset and id=p_enrollment;
    update public.sentinel_managed_rotation_invitations
      set consumed_at=v_now where organization_id=p_org and asset_id=p_asset
        and enrollment_id=p_enrollment and id=p_invitation;
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'rotate_enrollment_key','rotated',v_actor_role,
      v_detail || pg_catalog.jsonb_build_object(
        'evidence_rotation_id',p_rotation::text,
        'evidence_rotated_at',v_now::text,
        'evidence_new_key_fingerprint',p_new_key_fingerprint));
    return pg_catalog.jsonb_build_object(
      'rotation',p_rotation,'new_key_fingerprint',p_new_key_fingerprint,'rotated_at',v_now);
  exception when unique_violation then
    -- Reconcile only exact immutable content below.
  end;

  select * into v_existing from public.sentinel_managed_enrollment_key_rotations
    where rotation_digest=p_rotation_digest;
  if found
     and v_existing.organization_id=p_org and v_existing.asset_id=p_asset
     and v_existing.enrollment_id=p_enrollment and v_existing.invitation_id=p_invitation
     and v_existing.id=p_rotation
     and v_existing.token_digest=p_token_digest
     and v_existing.old_key_fingerprint=p_old_key_fingerprint
     and v_existing.new_key_fingerprint=p_new_key_fingerprint
     and v_existing.old_public_key_hex=p_old_public_key_hex
     and v_existing.new_public_key_hex=p_new_public_key_hex
     and v_existing.old_signature_hex=p_old_signature_hex
     and v_existing.new_signature_hex=p_new_signature_hex
     and v_existing.issued_at=p_issued_at
     and v_existing.proof_expires_at=p_proof_expires_at then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'rotate_enrollment_key','already_rotated',v_actor_role,
      v_detail || pg_catalog.jsonb_build_object(
        'evidence_rotation_id',v_existing.id::text,
        'evidence_rotated_at',v_existing.rotated_at::text,
        'evidence_new_key_fingerprint',v_existing.new_key_fingerprint));
    return pg_catalog.jsonb_build_object(
      'rotation',v_existing.id,'new_key_fingerprint',v_existing.new_key_fingerprint,
      'rotated_at',v_existing.rotated_at);
  end if;
  perform sentinel_private.sentinel_managed_action_audit(
    p_org,null,'rotate_enrollment_key','refused',v_actor_role,v_detail);
  return null;
end;
$$;
