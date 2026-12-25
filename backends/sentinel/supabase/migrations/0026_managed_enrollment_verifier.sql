-- ADR-0037 migration 0026: exact-retry enrollment consumption and its narrow
-- verifier principal. The source-tree endpoint validates proof; credential
-- provisioning, deployment and production transport remain operational gaps.

-- Remember which invitation created an enrollment. Without this immutable
-- binding, an exact retry after a lost response cannot be distinguished from
-- an attempt to reuse the one-use invitation. Existing synthetic rows may
-- have no invitation; every new consumed enrollment writes it.
alter table public.sentinel_managed_invitations
  add constraint sentinel_managed_invitations_org_asset_id_uniq
  unique (organization_id, asset_id, id);
alter table public.sentinel_managed_enrollments
  add column invitation_id uuid;
alter table public.sentinel_managed_enrollments
  add constraint sentinel_managed_enrollments_invitation_fk
  foreign key (organization_id, asset_id, invitation_id)
  references public.sentinel_managed_invitations(organization_id, asset_id, id)
  on delete cascade;
create index sentinel_managed_enrollments_invitation_lookup
  on public.sentinel_managed_enrollments(organization_id, asset_id, invitation_id, key_fingerprint);

create or replace function sentinel_private.sentinel_managed_consume_invite(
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
  -- Lock in the same parent-to-child order as invitation issuance whether
  -- the rows are currently active or not. Currency is checked only for a new
  -- enrollment below; exact reconciliation adds no fact.
  perform 1 from public.organizations where id=p_org for update;
  if not found then return null; end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset for update;
  if not found then return null; end if;
  select * into v_invite from public.sentinel_managed_invitations
    where organization_id=p_org and asset_id=p_asset and id=p_invitation for update;
  if not found then return null; end if;
  if v_invite.token_digest <> p_token_digest or v_invite.withdrawn_at is not null then
    return null;
  end if;

  v_key := pg_catalog.encode(extensions.digest(pg_catalog.decode(p_public_key_hex,'hex'),'sha256'),'hex');
  if v_invite.consumed_at is not null then
    -- Consumption is one-use for new facts, but an exact retry must reconcile:
    -- otherwise a lost response permanently strands the device key and gives
    -- the caller no enrollment identity. Returning the existing row adds no fact.
    select e.id into v_enrollment from public.sentinel_managed_enrollments e
      where e.organization_id=p_org and e.asset_id=p_asset and e.invitation_id=p_invitation
        and e.key_fingerprint=v_key and e.public_key_hex=p_public_key_hex;
    if found then return v_enrollment; end if;
    return null;
  end if;

  perform 1 from public.organizations where id=p_org
    and deletion_requested_at is null;
  if not found then return null; end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset
    and kind in ('host','device') and archived_at is null;
  if not found then return null; end if;
  perform 1 from public.organization_members where organization_id=p_org
    and user_id=v_invite.issued_by and role in ('owner','admin') for share;
  if not found then return null; end if;

  v_now := pg_catalog.clock_timestamp();
  if v_invite.expires_at<=v_now
    or exists (select 1 from public.sentinel_managed_enrollments e
      where e.organization_id=p_org and e.asset_id=p_asset and e.expires_at>v_now
        and not exists (select 1 from public.sentinel_managed_enrollment_revocations r
          where r.organization_id=p_org and r.enrollment_id=e.id)) then return null; end if;
  insert into public.sentinel_managed_enrollments
    (organization_id,asset_id,key_fingerprint,public_key_hex,enrolled_by,created_at,expires_at,invitation_id)
    values (p_org,p_asset,v_key,p_public_key_hex,v_invite.issued_by,v_now,v_now+interval '30 days',p_invitation)
    on conflict (key_fingerprint) do nothing returning id into v_enrollment;
  if v_enrollment is null then return null; end if;
  update public.sentinel_managed_invitations set consumed_at=v_now where id=p_invitation;
  return v_enrollment;
end $$;

-- The enrollment verifier is separate from the command/receipt verifier. It
-- may only consume one proof-bearing invitation through the guarded RPC. It
-- has no table privileges and no invitation-creation or managed-command grant.
do $$
begin
  create role sentinel_enrollment_verifier nologin;
exception when duplicate_object then null;
end $$;
do $$
begin
  if exists (select 1 from pg_catalog.pg_roles where rolname='authenticator') then
    execute 'grant sentinel_enrollment_verifier to authenticator';
  end if;
end $$;

grant usage on schema sentinel_private to sentinel_enrollment_verifier;

revoke all on function
  sentinel_private.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text),
  public.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text)
  from public, anon, authenticated, service_role, sentinel_command_verifier;
grant execute on function
  sentinel_private.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text),
  public.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text)
  to sentinel_enrollment_verifier;

comment on function public.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text) is
  'ADR-0037 proof-bearing enrollment consumption for the dedicated enrollment verifier; exact retries reconcile by invitation/key.';
