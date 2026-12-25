-- ADR-0039 decision 3: the device enrollment chain migrates to the hybrid
-- Ed25519 + ML-DSA-65 composite, completing the Sentinel managed-signing
-- migration begun in 0072. Device keys are enrolled, rotated, renewed and
-- receipt-signed as the composite; verification already requires both halves
-- in the edge verifier. Because managed enrollment has never shipped beyond
-- disposable fixtures, there is no legacy classical device population to
-- reconcile: classical-only material is refused at every layer rather than
-- grandfathered.
--
-- Lengths: hybrid public key = 32 + 1952 bytes = 3968 hex characters;
-- hybrid signature = 64 + 3309 bytes = 6746 hex characters. Fingerprints and
-- digests stay SHA-256 (64 hex) -- SHA-256 already meets the post-quantum
-- margin for hashing. PostgreSQL repetition counts cap at 255, so lengths are
-- enforced with length() plus a charset pattern.

alter table public.sentinel_managed_enrollments
  drop constraint sentinel_managed_enrollments_public_key_hex_check,
  add constraint sentinel_managed_enrollments_public_key_hex_check
    check (length(public_key_hex) = 3968 and public_key_hex ~ '^[0-9a-f]+$');

alter table public.sentinel_managed_enrollment_renewals
  drop constraint sentinel_managed_enrollment_renewals_signature_hex_check,
  add constraint sentinel_managed_enrollment_renewals_signature_hex_check
    check (length(signature_hex) = 6746 and signature_hex ~ '^[0-9a-f]+$');

alter table public.sentinel_managed_enrollment_key_rotations
  drop constraint sentinel_managed_enrollment_key_rotati_old_public_key_hex_check,
  add constraint sentinel_managed_enrollment_key_rotati_old_public_key_hex_check
    check (length(old_public_key_hex) = 3968 and old_public_key_hex ~ '^[0-9a-f]+$');

alter table public.sentinel_managed_enrollment_key_rotations
  drop constraint sentinel_managed_enrollment_key_rotati_new_public_key_hex_check,
  add constraint sentinel_managed_enrollment_key_rotati_new_public_key_hex_check
    check (length(new_public_key_hex) = 3968 and new_public_key_hex ~ '^[0-9a-f]+$');

alter table public.sentinel_managed_enrollment_key_rotations
  drop constraint sentinel_managed_enrollment_key_rotatio_old_signature_hex_check,
  add constraint sentinel_managed_enrollment_key_rotatio_old_signature_hex_check
    check (length(old_signature_hex) = 6746 and old_signature_hex ~ '^[0-9a-f]+$');

alter table public.sentinel_managed_enrollment_key_rotations
  drop constraint sentinel_managed_enrollment_key_rotatio_new_signature_hex_check,
  add constraint sentinel_managed_enrollment_key_rotatio_new_signature_hex_check
    check (length(new_signature_hex) = 6746 and new_signature_hex ~ '^[0-9a-f]+$');

alter table public.sentinel_managed_command_receipts
  drop constraint sentinel_managed_command_receipts_signature_hex_check,
  add constraint sentinel_managed_command_receipts_signature_hex_check
    check (length(signature_hex) = 6746 and signature_hex ~ '^[0-9a-f]+$');

create or replace function sentinel_private.sentinel_managed_consume_invite(
  p_org uuid,p_asset uuid,p_invitation uuid,p_token_digest text,p_public_key_hex text
) returns uuid language plpgsql security definer set search_path=''
as $$
declare
  v_actor_role constant text := 'sentinel_enrollment_verifier';
  v_invite public.sentinel_managed_invitations%rowtype;
  v_now timestamptz;
  v_key text;
  v_enrollment uuid;
  v_enrolled_at timestamptz;
  v_enrollment_expires_at timestamptz;
  v_issuer_membership uuid;
  v_detail jsonb;
begin
  v_detail := pg_catalog.jsonb_build_object(
    'target_organization_id',p_org::text,
    'target_asset_id',p_asset::text,
    'target_invitation_id',p_invitation::text);
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or p_token_digest is null or p_token_digest !~ '^[0-9a-f]{64}$'
    or p_public_key_hex is null or length(p_public_key_hex) <> 3968 or p_public_key_hex !~ '^[0-9a-f]+$'
    then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'consume_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.organizations where id=p_org for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'consume_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'consume_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  select * into v_invite from public.sentinel_managed_invitations
    where organization_id=p_org and asset_id=p_asset and id=p_invitation for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'consume_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  select id into v_issuer_membership from public.organization_members
    where organization_id=p_org and user_id=v_invite.issued_by;
  v_detail := v_detail || pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'issuer_membership_id',v_issuer_membership::text,
    'invitation_created_at',v_invite.created_at::text,
    'invitation_expires_at',v_invite.expires_at::text));
  if v_invite.token_digest <> p_token_digest or v_invite.withdrawn_at is not null then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'consume_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;

  v_key := pg_catalog.encode(extensions.digest(pg_catalog.decode(p_public_key_hex,'hex'),'sha256'),'hex');
  v_detail := v_detail || pg_catalog.jsonb_build_object(
    'provided_device_key_fingerprint',v_key);
  if v_invite.consumed_at is not null then
    select e.id,e.created_at,e.expires_at into v_enrollment,v_enrolled_at,v_enrollment_expires_at
      from public.sentinel_managed_enrollments e
      where e.organization_id=p_org and e.asset_id=p_asset and e.invitation_id=p_invitation
        and e.key_fingerprint=v_key and e.public_key_hex=p_public_key_hex;
    if found then
      perform sentinel_private.sentinel_managed_action_audit(
        p_org,null,'consume_invitation','already_consumed',v_actor_role,
        v_detail || pg_catalog.jsonb_build_object(
          'target_enrollment_id',v_enrollment::text,
          'evidence_enrollment_id',v_enrollment::text,
          'evidence_enrolled_at',v_enrolled_at::text,
          'evidence_consumed_at',v_invite.consumed_at::text,
          'evidence_expires_at',v_enrollment_expires_at::text));
      return v_enrollment;
    end if;
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'consume_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;

  perform 1 from public.organizations where id=p_org
    and deletion_requested_at is null;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'consume_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset
    and kind in ('host','device') and archived_at is null;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'consume_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.organization_members where organization_id=p_org
    and user_id=v_invite.issued_by and role in ('owner','admin') for share;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'consume_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;

  v_now := pg_catalog.clock_timestamp();
  if v_invite.expires_at<=v_now
    or exists (select 1 from public.sentinel_managed_enrollments e
      where e.organization_id=p_org and e.asset_id=p_asset and e.expires_at>v_now
        and not exists (select 1 from public.sentinel_managed_enrollment_revocations r
          where r.organization_id=p_org and r.enrollment_id=e.id)) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'consume_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  insert into public.sentinel_managed_enrollments
    (organization_id,asset_id,key_fingerprint,public_key_hex,enrolled_by,created_at,expires_at,invitation_id)
    values (p_org,p_asset,v_key,p_public_key_hex,v_invite.issued_by,v_now,v_now+interval '30 days',p_invitation)
    on conflict (key_fingerprint) do nothing returning id into v_enrollment;
  if v_enrollment is null then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'consume_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  update public.sentinel_managed_invitations set consumed_at=v_now where id=p_invitation;
  perform sentinel_private.sentinel_managed_action_audit(
    p_org,null,'consume_invitation','consumed',v_actor_role,
    v_detail || pg_catalog.jsonb_build_object(
      'target_enrollment_id',v_enrollment::text,
      'evidence_enrollment_id',v_enrollment::text,
      'evidence_enrolled_at',v_now::text,
      'evidence_consumed_at',v_now::text,
      'evidence_expires_at',(v_now+interval '30 days')::text));
  return v_enrollment;
end $$;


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
     or p_signature_hex is null or length(p_signature_hex) <> 6746 or p_signature_hex !~ '^[0-9a-f]+$'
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
     or p_old_public_key_hex is null or length(p_old_public_key_hex) <> 3968 or p_old_public_key_hex !~ '^[0-9a-f]+$'
     or p_new_public_key_hex is null or length(p_new_public_key_hex) <> 3968 or p_new_public_key_hex !~ '^[0-9a-f]+$'
     or p_rotation_digest is null or p_rotation_digest !~ '^[0-9a-f]{64}$'
     or p_token_digest is null or p_token_digest !~ '^[0-9a-f]{64}$'
     or p_old_signature_hex is null or length(p_old_signature_hex) <> 6746 or p_old_signature_hex !~ '^[0-9a-f]+$'
     or p_new_signature_hex is null or length(p_new_signature_hex) <> 6746 or p_new_signature_hex !~ '^[0-9a-f]+$'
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


create or replace function sentinel_private.sentinel_managed_record_receipt(
  p_org uuid,
  p_command uuid,
  p_receipt uuid,
  p_nonce text,
  p_receipt_digest text,
  p_outcome text,
  p_signature_hex text,
  p_device_key_fingerprint text,
  p_receipted_at timestamptz
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_command public.sentinel_managed_commands%rowtype;
  v_existing public.sentinel_managed_command_receipts%rowtype;
  v_now timestamptz;
  v_device_key_fingerprint text;
  v_recorded_at timestamptz;
  v_detail jsonb;
  v_actor_role text := 'sentinel_receipt_verifier';
begin
  v_detail := pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'target_organization_id',p_org::text,
    'target_command_id',p_command::text,
    'target_receipt_id',p_receipt::text,
    'receipt_nonce',p_nonce,
    'receipt_digest',p_receipt_digest,
    'receipt_outcome',p_outcome,
    'provided_device_key_fingerprint',p_device_key_fingerprint,
    'receipted_at',p_receipted_at::text
  ));

  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or p_org is null or p_command is null or p_receipt is null
     or p_nonce is null or p_nonce !~ '^[0-9a-f]{64}$'
     or p_receipt_digest is null or p_receipt_digest !~ '^[0-9a-f]{64}$'
     or p_outcome is null or p_outcome not in ('refused','succeeded','failed','partial','unknown')
     or p_signature_hex is null or length(p_signature_hex) <> 6746 or p_signature_hex !~ '^[0-9a-f]+$'
     or p_device_key_fingerprint is null or p_device_key_fingerprint !~ '^[0-9a-f]{64}$'
     or p_receipted_at is null then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;

  perform 1 from public.organizations where id=p_org for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;
  -- Read the immutable chain first, then lock in the same parent-to-child
  -- order as enrollment revocation and command admission. The command row is
  -- locked below only for new receipt/state admission.
  select * into v_command from public.sentinel_managed_commands
    where organization_id=p_org and id=p_command;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;
  v_detail := v_detail || pg_catalog.jsonb_build_object(
    'target_asset_id',v_command.asset_id::text,
    'target_enrollment_id',v_command.enrollment_id::text,
    'target_plan_id',v_command.plan_id::text,
    'evidence_approval_id',v_command.approval_id::text);

  select e.key_fingerprint into v_device_key_fingerprint
    from public.sentinel_managed_enrollments e
   where e.organization_id=p_org and e.asset_id=v_command.asset_id
     and e.id=v_command.enrollment_id;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;

  v_now := pg_catalog.clock_timestamp();
  if p_receipted_at > v_now + interval '5 minutes'
     or p_receipted_at < v_command.issued_at - interval '5 minutes' then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;

  select * into v_existing from public.sentinel_managed_command_receipts
    where organization_id=p_org and command_id=p_command and id=p_receipt;
  if found then
    if v_existing.nonce=p_nonce
       and v_existing.receipt_digest=p_receipt_digest
       and v_existing.outcome=p_outcome
       and v_existing.signature_hex=p_signature_hex
       and v_existing.asset_id=v_command.asset_id
       and v_existing.enrollment_id=v_command.enrollment_id
       and v_existing.device_key_fingerprint=p_device_key_fingerprint
       and v_existing.receipted_at=p_receipted_at then
      perform sentinel_private.sentinel_managed_action_audit(
        p_org,p_command,'record_receipt','already_recorded',v_actor_role,
        v_detail || pg_catalog.jsonb_build_object(
          'target_device_key_fingerprint',v_device_key_fingerprint,
          'evidence_receipt_id',v_existing.id::text,
          'evidence_recorded_at',v_existing.recorded_at::text));
      return v_existing.id;
    end if;
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;

  -- A rotated-out key retains no authority to add new evidence. Exact retry is
  -- reconciled above from the immutable receipt row before this current-key
  -- check, so rotation cannot erase acknowledgment of evidence already admitted.
  if p_device_key_fingerprint <> v_device_key_fingerprint then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;
  v_detail := v_detail || pg_catalog.jsonb_build_object(
    'target_device_key_fingerprint',v_device_key_fingerprint);

  -- A new receipt is current device evidence. Revocation and expiry must not
  -- erase prior rows, but they do end the key's authority to add new rows.
  perform 1 from public.organizations
    where id=p_org and deletion_requested_at is null for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=v_command.asset_id
      and archived_at is null and kind in ('host','device') for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_managed_enrollments e
    where e.organization_id=p_org and e.asset_id=v_command.asset_id
      and e.id=v_command.enrollment_id and e.expires_at>v_now
      and not exists (select 1 from public.sentinel_managed_enrollment_revocations r
        where r.organization_id=p_org and r.enrollment_id=e.id)
    for update of e;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_managed_commands
    where organization_id=p_org and id=p_command for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;

  -- Partial and unknown are recoverable progress evidence. A refused,
  -- succeeded or failed command is terminal for this command identity; a
  -- later attempt requires a new approved plan and command.
  if exists (select 1 from public.sentinel_managed_command_receipts
    where organization_id=p_org and command_id=p_command
      and outcome in ('refused','succeeded','failed')) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;

  begin
    insert into public.sentinel_managed_command_receipts
      (organization_id,command_id,asset_id,enrollment_id,id,nonce,receipt_digest,
       outcome,signature_hex,device_key_fingerprint,receipted_at,recorded_at)
      values (p_org,p_command,v_command.asset_id,v_command.enrollment_id,p_receipt,
        p_nonce,p_receipt_digest,p_outcome,p_signature_hex,
        p_device_key_fingerprint,p_receipted_at,v_now)
      returning recorded_at into v_recorded_at;
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','recorded',v_actor_role,
      v_detail || pg_catalog.jsonb_build_object(
        'evidence_receipt_id',p_receipt::text,
        'evidence_recorded_at',v_recorded_at::text));
    return p_receipt;
  exception when unique_violation then
    -- Reconcile below; a reused nonce or receipt id with different facts fails.
  end;

  select * into v_existing from public.sentinel_managed_command_receipts
    where organization_id=p_org and command_id=p_command and id=p_receipt;
  if found
     and v_existing.nonce=p_nonce
     and v_existing.receipt_digest=p_receipt_digest
     and v_existing.outcome=p_outcome
     and v_existing.signature_hex=p_signature_hex
     and v_existing.asset_id=v_command.asset_id
     and v_existing.enrollment_id=v_command.enrollment_id
     and v_existing.device_key_fingerprint=p_device_key_fingerprint
     and v_existing.receipted_at=p_receipted_at then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','already_recorded',v_actor_role,
      v_detail || pg_catalog.jsonb_build_object(
        'target_device_key_fingerprint',v_device_key_fingerprint,
        'evidence_receipt_id',v_existing.id::text,
        'evidence_recorded_at',v_existing.recorded_at::text));
    return v_existing.id;
  end if;
  perform sentinel_private.sentinel_managed_action_audit(
    p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
  return null;
end;
$$;



