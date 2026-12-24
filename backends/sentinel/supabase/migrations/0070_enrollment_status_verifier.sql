-- ADR-0037 migration 0070: proof-bound enrollment-status polling for the
-- dedicated enrollment verifier. Status is read-only device-control
-- reconciliation; it is not dispatch, execution, access, device-health or
-- connectivity authority. The replay cache is not audit evidence and expired
-- challenge rows are pruned because they no longer have security value.

create table public.sentinel_managed_enrollment_status_challenges (
  organization_id uuid not null,
  asset_id uuid not null,
  enrollment_id uuid not null,
  id uuid not null,
  status_digest text not null unique check (status_digest ~ '^[0-9a-f]{64}$'),
  key_fingerprint text not null check (key_fingerprint ~ '^[0-9a-f]{64}$'),
  issued_at timestamptz not null,
  proof_expires_at timestamptz not null,
  consumed_at timestamptz not null,
  primary key (organization_id, id),
  foreign key (organization_id, asset_id, enrollment_id)
    references public.sentinel_managed_enrollments(organization_id, asset_id, id) on delete cascade,
  check (proof_expires_at > issued_at)
);

alter table public.sentinel_managed_enrollment_status_challenges enable row level security;
revoke all on public.sentinel_managed_enrollment_status_challenges
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier,
    sentinel_dispatcher, sentinel_audit_exporter, sentinel_execution_verifier;
comment on table public.sentinel_managed_enrollment_status_challenges is
  'ADR-0037 short-lived proof replay cache for device enrollment-status polling; not audit evidence.';

-- TRUST BOUNDARY: the dedicated enrollment verifier must validate the device
-- Ed25519 signature over the exact canonical status envelope before calling
-- this function. SQL cannot inspect that signature. This boundary consumes a
-- proof identity once, compares the signed key fingerprint with current
-- enrollment state, then returns exact scoped control facts. Because the read
-- has no mutation to reconcile, even an exact replay is refused; the device
-- signs a fresh status identity instead of receiving a stale snapshot.
create function sentinel_private.sentinel_managed_enrollment_status_poll(
  p_org uuid,
  p_asset uuid,
  p_enrollment uuid,
  p_status uuid,
  p_key_fingerprint text,
  p_status_digest text,
  p_issued_at timestamptz,
  p_proof_expires_at timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_organization public.organizations%rowtype;
  v_asset public.sentinel_assets%rowtype;
  v_enrollment public.sentinel_managed_enrollments%rowtype;
  v_now timestamptz;
  v_enrollment_state text;
  v_organization_state text;
  v_asset_state text;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or p_org is null or p_asset is null or p_enrollment is null or p_status is null
     or p_key_fingerprint is null or p_key_fingerprint !~ '^[0-9a-f]{64}$'
     or p_status_digest is null or p_status_digest !~ '^[0-9a-f]{64}$'
     or p_issued_at is null or p_proof_expires_at is null
     or p_issued_at <> pg_catalog.date_trunc('second',p_issued_at)
     or p_proof_expires_at <> pg_catalog.date_trunc('second',p_proof_expires_at) then
    return null;
  end if;

  select * into v_organization from public.organizations where id=p_org for update;
  if not found then return null; end if;
  select * into v_asset from public.sentinel_assets
    where organization_id=p_org and id=p_asset for update;
  if not found then return null; end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=p_asset and id=p_enrollment for update;
  if not found then return null; end if;

  v_now := pg_catalog.clock_timestamp();

  -- Expired replay identities cannot be accepted again, so retaining them is
  -- unnecessary telemetry. Prune only rows at least ten minutes past expiry.
  delete from public.sentinel_managed_enrollment_status_challenges
    where proof_expires_at < v_now - interval '10 minutes';

  perform 1 from public.sentinel_managed_enrollment_status_challenges
    where status_digest=p_status_digest;
  if found then return null; end if;

  if p_issued_at > v_now
     or p_proof_expires_at <= v_now or p_proof_expires_at <= p_issued_at
     or p_proof_expires_at > p_issued_at + interval '5 minutes'
     or v_enrollment.key_fingerprint<>p_key_fingerprint then
    return null;
  end if;

  begin
    insert into public.sentinel_managed_enrollment_status_challenges
      (organization_id,asset_id,enrollment_id,id,status_digest,key_fingerprint,
       issued_at,proof_expires_at,consumed_at)
      values (p_org,p_asset,p_enrollment,p_status,p_status_digest,p_key_fingerprint,
        p_issued_at,p_proof_expires_at,v_now);
  exception when unique_violation then
    return null;
  end;

  if exists (select 1 from public.sentinel_managed_enrollment_revocations r
    where r.organization_id=p_org and r.enrollment_id=p_enrollment) then
    v_enrollment_state := 'revoked';
  elsif v_enrollment.expires_at<=v_now then
    v_enrollment_state := 'expired';
  else
    v_enrollment_state := 'active';
  end if;

  if v_organization.deletion_requested_at is not null then
    v_organization_state := 'deletion_requested';
  else
    v_organization_state := 'active';
  end if;

  if v_asset.archived_at is not null then
    v_asset_state := 'archived';
  elsif v_asset.kind not in ('host','device') then
    v_asset_state := 'unsupported';
  else
    v_asset_state := 'active';
  end if;

  return pg_catalog.jsonb_build_object(
    'status_id',p_status,
    'enrollment_state',v_enrollment_state,
    'organization_state',v_organization_state,
    'asset_state',v_asset_state,
    'enrolled_through',v_enrollment.expires_at);
end;
$$;

revoke all on function sentinel_private.sentinel_managed_enrollment_status_poll(
  uuid,uuid,uuid,uuid,text,text,timestamptz,timestamptz)
  from public,anon,authenticated,service_role,
    sentinel_command_verifier,sentinel_receipt_verifier,
    sentinel_dispatcher,sentinel_audit_exporter,sentinel_execution_verifier;
grant execute on function sentinel_private.sentinel_managed_enrollment_status_poll(
  uuid,uuid,uuid,uuid,text,text,timestamptz,timestamptz)
  to sentinel_enrollment_verifier;

create function public.sentinel_managed_enrollment_status_poll(
  p_org uuid,
  p_asset uuid,
  p_enrollment uuid,
  p_status uuid,
  p_key_fingerprint text,
  p_status_digest text,
  p_issued_at timestamptz,
  p_proof_expires_at timestamptz
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_managed_enrollment_status_poll(
    p_org,p_asset,p_enrollment,p_status,p_key_fingerprint,p_status_digest,
    p_issued_at,p_proof_expires_at);
end;
$$;

revoke all on function public.sentinel_managed_enrollment_status_poll(
  uuid,uuid,uuid,uuid,text,text,timestamptz,timestamptz)
  from public,anon,authenticated,service_role,
    sentinel_command_verifier,sentinel_receipt_verifier,
    sentinel_dispatcher,sentinel_audit_exporter,sentinel_execution_verifier;
grant execute on function public.sentinel_managed_enrollment_status_poll(
  uuid,uuid,uuid,uuid,text,text,timestamptz,timestamptz)
  to sentinel_enrollment_verifier;

comment on function public.sentinel_managed_enrollment_status_poll(
  uuid,uuid,uuid,uuid,text,text,timestamptz,timestamptz) is
  'ADR-0037 proof-bound read-only enrollment-status polling for the dedicated enrollment verifier; never dispatch, execution or connectivity authority.';
