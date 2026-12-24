-- ADR-0037 migration 0055: audit erasure-triggering managed-authority
-- changes. One tenant-scoped row records the aggregate categories changed by
-- verified account erasure without copying the erased auth user id, membership
-- ids, authority-row ids, secrets, keys or signatures into immutable detail.
-- The row is evidence of database authority deletion/pseudonymization only; it
-- does not prove device uninstall, compromise recovery, network delivery,
-- dispatch, execution, data access or production connectivity. The replacement also closes
-- review-reservation pseudonymization in the same strict schema sweep, although
-- current admission rules already bind a reservation actor to the cascading
-- plan actor. Exact erasure-evidence retention/purge semantics remain an
-- unresolved founder privacy decision.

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
    or (action='renew_enrollment' and outcome in ('renewed','already_renewed','refused'))
    or (action='rotate_enrollment_key' and outcome in ('rotated','already_rotated','refused'))
    or (action='revoke_enrollment' and outcome in ('revoked','already_revoked','refused'))
    or (action='erase_managed_authority' and outcome in ('applied'))
  );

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
    'sentinel_managed_command_cancellations',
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
  v_deleted_grants integer;
  v_enrollments_pseudonymized integer;
  v_grants_pseudonymized integer;
  v_approvals_pseudonymized integer;
  v_enrollment_revocations_pseudonymized integer;
  v_grant_revocations_pseudonymized integer;
  v_approval_withdrawals_pseudonymized integer;
  v_review_reservations_pseudonymized integer;
  v_invitations_pseudonymized integer;
  v_invitation_withdrawals_pseudonymized integer;
  v_rotation_invitations_pseudonymized integer;
  v_rotation_withdrawals_pseudonymized integer;
  v_command_cancellations_pseudonymized integer;
  v_erasure_detail jsonb;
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
  -- The audit row is deliberately aggregate: it records which categories of
  -- authority changed in each tenant without copying the erased auth user id,
  -- membership ids, secrets, keys, signatures or authority-row identifiers.
  for v_org in
    select distinct organization_id from (
      select organization_id from public.sentinel_managed_enrollments where enrolled_by=p_user
      union select organization_id from public.sentinel_managed_grants where actor_id=p_user or granted_by=p_user
      union select organization_id from public.sentinel_managed_plans where actor_id=p_user
      union select organization_id from public.sentinel_managed_approvals where approved_by=p_user
      union select organization_id from public.sentinel_managed_enrollment_revocations where revoked_by=p_user
      union select organization_id from public.sentinel_managed_grant_revocations where revoked_by=p_user
      union select organization_id from public.sentinel_managed_approval_withdrawals where withdrawn_by=p_user
      union select organization_id from public.sentinel_managed_review_reservations where actor_id=p_user
      union select organization_id from public.sentinel_managed_invitations where issued_by=p_user or withdrawn_by=p_user
      union select organization_id from public.sentinel_managed_rotation_invitations where issued_by=p_user or withdrawn_by=p_user
      union select organization_id from public.sentinel_managed_command_cancellations where cancelled_by=p_user
    ) affected
    order by organization_id
  loop
    delete from public.sentinel_managed_grants
      where organization_id=v_org and actor_id = p_user;
    get diagnostics v_deleted_grants = row_count;
    update public.sentinel_managed_enrollments set enrolled_by = '00000000-0000-0000-0000-000000000000'
      where organization_id=v_org and enrolled_by = p_user;
    get diagnostics v_enrollments_pseudonymized = row_count;
    update public.sentinel_managed_grants set granted_by = '00000000-0000-0000-0000-000000000000'
      where organization_id=v_org and granted_by = p_user;
    get diagnostics v_grants_pseudonymized = row_count;
    update public.sentinel_managed_approvals set approved_by = '00000000-0000-0000-0000-000000000000'
      where organization_id=v_org and approved_by = p_user;
    get diagnostics v_approvals_pseudonymized = row_count;
    update public.sentinel_managed_enrollment_revocations set revoked_by = '00000000-0000-0000-0000-000000000000'
      where organization_id=v_org and revoked_by = p_user;
    get diagnostics v_enrollment_revocations_pseudonymized = row_count;
    update public.sentinel_managed_grant_revocations set revoked_by = '00000000-0000-0000-0000-000000000000'
      where organization_id=v_org and revoked_by = p_user;
    get diagnostics v_grant_revocations_pseudonymized = row_count;
    update public.sentinel_managed_approval_withdrawals set withdrawn_by = '00000000-0000-0000-0000-000000000000'
      where organization_id=v_org and withdrawn_by = p_user;
    get diagnostics v_approval_withdrawals_pseudonymized = row_count;
    update public.sentinel_managed_review_reservations set actor_id = '00000000-0000-0000-0000-000000000000'
      where organization_id=v_org and actor_id = p_user;
    get diagnostics v_review_reservations_pseudonymized = row_count;
    update public.sentinel_managed_invitations set issued_by = '00000000-0000-0000-0000-000000000000'
      where organization_id=v_org and issued_by = p_user;
    get diagnostics v_invitations_pseudonymized = row_count;
    update public.sentinel_managed_invitations set withdrawn_by = '00000000-0000-0000-0000-000000000000'
      where organization_id=v_org and withdrawn_by = p_user;
    get diagnostics v_invitation_withdrawals_pseudonymized = row_count;
    update public.sentinel_managed_rotation_invitations set issued_by = '00000000-0000-0000-0000-000000000000'
      where organization_id=v_org and issued_by = p_user;
    get diagnostics v_rotation_invitations_pseudonymized = row_count;
    update public.sentinel_managed_rotation_invitations set withdrawn_by = '00000000-0000-0000-0000-000000000000'
      where organization_id=v_org and withdrawn_by = p_user;
    get diagnostics v_rotation_withdrawals_pseudonymized = row_count;
    update public.sentinel_managed_command_cancellations set cancelled_by = '00000000-0000-0000-0000-000000000000'
      where organization_id=v_org and cancelled_by = p_user;
    get diagnostics v_command_cancellations_pseudonymized = row_count;

    if v_deleted_grants<>0 or v_enrollments_pseudonymized<>0
       or v_grants_pseudonymized<>0 or v_approvals_pseudonymized<>0
       or v_enrollment_revocations_pseudonymized<>0 or v_grant_revocations_pseudonymized<>0
       or v_approval_withdrawals_pseudonymized<>0 or v_review_reservations_pseudonymized<>0
       or v_invitations_pseudonymized<>0 or v_invitation_withdrawals_pseudonymized<>0
       or v_rotation_invitations_pseudonymized<>0 or v_rotation_withdrawals_pseudonymized<>0
       or v_command_cancellations_pseudonymized<>0 then
      v_erasure_detail := pg_catalog.jsonb_build_object(
        'target_organization_id',v_org::text,
        'deleted_grant_count',v_deleted_grants,
        'enrollments_pseudonymized_count',v_enrollments_pseudonymized,
        'grants_pseudonymized_count',v_grants_pseudonymized,
        'approvals_pseudonymized_count',v_approvals_pseudonymized,
        'enrollment_revocations_pseudonymized_count',v_enrollment_revocations_pseudonymized,
        'grant_revocations_pseudonymized_count',v_grant_revocations_pseudonymized,
        'approval_withdrawals_pseudonymized_count',v_approval_withdrawals_pseudonymized,
        'review_reservations_pseudonymized_count',v_review_reservations_pseudonymized,
        'invitations_pseudonymized_count',v_invitations_pseudonymized,
        'invitation_withdrawals_pseudonymized_count',v_invitation_withdrawals_pseudonymized,
        'rotation_invitations_pseudonymized_count',v_rotation_invitations_pseudonymized,
        'rotation_withdrawals_pseudonymized_count',v_rotation_withdrawals_pseudonymized,
        'command_cancellations_pseudonymized_count',v_command_cancellations_pseudonymized);
      perform sentinel_private.sentinel_managed_action_audit(
        v_org,null,'erase_managed_authority','applied','service_role',v_erasure_detail);
    end if;
  end loop;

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
     or exists (select 1 from public.sentinel_managed_rotation_invitations where issued_by = p_user or withdrawn_by = p_user)
     or exists (select 1 from public.sentinel_managed_command_cancellations where cancelled_by = p_user) then
    raise exception 'erasure_incomplete:managed_authority';
  end if;

  -- Keep the established success contract: an empty object, with errors
  -- carrying `error`; the verification above is what success means.
  return '{}'::jsonb;
end;
$$;
