-- ADR-0037 migration 0051: enrollment invitation-consumption audit. These rows
-- record accepted, exact-retry and refused database consumption operations as
-- evidence only. They do not prove that the trusted verifier validated device
-- possession correctly, and they do not prove dispatch, execution, device
-- stop/rollback, data access or production connectivity. PostgreSQL still
-- cannot validate Ed25519 itself. Invitation secrets and token digests are not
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
  );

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
    or p_public_key_hex is null or p_public_key_hex !~ '^[0-9a-f]{64}$'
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
