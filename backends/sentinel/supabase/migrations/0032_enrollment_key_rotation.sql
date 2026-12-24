-- ADR-0037 migration 0032: administrator-authorized enrollment-key rotation.
-- PostgreSQL cannot verify Ed25519; the non-deployed enrollment verifier must
-- validate both old-key authorization and new-key possession before calling
-- this boundary. Rotation preserves the enrollment identity only. It is not
-- dispatch, execution, recovery from compromise, offboarding or data access.

create table public.sentinel_managed_rotation_invitations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  asset_id uuid not null,
  enrollment_id uuid not null,
  issued_by uuid not null,
  token_digest text not null unique check (token_digest ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null,
  expires_at timestamptz not null,
  consumed_at timestamptz,
  withdrawn_at timestamptz,
  unique (organization_id, asset_id, enrollment_id, id),
  foreign key (organization_id, asset_id, enrollment_id)
    references public.sentinel_managed_enrollments(organization_id, asset_id, id) on delete cascade,
  check (expires_at > created_at),
  check (consumed_at is null or withdrawn_at is null)
);
alter table public.sentinel_managed_rotation_invitations enable row level security;
revoke all on public.sentinel_managed_rotation_invitations
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier;
comment on table public.sentinel_managed_rotation_invitations is
  'ADR-0037 one-use administrator rotation invitations; secrets are digested, never stored plaintext.';

create table public.sentinel_managed_enrollment_key_rotations (
  organization_id uuid not null,
  asset_id uuid not null,
  enrollment_id uuid not null,
  invitation_id uuid not null,
  id uuid not null,
  rotation_digest text not null unique check (rotation_digest ~ '^[0-9a-f]{64}$'),
  token_digest text not null check (token_digest ~ '^[0-9a-f]{64}$'),
  old_key_fingerprint text not null check (old_key_fingerprint ~ '^[0-9a-f]{64}$'),
  new_key_fingerprint text not null check (new_key_fingerprint ~ '^[0-9a-f]{64}$'),
  old_public_key_hex text not null check (old_public_key_hex ~ '^[0-9a-f]{64}$'),
  new_public_key_hex text not null check (new_public_key_hex ~ '^[0-9a-f]{64}$'),
  old_signature_hex text not null check (old_signature_hex ~ '^[0-9a-f]{128}$'),
  new_signature_hex text not null check (new_signature_hex ~ '^[0-9a-f]{128}$'),
  issued_at timestamptz not null,
  proof_expires_at timestamptz not null,
  rotated_at timestamptz not null,
  primary key (organization_id, id),
  foreign key (organization_id, asset_id, enrollment_id)
    references public.sentinel_managed_enrollments(organization_id, asset_id, id) on delete cascade,
  foreign key (organization_id, asset_id, enrollment_id, invitation_id)
    references public.sentinel_managed_rotation_invitations(organization_id, asset_id, enrollment_id, id)
    on delete cascade,
  check (old_key_fingerprint <> new_key_fingerprint),
  check (old_key_fingerprint = pg_catalog.encode(extensions.digest(
    pg_catalog.decode(old_public_key_hex,'hex'),'sha256'),'hex')),
  check (new_key_fingerprint = pg_catalog.encode(extensions.digest(
    pg_catalog.decode(new_public_key_hex,'hex'),'sha256'),'hex')),
  check (proof_expires_at > issued_at)
);
alter table public.sentinel_managed_enrollment_key_rotations enable row level security;
revoke all on public.sentinel_managed_enrollment_key_rotations
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier;
comment on table public.sentinel_managed_enrollment_key_rotations is
  'ADR-0037 inert proof-bound enrollment-key rotation evidence; identity maintenance only.';

-- Returns the rotation secret once; never persists its plaintext. Unlike an
-- enrollment invitation, it is explicitly bound to one existing enrollment.
create function sentinel_private.sentinel_managed_invite_rotation(
  p_org uuid,p_asset uuid,p_enrollment uuid
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid := auth.uid();
  v_token text;
  v_id uuid;
  v_now timestamptz;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or v_actor is null or not public.is_sentinel_admin(p_org) then return null; end if;
  perform 1 from public.organizations where id=p_org
    and deletion_requested_at is null for update;
  if not found then return null; end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset
    and kind in ('host','device') and archived_at is null for update;
  if not found then return null; end if;
  perform 1 from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=p_asset and id=p_enrollment
      and expires_at>pg_catalog.clock_timestamp() for update;
  if not found then return null; end if;
  if exists (select 1 from public.sentinel_managed_enrollment_revocations r
    where r.organization_id=p_org and r.enrollment_id=p_enrollment) then return null; end if;
  perform 1 from public.organization_members where organization_id=p_org
    and user_id=v_actor and role in ('owner','admin') for share;
  if not found then return null; end if;
  v_now := pg_catalog.clock_timestamp();
  update public.sentinel_managed_rotation_invitations set withdrawn_at=v_now
    where organization_id=p_org and asset_id=p_asset and enrollment_id=p_enrollment
      and consumed_at is null and withdrawn_at is null;
  v_token := pg_catalog.encode(extensions.gen_random_bytes(32),'hex');
  insert into public.sentinel_managed_rotation_invitations
    (organization_id,asset_id,enrollment_id,issued_by,token_digest,created_at,expires_at)
    values (p_org,p_asset,p_enrollment,v_actor,pg_catalog.encode(extensions.digest(
      pg_catalog.convert_to(v_token,'UTF8'),'sha256'),'hex'),v_now,v_now+interval '10 minutes')
    returning id into v_id;
  return pg_catalog.jsonb_build_object('invitation',v_id,'token',v_token);
end $$;

create function public.sentinel_managed_invite_rotation(
  p_org uuid,p_asset uuid,p_enrollment uuid
) returns jsonb language plpgsql security invoker set search_path=''
as $$
begin
  return sentinel_private.sentinel_managed_invite_rotation(p_org,p_asset,p_enrollment);
end;
$$;

revoke all on function
  sentinel_private.sentinel_managed_invite_rotation(uuid,uuid,uuid),
  public.sentinel_managed_invite_rotation(uuid,uuid,uuid)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier;
grant execute on function
  sentinel_private.sentinel_managed_invite_rotation(uuid,uuid,uuid),
  public.sentinel_managed_invite_rotation(uuid,uuid,uuid)
  to authenticated;

-- TRUST BOUNDARY: the dedicated enrollment verifier must validate the exact
-- canonical rotation envelope and both Ed25519 signatures before calling this
-- function. SQL cannot inspect either signature. It consumes the administrator
-- rotation invitation, compares the old key with current enrollment state,
-- binds both public keys/fingerprints, consumes replay identity and changes
-- the key atomically. Exact already recorded proofs reconcile without changing
-- the key again, even after proof expiry or revocation, because that adds no
-- new fact.
create function sentinel_private.sentinel_managed_rotate_enrollment_key(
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
  v_enrollment public.sentinel_managed_enrollments%rowtype;
  v_invitation public.sentinel_managed_rotation_invitations%rowtype;
  v_existing public.sentinel_managed_enrollment_key_rotations%rowtype;
  v_now timestamptz;
begin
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
    return null;
  end if;

  perform 1 from public.organizations where id=p_org for update;
  if not found then return null; end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset for update;
  if not found then return null; end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=p_asset and id=p_enrollment for update;
  if not found then return null; end if;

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
      return pg_catalog.jsonb_build_object(
        'rotation',v_existing.id,'new_key_fingerprint',v_existing.new_key_fingerprint,
        'rotated_at',v_existing.rotated_at);
    end if;
    return null;
  end if;

  select * into v_invitation from public.sentinel_managed_rotation_invitations
    where organization_id=p_org and asset_id=p_asset and enrollment_id=p_enrollment
      and id=p_invitation for update;
  if not found or v_invitation.token_digest<>p_token_digest
     or v_invitation.consumed_at is not null or v_invitation.withdrawn_at is not null then
    return null;
  end if;

  v_now := pg_catalog.clock_timestamp();
  if p_issued_at > v_now
     or p_proof_expires_at <= v_now or p_proof_expires_at <= p_issued_at
     or p_proof_expires_at > p_issued_at + interval '5 minutes'
     or v_invitation.expires_at<=v_now then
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
    return null;
  end if;

  perform 1 from public.sentinel_managed_enrollment_key_rotations
    where organization_id=p_org and id=p_rotation;
  if found then return null; end if;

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
    return pg_catalog.jsonb_build_object(
      'rotation',p_rotation,'new_key_fingerprint',p_new_key_fingerprint,'rotated_at',v_now);
  exception when unique_violation then
    -- Reconcile only exact immutable content; a reused key or proof identity is
    -- never success merely because it conflicts with another fact.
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
    return pg_catalog.jsonb_build_object(
      'rotation',v_existing.id,'new_key_fingerprint',v_existing.new_key_fingerprint,
      'rotated_at',v_existing.rotated_at);
  end if;
  return null;
end;
$$;

create function public.sentinel_managed_rotate_enrollment_key(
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
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_managed_rotate_enrollment_key(
    p_org,p_asset,p_enrollment,p_invitation,p_rotation,p_old_key_fingerprint,
    p_new_key_fingerprint,p_old_public_key_hex,p_new_public_key_hex,p_rotation_digest,
    p_token_digest,p_old_signature_hex,p_new_signature_hex,p_issued_at,p_proof_expires_at);
end;
$$;

revoke all on function
  sentinel_private.sentinel_managed_rotate_enrollment_key(uuid,uuid,uuid,uuid,uuid,text,text,text,text,text,text,text,text,timestamptz,timestamptz),
  public.sentinel_managed_rotate_enrollment_key(uuid,uuid,uuid,uuid,uuid,text,text,text,text,text,text,text,text,timestamptz,timestamptz)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier;
grant execute on function
  sentinel_private.sentinel_managed_rotate_enrollment_key(uuid,uuid,uuid,uuid,uuid,text,text,text,text,text,text,text,text,timestamptz,timestamptz),
  public.sentinel_managed_rotate_enrollment_key(uuid,uuid,uuid,uuid,uuid,text,text,text,text,text,text,text,text,timestamptz,timestamptz)
  to sentinel_enrollment_verifier;

comment on function public.sentinel_managed_rotate_enrollment_key(uuid,uuid,uuid,uuid,uuid,text,text,text,text,text,text,text,text,timestamptz,timestamptz) is
  'ADR-0037 administrator-authorized enrollment-key rotation for the dedicated enrollment verifier; exact retries reconcile without rotating twice.';

-- Enrollment withdrawal must withdraw outstanding rotation invitations with
-- enrollment invitations. Existing rotation evidence remains immutable until
-- ordinary enrollment cascade/erasure semantics remove it.
create or replace function sentinel_private.sentinel_managed_revoke_enrollment(p_org uuid,p_asset uuid,p_enrollment uuid)
returns boolean language plpgsql security definer set search_path=''
as $$
declare v_actor uuid := auth.uid();
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or v_actor is null or not public.is_sentinel_admin(p_org) then return false; end if;
  perform 1 from public.organizations where id=p_org for update;
  if not found then return false; end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset for update;
  if not found then return false; end if;
  perform 1 from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=p_asset and id=p_enrollment for update;
  if not found then return false; end if;
  perform 1 from public.organization_members where organization_id=p_org and user_id=v_actor
    and role in ('owner','admin') for share;
  if not found then return false; end if;
  insert into public.sentinel_managed_enrollment_revocations
    (organization_id,asset_id,enrollment_id,revoked_by)
    values (p_org,p_asset,p_enrollment,v_actor)
    on conflict (organization_id,enrollment_id) do nothing;
  update public.sentinel_managed_invitations set withdrawn_at=pg_catalog.clock_timestamp()
    where organization_id=p_org and asset_id=p_asset
      and consumed_at is null and withdrawn_at is null;
  update public.sentinel_managed_rotation_invitations set withdrawn_at=pg_catalog.clock_timestamp()
    where organization_id=p_org and asset_id=p_asset and enrollment_id=p_enrollment
      and consumed_at is null and withdrawn_at is null;
  return true;
end $$;
