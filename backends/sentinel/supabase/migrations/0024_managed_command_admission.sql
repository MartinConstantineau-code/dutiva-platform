-- ADR-0037 migration 0024: inert signed-command admission and receipts.
-- Requires 0015-0020. This migration creates the database reservation and
-- audit boundary only. It also creates the no-login verifier database role's
-- narrow grants. Backend verifier endpoint implementations exist in source,
-- but there is no deployed verifier credential/JWT, production service identity,
-- dispatch service, device executor or native adapter.

-- A customer-controlled emergency stop. The column is writable only through
-- the authenticated pause RPC below; ordinary organization column grants do
-- not widen merely because the column exists.
alter table public.organizations
  add column managed_execution_paused_at timestamptz;
comment on column public.organizations.managed_execution_paused_at is
  'ADR-0037 emergency stop for managed command admission. Null means not paused; no execution adapter exists yet.';

create function sentinel_private.sentinel_managed_set_execution_paused(
  p_org uuid, p_paused boolean
) returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or v_actor is null or p_org is null or p_paused is null then
    return false;
  end if;
  if not exists (select 1 from public.organization_members
    where organization_id=p_org and user_id=v_actor and role in ('owner','admin')) then
    return false;
  end if;
  perform 1 from public.organizations where id=p_org
    and deletion_requested_at is null for update;
  if not found then return false; end if;
  perform 1 from public.organization_members where organization_id=p_org
    and user_id=v_actor and role in ('owner','admin') for share;
  if not found then return false; end if;
  perform pg_catalog.set_config('sentinel.managed_pause_write','on',true);
  update public.organizations
     set managed_execution_paused_at = case
       when p_paused then coalesce(managed_execution_paused_at, pg_catalog.clock_timestamp())
       else null end
   where id=p_org;
  return true;
end;
$$;

create function public.sentinel_managed_set_execution_paused(
  p_org uuid, p_paused boolean
) returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_managed_set_execution_paused(p_org,p_paused);
end;
$$;

revoke all on function sentinel_private.sentinel_managed_set_execution_paused(uuid,boolean),
  public.sentinel_managed_set_execution_paused(uuid,boolean)
  from public, anon, authenticated, service_role;
grant execute on function sentinel_private.sentinel_managed_set_execution_paused(uuid,boolean),
  public.sentinel_managed_set_execution_paused(uuid,boolean) to authenticated;
revoke update (managed_execution_paused_at) on public.organizations from public, anon, authenticated, service_role;

-- Column privileges alone cannot reliably carve one column out of broader
-- table-level service grants. The pause RPC sets a transaction-local marker;
-- direct table writes without that marker fail closed.
create function sentinel_private.sentinel_managed_pause_write_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.managed_execution_paused_at is distinct from old.managed_execution_paused_at
     and coalesce(pg_catalog.current_setting('sentinel.managed_pause_write', true), '') <> 'on' then
    raise exception 'managed_pause_write_refused';
  end if;
  return new;
end;
$$;

drop trigger if exists organizations_managed_pause_write_guard on public.organizations;
create trigger organizations_managed_pause_write_guard
  before update of managed_execution_paused_at on public.organizations
  for each row execute function sentinel_private.sentinel_managed_pause_write_guard();

revoke all on function sentinel_private.sentinel_managed_pause_write_guard()
  from public, anon, authenticated, service_role;

-- Tenant-scoped release-signer trust anchors. Only public keys are stored;
-- private key custody and provisioning stay outside the database. A globally
-- unique fingerprint prevents one key from being quietly reused across tenants,
-- while key IDs remain tenant-scoped as the canonical envelope requires.
create table public.sentinel_managed_signer_keys (
  organization_id uuid not null references public.organizations(id) on delete cascade,
  key_id text not null check (key_id ~ '^[A-Za-z0-9_-]{1,128}$'),
  public_key_hex text not null check (public_key_hex ~ '^[0-9a-f]{64}$'),
  key_fingerprint text not null unique check (key_fingerprint ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default now(),
  revoked_at timestamptz,
  primary key (organization_id, key_id),
  check (key_fingerprint = pg_catalog.encode(extensions.digest(
    pg_catalog.decode(public_key_hex,'hex'),'sha256'),'hex')),
  check (revoked_at is null or revoked_at >= created_at)
);
alter table public.sentinel_managed_signer_keys enable row level security;
revoke all on public.sentinel_managed_signer_keys from public, anon, authenticated, service_role;
comment on table public.sentinel_managed_signer_keys is
  'ADR-0037 tenant-scoped public release-signer trust anchors. No private key material.';

-- Commands are immutable reservations. The command digest, signature, signer
-- key identity and fingerprint are stored for audit and replay binding.
-- PostgreSQL does not verify Ed25519; the dedicated verifier endpoint must
-- resolve the registered tenant-scoped signer and validate the signature before
-- calling admission. SQL revalidates that registry entry inside admission.
alter table public.sentinel_managed_approvals
  add constraint sentinel_managed_approvals_command_chain_uniq
  unique (organization_id, asset_id, enrollment_id, plan_id, id);

create table public.sentinel_managed_commands (
  organization_id uuid not null,
  id uuid not null,
  asset_id uuid not null,
  enrollment_id uuid not null,
  plan_id uuid not null,
  approval_id uuid not null,
  nonce text not null check (nonce ~ '^[0-9a-f]{64}$'),
  command_digest text not null check (command_digest ~ '^[0-9a-f]{64}$'),
  signature_hex text not null check (signature_hex ~ '^[0-9a-f]{128}$'),
  signer_key_id text not null check (signer_key_id ~ '^[A-Za-z0-9_-]{1,128}$'),
  signer_key_fingerprint text not null check (signer_key_fingerprint ~ '^[0-9a-f]{64}$'),
  issued_at timestamptz not null,
  expires_at timestamptz not null,
  admitted_at timestamptz not null,
  primary key (organization_id, id),
  unique (organization_id, enrollment_id, nonce),
  unique (organization_id, plan_id),
  foreign key (organization_id, asset_id, enrollment_id, plan_id, approval_id)
    references public.sentinel_managed_approvals(organization_id, asset_id, enrollment_id, plan_id, id)
    on delete cascade,
  foreign key (organization_id, signer_key_id)
    references public.sentinel_managed_signer_keys(organization_id, key_id) on delete cascade,
  check (expires_at > issued_at)
);

create table public.sentinel_managed_command_receipts (
  organization_id uuid not null,
  command_id uuid not null,
  asset_id uuid not null,
  enrollment_id uuid not null,
  id uuid not null,
  nonce text not null check (nonce ~ '^[0-9a-f]{64}$'),
  receipt_digest text not null check (receipt_digest ~ '^[0-9a-f]{64}$'),
  outcome text not null check (outcome in ('refused','succeeded','failed','partial','unknown')),
  signature_hex text not null check (signature_hex ~ '^[0-9a-f]{128}$'),
  device_key_fingerprint text not null check (device_key_fingerprint ~ '^[0-9a-f]{64}$'),
  receipted_at timestamptz not null,
  recorded_at timestamptz not null,
  primary key (organization_id, command_id, id),
  unique (organization_id, enrollment_id, nonce),
  foreign key (organization_id, command_id)
    references public.sentinel_managed_commands(organization_id, id) on delete cascade,
  foreign key (organization_id, asset_id, enrollment_id)
    references public.sentinel_managed_enrollments(organization_id, asset_id, id) on delete cascade
);

alter table public.sentinel_managed_commands enable row level security;
alter table public.sentinel_managed_command_receipts enable row level security;
revoke all on public.sentinel_managed_commands,
  public.sentinel_managed_command_receipts from public, anon, authenticated, service_role;

comment on table public.sentinel_managed_commands is
  'ADR-0037 inert proof-bound command reservations. Not dispatch or execution authority by itself.';
comment on table public.sentinel_managed_command_receipts is
  'ADR-0037 inert immutable command receipt evidence. A success claim is not independent verification.';

-- TRUST BOUNDARY: the dedicated internal verifier must authenticate its caller
-- and validate the release-signer Ed25519 signature over the exact canonical
-- command envelope before calling this function with every signed authority
-- field. Devices do not mint command authority. SQL compares
-- those fields with its immutable server authority chain inside the admission
-- transaction, then binds the already verified envelope to fresh authority,
-- one-use nonce and exact retry identity; it does not trust the broad service
-- role and cannot validate the signature itself. The protocol reference caps
-- command lifetime at five minutes; SQL enforces that same outer bound even
-- though it cannot inspect the canonical envelope.
create function sentinel_private.sentinel_managed_admit_command(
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
begin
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
     or v_plan.parameters_digest<>p_parameters_digest then return null; end if;

  perform 1 from public.organizations
    where id=p_org and deletion_requested_at is null
      and managed_execution_paused_at is null for update;
  if not found then return null; end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=v_plan.asset_id
      and archived_at is null and kind in ('host','device') for update;
  if not found then return null; end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=v_plan.asset_id
      and id=v_plan.enrollment_id for update;
  if not found then return null; end if;
  select * into v_grant from public.sentinel_managed_grants
    where organization_id=p_org and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and id=v_plan.grant_id for update;
  if not found then return null; end if;
  perform 1 from public.sentinel_managed_plans
    where organization_id=p_org and id=p_plan and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and grant_id=v_plan.grant_id
      and actor_id=v_plan.actor_id and capability=v_plan.capability
      and policy_version=v_plan.policy_version
      and parameters_digest=v_plan.parameters_digest and expires_at=v_plan.expires_at
    for update;
  if not found then return null; end if;
  select * into v_approval from public.sentinel_managed_approvals
    where organization_id=p_org and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and plan_id=p_plan for update;
  if not found or v_approval.id<>p_approval then return null; end if;

  -- The review reservation is sequencing evidence only. Command admission
  -- still revalidates every authority fact here, in the same transaction.
  perform 1 from public.sentinel_managed_review_reservations
    where organization_id=p_org and plan_id=p_plan
      and actor_id=v_plan.actor_id
      and parameters_digest=v_plan.parameters_digest;
  if not found then return null; end if;

  -- Trust anchors are tenant-scoped and revocable. Admission locks the signer
  -- row so a revocation update serializes with new use; PostgreSQL still does
  -- not verify the Ed25519 signature itself.
  select * into v_signer_key from public.sentinel_managed_signer_keys
    where organization_id=p_org and key_id=p_signer_key_id for share;
  if not found or v_signer_key.revoked_at is not null
     or v_signer_key.key_fingerprint<>p_signer_key_fingerprint then return null; end if;

  v_people := array[v_plan.actor_id,v_enrollment.enrolled_by,v_grant.granted_by,v_approval.approved_by];
  perform 1 from public.organization_members
    where organization_id=p_org and user_id=any(v_people)
    order by user_id for share;
  if exists (select 1 from pg_catalog.unnest(v_people) as person(user_id)
    where not exists (select 1 from public.organization_members m
      where m.organization_id=p_org and m.user_id=person.user_id
        and m.role in ('owner','admin'))) then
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
      return v_existing.id;
    end if;
    return null;
  end if;

  begin
    insert into public.sentinel_managed_commands
      (organization_id,id,asset_id,enrollment_id,plan_id,approval_id,nonce,
       command_digest,signature_hex,signer_key_id,signer_key_fingerprint,issued_at,expires_at,admitted_at)
      values (p_org,p_command,v_plan.asset_id,v_plan.enrollment_id,p_plan,
        v_approval.id,p_nonce,p_command_digest,p_signature_hex,p_signer_key_id,p_signer_key_fingerprint,
        p_issued_at,p_expires_at,v_now);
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
    return v_existing.id;
  end if;
  return null;
end;
$$;

-- Receipts are evidence, not independent verification. The dedicated verifier
-- endpoint must validate the device Ed25519 signature over the exact canonical
-- receipt envelope before calling this function. An exact already recorded
-- receipt can reconcile even after later revocation because that adds no
-- fact. A new receipt still requires the device identity to be active:
-- enrollment withdrawal, expiry, asset archival or organization closure stops
-- new evidence from a key the tenant no longer trusts. Grant or approval
-- revocation does not erase evidence for a command already admitted.
create function sentinel_private.sentinel_managed_record_receipt(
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
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or p_org is null or p_command is null or p_receipt is null
     or p_nonce is null or p_nonce !~ '^[0-9a-f]{64}$'
     or p_receipt_digest is null or p_receipt_digest !~ '^[0-9a-f]{64}$'
     or p_outcome is null or p_outcome not in ('refused','succeeded','failed','partial','unknown')
     or p_signature_hex is null or p_signature_hex !~ '^[0-9a-f]{128}$'
     or p_device_key_fingerprint is null or p_device_key_fingerprint !~ '^[0-9a-f]{64}$'
     or p_receipted_at is null then
    return null;
  end if;

  perform 1 from public.organizations where id=p_org for update;
  if not found then return null; end if;
  -- Read the immutable chain first, then lock in the same parent-to-child
  -- order as enrollment revocation and command admission. The command row is
  -- locked below only for new receipt/state admission.
  select * into v_command from public.sentinel_managed_commands
    where organization_id=p_org and id=p_command;
  if not found then return null; end if;

  select e.key_fingerprint into v_device_key_fingerprint
    from public.sentinel_managed_enrollments e
   where e.organization_id=p_org and e.asset_id=v_command.asset_id
     and e.id=v_command.enrollment_id;
  if not found or p_device_key_fingerprint <> v_device_key_fingerprint then
    return null;
  end if;

  v_now := pg_catalog.clock_timestamp();
  if p_receipted_at > v_now + interval '5 minutes'
     or p_receipted_at < v_command.issued_at - interval '5 minutes' then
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
      return v_existing.id;
    end if;
    return null;
  end if;

  -- A new receipt is current device evidence. Revocation and expiry must not
  -- erase prior rows, but they do end the key's authority to add new rows.
  perform 1 from public.organizations
    where id=p_org and deletion_requested_at is null for update;
  if not found then return null; end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=v_command.asset_id
      and archived_at is null and kind in ('host','device') for update;
  if not found then return null; end if;
  perform 1 from public.sentinel_managed_enrollments e
    where e.organization_id=p_org and e.asset_id=v_command.asset_id
      and e.id=v_command.enrollment_id and e.expires_at>v_now
      and not exists (select 1 from public.sentinel_managed_enrollment_revocations r
        where r.organization_id=p_org and r.enrollment_id=e.id)
    for update of e;
  if not found then return null; end if;
  perform 1 from public.sentinel_managed_commands
    where organization_id=p_org and id=p_command for update;
  if not found then return null; end if;

  -- Partial and unknown are recoverable progress evidence. A refused,
  -- succeeded or failed command is terminal for this command identity; a
  -- later attempt requires a new approved plan and command.
  if exists (select 1 from public.sentinel_managed_command_receipts
    where organization_id=p_org and command_id=p_command
      and outcome in ('refused','succeeded','failed')) then
    return null;
  end if;

  begin
    insert into public.sentinel_managed_command_receipts
      (organization_id,command_id,asset_id,enrollment_id,id,nonce,receipt_digest,
       outcome,signature_hex,device_key_fingerprint,receipted_at,recorded_at)
      values (p_org,p_command,v_command.asset_id,v_command.enrollment_id,p_receipt,
        p_nonce,p_receipt_digest,p_outcome,p_signature_hex,
        p_device_key_fingerprint,p_receipted_at,v_now);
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
    return v_existing.id;
  end if;
  return null;
end;
$$;

create function public.sentinel_managed_admit_command(
  p_org uuid, p_plan uuid, p_command uuid, p_asset uuid, p_enrollment uuid,
  p_actor uuid, p_grant uuid, p_approval uuid, p_capability text,
  p_policy_version bigint, p_parameters_digest text, p_signer_key_id text,
  p_nonce text, p_command_digest text, p_signature_hex text,
  p_signer_key_fingerprint text, p_issued_at timestamptz, p_expires_at timestamptz
) returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_managed_admit_command(p_org,p_plan,p_command,
    p_asset,p_enrollment,p_actor,p_grant,p_approval,p_capability,
    p_policy_version,p_parameters_digest,p_signer_key_id,p_nonce,p_command_digest,
    p_signature_hex,p_signer_key_fingerprint,p_issued_at,p_expires_at);
end;
$$;

-- Narrow active signer lookup for the future verifier. It returns one exact
-- tenant/key pair without granting that principal table scan or enumeration
-- rights. SQL admission independently revalidates the same registry state.
create function sentinel_private.sentinel_managed_signer_key(
  p_org uuid, p_key_id text
) returns table(public_key_hex text, key_fingerprint text)
language sql
security definer
stable
set search_path = ''
as $$
  select k.public_key_hex,k.key_fingerprint
    from public.sentinel_managed_signer_keys k
   where k.organization_id=p_org and k.key_id=p_key_id and k.revoked_at is null;
$$;

create function public.sentinel_managed_signer_key(
  p_org uuid, p_key_id text
) returns table(public_key_hex text, key_fingerprint text)
language sql
security invoker
stable
set search_path = ''
as $$
  select * from sentinel_private.sentinel_managed_signer_key(p_org,p_key_id);
$$;

create function public.sentinel_managed_record_receipt(
  p_org uuid, p_command uuid, p_receipt uuid, p_nonce text, p_receipt_digest text,
  p_outcome text, p_signature_hex text,
  p_device_key_fingerprint text, p_receipted_at timestamptz
) returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_managed_record_receipt(p_org,p_command,p_receipt,
    p_nonce,p_receipt_digest,p_outcome,p_signature_hex,
    p_device_key_fingerprint,p_receipted_at);
end;
$$;

-- The no-login verifier role is the dedicated database principal for the
-- verifier endpoints. It can look up one active public signer and call only the
-- two proof-bound RPCs; it has no table privileges. No production credential or
-- endpoint deployment is provisioned yet, and the broad service role remains excluded.
do $$
begin
  create role sentinel_command_verifier nologin;
exception when duplicate_object then null;
end $$;
do $$
begin
  if exists (select 1 from pg_catalog.pg_roles where rolname='authenticator') then
    execute 'grant sentinel_command_verifier to authenticator';
  end if;
end $$;
grant usage on schema sentinel_private to sentinel_command_verifier;

revoke all on function
  sentinel_private.sentinel_managed_admit_command(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,bigint,text,text,text,text,text,text,timestamptz,timestamptz),
  sentinel_private.sentinel_managed_record_receipt(uuid,uuid,uuid,text,text,text,text,text,timestamptz),
  public.sentinel_managed_admit_command(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,bigint,text,text,text,text,text,text,timestamptz,timestamptz),
  public.sentinel_managed_record_receipt(uuid,uuid,uuid,text,text,text,text,text,timestamptz),
  sentinel_private.sentinel_managed_signer_key(uuid,text),
  public.sentinel_managed_signer_key(uuid,text)
  from public, anon, authenticated, service_role;

grant execute on function
  sentinel_private.sentinel_managed_admit_command(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,bigint,text,text,text,text,text,text,timestamptz,timestamptz),
  sentinel_private.sentinel_managed_record_receipt(uuid,uuid,uuid,text,text,text,text,text,timestamptz),
  public.sentinel_managed_admit_command(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,bigint,text,text,text,text,text,text,timestamptz,timestamptz),
  public.sentinel_managed_record_receipt(uuid,uuid,uuid,text,text,text,text,text,timestamptz),
  sentinel_private.sentinel_managed_signer_key(uuid,text),
  public.sentinel_managed_signer_key(uuid,text)
  to sentinel_command_verifier;

comment on function public.sentinel_managed_admit_command(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,bigint,text,text,text,text,text,text,timestamptz,timestamptz) is
  'ADR-0037 inert command admission boundary for the dedicated verifier role; source endpoints exist, but no production credential or deployment exists yet.';
comment on function public.sentinel_managed_signer_key(uuid,text) is
  'ADR-0037 narrow active signer lookup for the dedicated verifier role; returns public key material only.';
comment on function public.sentinel_managed_record_receipt(uuid,uuid,uuid,text,text,text,text,text,timestamptz) is
  'ADR-0037 inert receipt boundary for the dedicated verifier; no current general API principal may call it.';
