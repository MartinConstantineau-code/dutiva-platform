-- ADR-0037 migration 0033: explicit administrator cancellation of outstanding
-- managed enrollment and rotation invitations. Cancellation reduces authority;
-- it is not enrollment withdrawal, device uninstall, compromise recovery,
-- dispatch, execution or data access.

alter table public.sentinel_managed_invitations
  add column withdrawn_by uuid;
alter table public.sentinel_managed_rotation_invitations
  add column withdrawn_by uuid;

comment on column public.sentinel_managed_invitations.withdrawn_by is
  'Administrator whose action first withdrew this invitation, when withdrawal happened through managed authority.';
comment on column public.sentinel_managed_rotation_invitations.withdrawn_by is
  'Administrator whose action first withdrew this rotation invitation, when withdrawal happened through managed authority.';

-- Replacement invitations still cancel older outstanding invitations, but now
-- preserve which administrator caused that withdrawal. Only the first
-- withdrawal is evidence; later exact cancellation retries do not rewrite it.
create or replace function sentinel_private.sentinel_managed_invite(p_org uuid,p_asset uuid)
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
  update public.sentinel_managed_invitations set withdrawn_at=v_now, withdrawn_by=v_actor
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

create or replace function sentinel_private.sentinel_managed_invite_rotation(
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
  update public.sentinel_managed_rotation_invitations set withdrawn_at=v_now, withdrawn_by=v_actor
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

-- Explicit cancellation of an enrollment invitation. An already withdrawn
-- invitation is the same final state, so retrying cancellation succeeds
-- without rewriting the first withdrawal. A consumed invitation can no longer
-- be cancelled.
create function sentinel_private.sentinel_managed_withdraw_invitation(
  p_org uuid,p_asset uuid,p_invitation uuid
) returns boolean language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid := auth.uid();
  v_invitation public.sentinel_managed_invitations%rowtype;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or v_actor is null or not public.is_sentinel_admin(p_org) then return false; end if;
  perform 1 from public.organizations where id=p_org for update;
  if not found then return false; end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset for update;
  if not found then return false; end if;
  perform 1 from public.organization_members where organization_id=p_org
    and user_id=v_actor and role in ('owner','admin') for share;
  if not found then return false; end if;
  select * into v_invitation from public.sentinel_managed_invitations
    where organization_id=p_org and asset_id=p_asset and id=p_invitation for update;
  if not found or v_invitation.consumed_at is not null then return false; end if;
  if v_invitation.withdrawn_at is not null then return true; end if;
  update public.sentinel_managed_invitations
    set withdrawn_at=pg_catalog.clock_timestamp(), withdrawn_by=v_actor
    where organization_id=p_org and asset_id=p_asset and id=p_invitation
      and withdrawn_at is null;
  return true;
end $$;

create function public.sentinel_managed_withdraw_invitation(
  p_org uuid,p_asset uuid,p_invitation uuid
) returns boolean language plpgsql security invoker set search_path=''
as $$
begin
  return sentinel_private.sentinel_managed_withdraw_invitation(p_org,p_asset,p_invitation);
end;
$$;

-- Explicit cancellation of a rotation invitation uses the same final-state
-- retry semantics and never rewrites first withdrawal evidence.
create function sentinel_private.sentinel_managed_withdraw_rotation_invitation(
  p_org uuid,p_asset uuid,p_enrollment uuid,p_invitation uuid
) returns boolean language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid := auth.uid();
  v_invitation public.sentinel_managed_rotation_invitations%rowtype;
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
  perform 1 from public.organization_members where organization_id=p_org
    and user_id=v_actor and role in ('owner','admin') for share;
  if not found then return false; end if;
  select * into v_invitation from public.sentinel_managed_rotation_invitations
    where organization_id=p_org and asset_id=p_asset and enrollment_id=p_enrollment
      and id=p_invitation for update;
  if not found or v_invitation.consumed_at is not null then return false; end if;
  if v_invitation.withdrawn_at is not null then return true; end if;
  update public.sentinel_managed_rotation_invitations
    set withdrawn_at=pg_catalog.clock_timestamp(), withdrawn_by=v_actor
    where organization_id=p_org and asset_id=p_asset and enrollment_id=p_enrollment
      and id=p_invitation and withdrawn_at is null;
  return true;
end $$;

create function public.sentinel_managed_withdraw_rotation_invitation(
  p_org uuid,p_asset uuid,p_enrollment uuid,p_invitation uuid
) returns boolean language plpgsql security invoker set search_path=''
as $$
begin
  return sentinel_private.sentinel_managed_withdraw_rotation_invitation(
    p_org,p_asset,p_enrollment,p_invitation);
end;
$$;

revoke all on function
  sentinel_private.sentinel_managed_withdraw_invitation(uuid,uuid,uuid),
  public.sentinel_managed_withdraw_invitation(uuid,uuid,uuid),
  sentinel_private.sentinel_managed_withdraw_rotation_invitation(uuid,uuid,uuid,uuid),
  public.sentinel_managed_withdraw_rotation_invitation(uuid,uuid,uuid,uuid)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier;
grant execute on function
  sentinel_private.sentinel_managed_withdraw_invitation(uuid,uuid,uuid),
  public.sentinel_managed_withdraw_invitation(uuid,uuid,uuid),
  sentinel_private.sentinel_managed_withdraw_rotation_invitation(uuid,uuid,uuid,uuid),
  public.sentinel_managed_withdraw_rotation_invitation(uuid,uuid,uuid,uuid)
  to authenticated;

comment on function public.sentinel_managed_withdraw_invitation(uuid,uuid,uuid) is
  'ADR-0037 administrator cancellation of an outstanding managed enrollment invitation; retries preserve first withdrawal evidence.';
comment on function public.sentinel_managed_withdraw_rotation_invitation(uuid,uuid,uuid,uuid) is
  'ADR-0037 administrator cancellation of an outstanding enrollment-key rotation invitation; retries preserve first withdrawal evidence.';

-- Enrollment withdrawal already withdrew outstanding invitations. Preserve
-- the administrator responsible for that withdrawal as evidence as well.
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
  update public.sentinel_managed_invitations
    set withdrawn_at=pg_catalog.clock_timestamp(), withdrawn_by=v_actor
    where organization_id=p_org and asset_id=p_asset
      and consumed_at is null and withdrawn_at is null;
  update public.sentinel_managed_rotation_invitations
    set withdrawn_at=pg_catalog.clock_timestamp(), withdrawn_by=v_actor
    where organization_id=p_org and asset_id=p_asset and enrollment_id=p_enrollment
      and consumed_at is null and withdrawn_at is null;
  return true;
end $$;

-- The new withdrawal actor columns and rotation invitation issuer are managed
-- personnel references. Account erasure must pseudonymize them with the rest
-- of the authority chain; otherwise erasure either leaves the account id in
-- organization evidence or fails its own completeness check.
create or replace function sentinel_private.sentinel_delete_account(p_user uuid, p_operation_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_tables constant text[] := array[
    'ai_telemetry_events',
    'ai_usage_claims',
    'organization_members',
    'sentinel_chat_attachments',
    'sentinel_chat_messages',
    'sentinel_chat_threads',
    'sentinel_finding_events',
    'sentinel_memories',
    'sentinel_run_claims'
  ];
  v_lock_tables constant text[] := array[
    'ai_telemetry_events',
    'ai_usage_claims',
    'org_invites',
    'organization_members',
    'organizations',
    'profiles',
    'sentinel_chat_attachments',
    'sentinel_managed_enrollments',
    'sentinel_managed_grants',
    'sentinel_managed_plans',
    'sentinel_managed_approvals',
    'sentinel_managed_enrollment_revocations',
    'sentinel_managed_grant_revocations',
    'sentinel_managed_approval_withdrawals',
    'sentinel_managed_review_reservations',
    'sentinel_managed_invitations',
    'sentinel_managed_rotation_invitations',
    'sentinel_chat_messages',
    'sentinel_chat_threads',
    'sentinel_finding_events',
    'sentinel_memories',
    'sentinel_run_claims'
  ];
  v_table text;
  v_missing text[];
  v_auth_id uuid;
  v_email text;
  v_org uuid;
  v_remaining bigint;
begin
  if p_user is null then
    return jsonb_build_object('error', 'not_signed_in');
  end if;

  select id, email into v_auth_id, v_email
    from auth.users
   where id = p_user
   for update;
  if v_auth_id is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  v_email := lower(nullif(btrim(coalesce(v_email, '')), ''));

  foreach v_table in array v_lock_tables loop
    if to_regclass(format('public.%I', v_table)) is null then
      raise exception 'erasure_schema_missing:%', v_table;
    end if;
  end loop;

  select array_agg(c.relname order by c.relname) into v_missing
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    join pg_attribute a on a.attrelid = c.oid
   where n.nspname = 'public'
     and c.relkind in ('r', 'p')
     and a.attname = 'user_id'
     and a.attnum > 0
     and not a.attisdropped
     and c.relname <> all (v_user_tables);
  if v_missing is not null then
    raise exception 'erasure_schema_gap:%', array_to_string(v_missing, ',');
  end if;

  -- One deterministic order. Rows committed before the locks are inside the
  -- purge; rows after them cannot appear while the auth identity is deleted.
  for v_table in
    select c.relname
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public'
       and c.relkind in ('r', 'p')
       and c.relname = any (v_lock_tables)
     order by c.relname
  loop
    execute format('lock table public.%I in exclusive mode', v_table);
  end loop;

  -- Owner admission is decided after those locks, not by the edge function's
  -- earlier read. The established Sentinel rule is intentionally strict: a
  -- sole owner does not disappear while the organization still exists.
  for v_org in
    select m.organization_id from public.organization_members m
     where m.user_id = p_user and m.role = 'owner'
     order by m.organization_id
  loop
    if public.sentinel_owner_count(v_org) <= 1 then
      return jsonb_build_object('error', 'last_owner');
    end if;
  end loop;

  if v_email is not null then
    delete from public.org_invites where lower(email) = v_email;
  end if;

  -- Managed-protection rows are organization authority evidence, but their
  -- uuid fields still identify a person. The grantee's own grants are deleted
  -- (cascading their inert plans and approvals). Other actor fields are
  -- replaced by the nil erased-actor marker, which is never a member and
  -- therefore fails closed until explicit re-enrollment/offboarding exists.
  delete from public.sentinel_managed_grants where actor_id = p_user;
  update public.sentinel_managed_enrollments set enrolled_by = '00000000-0000-0000-0000-000000000000'
    where enrolled_by = p_user;
  update public.sentinel_managed_grants set granted_by = '00000000-0000-0000-0000-000000000000'
    where granted_by = p_user;
  update public.sentinel_managed_approvals set approved_by = '00000000-0000-0000-0000-000000000000'
    where approved_by = p_user;
  update public.sentinel_managed_enrollment_revocations set revoked_by = '00000000-0000-0000-0000-000000000000'
    where revoked_by = p_user;
  update public.sentinel_managed_grant_revocations set revoked_by = '00000000-0000-0000-0000-000000000000'
    where revoked_by = p_user;
  update public.sentinel_managed_approval_withdrawals set withdrawn_by = '00000000-0000-0000-0000-000000000000'
    where withdrawn_by = p_user;
  update public.sentinel_managed_invitations set issued_by = '00000000-0000-0000-0000-000000000000'
    where issued_by = p_user;
  update public.sentinel_managed_invitations set withdrawn_by = '00000000-0000-0000-0000-000000000000'
    where withdrawn_by = p_user;
  update public.sentinel_managed_rotation_invitations set issued_by = '00000000-0000-0000-0000-000000000000'
    where issued_by = p_user;
  update public.sentinel_managed_rotation_invitations set withdrawn_by = '00000000-0000-0000-0000-000000000000'
    where withdrawn_by = p_user;

  -- Organization cost/safety evidence stays aggregate, without the person.
  update public.ai_usage_claims set user_id = null where user_id = p_user;
  update public.ai_telemetry_events set user_id = null where user_id = p_user;

  if p_operation_id is not null then
    -- No update here: a receipt never changes the person it names.
    -- A conflicting id is an error and rolls the whole erasure back.
    insert into public.sentinel_erasure_operations (operation_id, erased_user_id, status)
    values (p_operation_id, p_user, 'account_deleted');
  end if;

  delete from auth.users where id = p_user;
  if not found then
    raise exception 'erasure_auth_user_missing';
  end if;

  foreach v_table in array v_user_tables loop
    execute format('select count(*) from public.%I where user_id = $1', v_table)
      into v_remaining
      using p_user;
    if v_remaining <> 0 then
      raise exception 'erasure_incomplete:%', v_table;
    end if;
  end loop;
  if exists (select 1 from public.profiles where id = p_user) then
    raise exception 'erasure_incomplete:profiles';
  end if;
  if v_email is not null and exists (
    select 1 from public.org_invites where lower(email) = v_email
  ) then
    raise exception 'erasure_incomplete:org_invites';
  end if;

  if exists (select 1 from public.sentinel_managed_enrollments where enrolled_by = p_user)
     or exists (select 1 from public.sentinel_managed_grants where actor_id = p_user or granted_by = p_user)
     or exists (select 1 from public.sentinel_managed_plans where actor_id = p_user)
     or exists (select 1 from public.sentinel_managed_approvals where approved_by = p_user)
     or exists (select 1 from public.sentinel_managed_enrollment_revocations where revoked_by = p_user)
     or exists (select 1 from public.sentinel_managed_grant_revocations where revoked_by = p_user)
     or exists (select 1 from public.sentinel_managed_approval_withdrawals where withdrawn_by = p_user)
     or exists (select 1 from public.sentinel_managed_review_reservations where actor_id = p_user)
     or exists (select 1 from public.sentinel_managed_invitations where issued_by = p_user or withdrawn_by = p_user)
     or exists (select 1 from public.sentinel_managed_rotation_invitations where issued_by = p_user or withdrawn_by = p_user) then
    raise exception 'erasure_incomplete:managed_authority';
  end if;

  -- Keep the established success contract: an empty object, with errors
  -- carrying `error`; the verification above is what success means.
  return '{}'::jsonb;
end;
$$;
