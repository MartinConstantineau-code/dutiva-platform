-- ADR-0037 migration 0031: inert enrollment-renewal evidence and atomic
-- lifetime extension. PostgreSQL cannot verify Ed25519; the non-deployed
-- enrollment verifier must validate the canonical proof before calling this
-- boundary. Renewal is identity maintenance only, not dispatch or execution.

create table public.sentinel_managed_enrollment_renewals (
  organization_id uuid not null,
  asset_id uuid not null,
  enrollment_id uuid not null,
  id uuid not null,
  renewal_digest text not null unique check (renewal_digest ~ '^[0-9a-f]{64}$'),
  key_fingerprint text not null check (key_fingerprint ~ '^[0-9a-f]{64}$'),
  signature_hex text not null check (signature_hex ~ '^[0-9a-f]{128}$'),
  issued_at timestamptz not null,
  proof_expires_at timestamptz not null,
  renewed_through timestamptz not null,
  recorded_at timestamptz not null,
  primary key (organization_id, id),
  foreign key (organization_id, asset_id, enrollment_id)
    references public.sentinel_managed_enrollments(organization_id, asset_id, id) on delete cascade,
  check (proof_expires_at > issued_at)
);

alter table public.sentinel_managed_enrollment_renewals enable row level security;
revoke all on public.sentinel_managed_enrollment_renewals
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier;

comment on table public.sentinel_managed_enrollment_renewals is
  'ADR-0037 inert proof-bound enrollment-renewal evidence; identity maintenance only, never execution authority.';

-- TRUST BOUNDARY: the dedicated enrollment verifier must validate the device
-- Ed25519 signature over the exact canonical renewal envelope before calling
-- this function. SQL cannot inspect that signature. It compares every signed
-- fact with the enrolled key and current tenant/asset/enrollment state, then
-- consumes proof replay identity and extends the enrollment in one
-- transaction. Exact already recorded proofs reconcile without extending the
-- lifetime again, even after later expiry or revocation, because that adds no
-- new fact.
create function sentinel_private.sentinel_managed_renew_enrollment(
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
  v_enrollment public.sentinel_managed_enrollments%rowtype;
  v_existing public.sentinel_managed_enrollment_renewals%rowtype;
  v_now timestamptz;
  v_through timestamptz;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or p_org is null or p_asset is null or p_enrollment is null or p_renewal is null
     or p_key_fingerprint is null or p_key_fingerprint !~ '^[0-9a-f]{64}$'
     or p_renewal_digest is null or p_renewal_digest !~ '^[0-9a-f]{64}$'
     or p_signature_hex is null or p_signature_hex !~ '^[0-9a-f]{128}$'
     or p_issued_at is null or p_proof_expires_at is null
     or p_issued_at <> pg_catalog.date_trunc('second',p_issued_at)
     or p_proof_expires_at <> pg_catalog.date_trunc('second',p_proof_expires_at) then
    return null;
  end if;

  -- Lock parent to child in the same order as enrollment issuance/revocation.
  perform 1 from public.organizations where id=p_org for update;
  if not found then return null; end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset for update;
  if not found then return null; end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=p_asset and id=p_enrollment for update;
  if not found then return null; end if;

  select * into v_existing from public.sentinel_managed_enrollment_renewals
    where renewal_digest=p_renewal_digest;
  if found then
    if v_existing.organization_id=p_org and v_existing.asset_id=p_asset
       and v_existing.enrollment_id=p_enrollment and v_existing.id=p_renewal
       and v_existing.key_fingerprint=p_key_fingerprint
       and v_existing.signature_hex=p_signature_hex
       and v_existing.issued_at=p_issued_at
       and v_existing.proof_expires_at=p_proof_expires_at then
      return pg_catalog.jsonb_build_object(
        'renewal',v_existing.id,'renewed_through',v_existing.renewed_through);
    end if;
    return null;
  end if;

  v_now := pg_catalog.clock_timestamp();
  if p_issued_at > v_now
     or p_proof_expires_at <= v_now or p_proof_expires_at <= p_issued_at
     or p_proof_expires_at > p_issued_at + interval '5 minutes' then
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
    return null;
  end if;

  -- One signed renewal identity admits only one fact. A conflicting reuse is
  -- never treated as a retry.
  perform 1 from public.sentinel_managed_enrollment_renewals
    where organization_id=p_org and id=p_renewal;
  if found then return null; end if;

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
    return pg_catalog.jsonb_build_object('renewal',p_renewal,'renewed_through',v_through);
  exception when unique_violation then
    -- A concurrent proof may have won outside this enrollment's lock only for
    -- a malicious cross-scope identity. Reconcile exact immutable content;
    -- never treat conflicting reuse as success.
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
    return pg_catalog.jsonb_build_object(
      'renewal',v_existing.id,'renewed_through',v_existing.renewed_through);
  end if;
  return null;
end;
$$;

create function public.sentinel_managed_renew_enrollment(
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
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_managed_renew_enrollment(
    p_org,p_asset,p_enrollment,p_renewal,p_key_fingerprint,p_renewal_digest,
    p_signature_hex,p_issued_at,p_proof_expires_at);
end;
$$;

revoke all on function
  sentinel_private.sentinel_managed_renew_enrollment(uuid,uuid,uuid,uuid,text,text,text,timestamptz,timestamptz),
  public.sentinel_managed_renew_enrollment(uuid,uuid,uuid,uuid,text,text,text,timestamptz,timestamptz)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier;
grant execute on function
  sentinel_private.sentinel_managed_renew_enrollment(uuid,uuid,uuid,uuid,text,text,text,timestamptz,timestamptz),
  public.sentinel_managed_renew_enrollment(uuid,uuid,uuid,uuid,text,text,text,timestamptz,timestamptz)
  to sentinel_enrollment_verifier;

comment on function public.sentinel_managed_renew_enrollment(uuid,uuid,uuid,uuid,text,text,text,timestamptz,timestamptz) is
  'ADR-0037 proof-bound enrollment renewal for the dedicated enrollment verifier; exact retries reconcile without extending twice.';
