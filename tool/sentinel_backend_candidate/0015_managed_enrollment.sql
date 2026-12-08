-- ADR-0037 candidate 0015. Enrollment invitation and single-use consumption.
-- Requires 0012-0014. Not deployed; proof validation is in a trusted service,
-- not PostgreSQL. No endpoint or executable device credential is provisioned.

alter table public.sentinel_managed_enrollments
  add column public_key_hex text not null check (public_key_hex ~ '^[0-9a-f]{64}
revoke insert on public.sentinel_managed_enrollments from service_role;

create table public.sentinel_managed_invitations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  asset_id uuid not null,
  issued_by uuid not null,
  token_digest text not null unique check (token_digest ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null,
  expires_at timestamptz not null,
  consumed_at timestamptz,
  withdrawn_at timestamptz,
  foreign key (organization_id,asset_id)
    references public.sentinel_assets(organization_id,id) on delete cascade,
  check (expires_at > created_at),
  check (consumed_at is null or withdrawn_at is null)
);
alter table public.sentinel_managed_invitations enable row level security;
revoke all on public.sentinel_managed_invitations from public,anon,authenticated,service_role;

-- Returns the secret once; never persists its plaintext. Caller is the JWT
-- user. The frontend must present this secret without logging or telemetry.
create function public.sentinel_managed_invite(p_org uuid,p_asset uuid)
returns jsonb language plpgsql security definer set search_path=''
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
  perform 1 from public.organization_members where organization_id=p_org
    and user_id=v_actor and role in ('owner','admin') for share;
  if not found then return null; end if;
  v_now := pg_catalog.clock_timestamp();
  -- A new invitation replaces outstanding invitations, not active devices.
  update public.sentinel_managed_invitations set withdrawn_at=v_now
    where organization_id=p_org and asset_id=p_asset
      and consumed_at is null and withdrawn_at is null;
  v_token := pg_catalog.encode(extensions.gen_random_bytes(32),'hex');
  insert into public.sentinel_managed_invitations
    (organization_id,asset_id,issued_by,token_digest,created_at,expires_at)
    values (p_org,p_asset,v_actor,pg_catalog.encode(extensions.digest(
      pg_catalog.convert_to(v_token,'UTF8'),'sha256'),'hex'),v_now,v_now+interval '10 minutes')
    returning id into v_id;
  return pg_catalog.jsonb_build_object('invitation',v_id,'token',v_token);
end $$;

-- TRUST BOUNDARY: only the future trusted enrollment endpoint may call
-- after verifying Ed25519 proof over the exact org/asset/invitation/key.
-- A service-role caller can bypass cryptographic validation; a dedicated
-- scoped principal or in-database verifier is required for production.
create function public.sentinel_managed_consume_invite(
  p_org uuid,p_asset uuid,p_invitation uuid,p_token_digest text,p_public_key_hex text
) returns uuid language plpgsql security definer set search_path=''
as $$
declare
  v_invite public.sentinel_managed_invitations%rowtype;
  v_now timestamptz;
  v_key text;
  v_enrollment uuid;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or p_token_digest is null or p_token_digest !~ '^[0-9a-f]{64}$'
    or p_public_key_hex is null or p_public_key_hex !~ '^[0-9a-f]{64}$'
    then return null; end if;
  perform 1 from public.organizations where id=p_org
    and deletion_requested_at is null for update;
  if not found then return null; end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset
    and kind in ('host','device') and archived_at is null for update;
  if not found then return null; end if;
  select * into v_invite from public.sentinel_managed_invitations
    where organization_id=p_org and asset_id=p_asset and id=p_invitation for update;
  if not found then return null; end if;
  perform 1 from public.organization_members where organization_id=p_org
    and user_id=v_invite.issued_by and role in ('owner','admin') for share;
  if not found then return null; end if;
  v_now := pg_catalog.clock_timestamp();
  if v_invite.token_digest <> p_token_digest or v_invite.expires_at<=v_now
    or v_invite.consumed_at is not null or v_invite.withdrawn_at is not null
    or exists (select 1 from public.sentinel_managed_enrollments e
      where e.organization_id=p_org and e.asset_id=p_asset and e.expires_at>v_now
        and not exists (select 1 from public.sentinel_managed_enrollment_revocations r
          where r.organization_id=p_org and r.enrollment_id=e.id)) then return null; end if;
  v_key := pg_catalog.encode(extensions.digest(pg_catalog.decode(p_public_key_hex,'hex'),'sha256'),'hex');
  insert into public.sentinel_managed_enrollments
    (organization_id,asset_id,key_fingerprint,public_key_hex,enrolled_by,created_at,expires_at)
    values (p_org,p_asset,v_key,p_public_key_hex,v_invite.issued_by,v_now,v_now+interval '30 days')
    on conflict (key_fingerprint) do nothing returning id into v_enrollment;
  if v_enrollment is null then return null; end if;
  update public.sentinel_managed_invitations set consumed_at=v_now where id=p_invitation;
  return v_enrollment;
end $$;

revoke all on function public.sentinel_managed_invite(uuid,uuid),
  public.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text)
  from public,anon,authenticated,service_role;
grant execute on function public.sentinel_managed_invite(uuid,uuid) to authenticated;
grant execute on function public.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text) to service_role;

-- Enrollment withdrawal must disable new invitations as well as the active
-- enrollment. No key deletion, device uninstall or data access change here.
revoke insert on public.sentinel_managed_enrollment_revocations from service_role;
create function public.sentinel_managed_revoke_enrollment(p_org uuid,p_asset uuid,p_enrollment uuid)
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
  return true;
end $$;
revoke all on function public.sentinel_managed_revoke_enrollment(uuid,uuid,uuid)
  from public,anon,authenticated,service_role;
grant execute on function public.sentinel_managed_revoke_enrollment(uuid,uuid,uuid) to authenticated;
),
  add constraint sentinel_managed_enrollment_key_binding check (
    key_fingerprint = pg_catalog.encode(extensions.digest(
      pg_catalog.decode(public_key_hex,'hex'),'sha256'),'hex'));
revoke insert on public.sentinel_managed_enrollments from service_role;

create table public.sentinel_managed_invitations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  asset_id uuid not null,
  issued_by uuid not null,
  token_digest text not null unique check (token_digest ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null,
  expires_at timestamptz not null,
  consumed_at timestamptz,
  withdrawn_at timestamptz,
  foreign key (organization_id,asset_id)
    references public.sentinel_assets(organization_id,id) on delete cascade,
  check (expires_at > created_at),
  check (consumed_at is null or withdrawn_at is null)
);
alter table public.sentinel_managed_invitations enable row level security;
revoke all on public.sentinel_managed_invitations from public,anon,authenticated,service_role;

-- Returns the secret once; never persists its plaintext. Caller is the JWT
-- user. The frontend must present this secret without logging or telemetry.
create function public.sentinel_managed_invite(p_org uuid,p_asset uuid)
returns jsonb language plpgsql security definer set search_path=''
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
  perform 1 from public.organization_members where organization_id=p_org
    and user_id=v_actor and role in ('owner','admin') for share;
  if not found then return null; end if;
  v_now := pg_catalog.clock_timestamp();
  -- A new invitation replaces outstanding invitations, not active devices.
  update public.sentinel_managed_invitations set withdrawn_at=v_now
    where organization_id=p_org and asset_id=p_asset
      and consumed_at is null and withdrawn_at is null;
  v_token := pg_catalog.encode(extensions.gen_random_bytes(32),'hex');
  insert into public.sentinel_managed_invitations
    (organization_id,asset_id,issued_by,token_digest,created_at,expires_at)
    values (p_org,p_asset,v_actor,pg_catalog.encode(extensions.digest(
      pg_catalog.convert_to(v_token,'UTF8'),'sha256'),'hex'),v_now,v_now+interval '10 minutes')
    returning id into v_id;
  return pg_catalog.jsonb_build_object('invitation',v_id,'token',v_token);
end $$;

-- TRUST BOUNDARY: only the future trusted enrollment endpoint may call
-- after verifying Ed25519 proof over the exact org/asset/invitation/key.
-- A service-role caller can bypass cryptographic validation; a dedicated
-- scoped principal or in-database verifier is required for production.
create function public.sentinel_managed_consume_invite(
  p_org uuid,p_asset uuid,p_invitation uuid,p_token_digest text,p_public_key_hex text
) returns uuid language plpgsql security definer set search_path=''
as $$
declare
  v_invite public.sentinel_managed_invitations%rowtype;
  v_now timestamptz;
  v_key text;
  v_enrollment uuid;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or p_token_digest is null or p_token_digest !~ '^[0-9a-f]{64}$'
    or p_public_key_hex is null or p_public_key_hex !~ '^[0-9a-f]{64}$'
    then return null; end if;
  perform 1 from public.organizations where id=p_org
    and deletion_requested_at is null for update;
  if not found then return null; end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset
    and kind in ('host','device') and archived_at is null for update;
  if not found then return null; end if;
  select * into v_invite from public.sentinel_managed_invitations
    where organization_id=p_org and asset_id=p_asset and id=p_invitation for update;
  if not found then return null; end if;
  perform 1 from public.organization_members where organization_id=p_org
    and user_id=v_invite.issued_by and role in ('owner','admin') for share;
  if not found then return null; end if;
  v_now := pg_catalog.clock_timestamp();
  if v_invite.token_digest <> p_token_digest or v_invite.expires_at<=v_now
    or v_invite.consumed_at is not null or v_invite.withdrawn_at is not null
    or exists (select 1 from public.sentinel_managed_enrollments e
      where e.organization_id=p_org and e.asset_id=p_asset and e.expires_at>v_now
        and not exists (select 1 from public.sentinel_managed_enrollment_revocations r
          where r.organization_id=p_org and r.enrollment_id=e.id)) then return null; end if;
  v_key := pg_catalog.encode(extensions.digest(pg_catalog.decode(p_public_key_hex,'hex'),'sha256'),'hex');
  insert into public.sentinel_managed_enrollments
    (organization_id,asset_id,key_fingerprint,public_key_hex,enrolled_by,created_at,expires_at)
    values (p_org,p_asset,v_key,p_public_key_hex,v_invite.issued_by,v_now,v_now+interval '30 days')
    on conflict (key_fingerprint) do nothing returning id into v_enrollment;
  if v_enrollment is null then return null; end if;
  update public.sentinel_managed_invitations set consumed_at=v_now where id=p_invitation;
  return v_enrollment;
end $$;

revoke all on function public.sentinel_managed_invite(uuid,uuid),
  public.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text)
  from public,anon,authenticated,service_role;
grant execute on function public.sentinel_managed_invite(uuid,uuid) to authenticated;
grant execute on function public.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text) to service_role;

-- Enrollment withdrawal must disable new invitations as well as the active
-- enrollment. No key deletion, device uninstall or data access change here.
revoke insert on public.sentinel_managed_enrollment_revocations from service_role;
create function public.sentinel_managed_revoke_enrollment(p_org uuid,p_asset uuid,p_enrollment uuid)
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
  return true;
end $$;
revoke all on function public.sentinel_managed_revoke_enrollment(uuid,uuid,uuid)
  from public,anon,authenticated,service_role;
grant execute on function public.sentinel_managed_revoke_enrollment(uuid,uuid,uuid) to authenticated;
