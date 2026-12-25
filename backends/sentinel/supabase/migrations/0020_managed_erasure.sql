-- 0020_managed_erasure.sql — verified account erasure covers the inert
-- managed-protection authority boundary added by migrations 0015–0019.
--
-- These records are organizational authority evidence, not public profile
-- data, but their personnel fields still contain account UUIDs. Erasure
-- deletes the erased grantee's own inert grants and pseudonymizes every other
-- personnel reference with the nil erased-actor marker. That marker is not an
-- organization member, so affected managed authority fails closed instead of
-- continuing under a personally identifiable actor. Active managed execution,
-- audit retention and offboarding/rotation semantics remain release blockers.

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
     or exists (select 1 from public.sentinel_managed_invitations where issued_by = p_user) then
    raise exception 'erasure_incomplete:managed_authority';
  end if;

  -- Keep the established success contract: an empty object, with errors
  -- carrying `error`; the verification above is what success means.
  return '{}'::jsonb;
end;
$$;


revoke all on function sentinel_private.sentinel_delete_account(uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function sentinel_private.sentinel_delete_account(uuid, uuid) to service_role;

create or replace function public.sentinel_delete_account(p_user uuid, p_operation_id uuid default null)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_delete_account(p_user, p_operation_id);
end;
$$;

revoke all on function public.sentinel_delete_account(uuid, uuid) from public, anon, authenticated;
grant execute on function public.sentinel_delete_account(uuid, uuid) to service_role;

comment on function public.sentinel_delete_account(uuid, uuid) is
  'Verified atomic Sentinel erasure with an operation receipt, including pseudonymized inert managed-authority personnel references.';
