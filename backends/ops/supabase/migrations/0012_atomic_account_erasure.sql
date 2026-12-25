-- 0012_atomic_account_erasure.sql — Ops account erasure commits organization
-- admission, personal rows and the auth identity together, with exact legacy
-- attachment keys preserved for storage cleanup.
--
-- The edge function previously erased invitations, Helm rows, memberships,
-- organization closure state, profile and auth in separate PostgREST calls.
-- A failure in the middle left a half-erased account; attachment bytes were
-- best-effort and their row-to-key map could already be gone. SQL cannot
-- delete storage objects, so the exact keys commit in a minimal receipt and
-- the sweep retries them until they are gone.

create table if not exists public.ops_erasure_cleanups (
  erased_user_id uuid primary key,
  bucket text not null,
  storage_keys jsonb not null default '[]'::jsonb,
  attempts integer not null default 0 check (attempts >= 0),
  last_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (jsonb_typeof(storage_keys) = 'array')
);

alter table public.ops_erasure_cleanups enable row level security;
revoke all on public.ops_erasure_cleanups from public, anon, authenticated;
grant select, insert, update, delete on public.ops_erasure_cleanups to service_role;

comment on table public.ops_erasure_cleanups is
  'Minimal operational receipts for finishing Ops attachment erasure after the atomic account purge; deleted when the exact stored objects are gone.';

-- Organization cost evidence remains useful after erasure, but the person
-- key cannot. Press made the same separation in 0011; Ops applies it here.
alter table public.ai_usage_claims alter column user_id drop not null;

create or replace function public.ops_erase_account(p_user uuid, p_email text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_tables constant text[] := array[
    'ai_telemetry_events',
    'ai_usage_claims',
    'helm_write_tokens',
    'organization_members'
  ];
  v_member_tables constant text[] := array[
    'helm_chat_attachments',
    'helm_memories',
    'helm_messages',
    'helm_proposals',
    'helm_threads',
    'notifications'
  ];
  v_lock_tables constant text[] := array[
    'ai_telemetry_events',
    'ai_usage_claims',
    'helm_chat_attachments',
    'helm_memories',
    'helm_messages',
    'helm_proposals',
    'helm_threads',
    'helm_write_tokens',
    'notifications',
    'org_invites',
    'organization_members',
    'organizations',
    'profiles'
  ];
  v_table text;
  v_missing text[];
  v_auth_id uuid;
  v_auth_email text;
  v_email text;
  v_membership record;
  v_memberships uuid[] := '{}';
  v_orgs uuid[] := '{}';
  v_blocked uuid[] := '{}';
  v_emptied uuid[] := '{}';
  v_org uuid;
  v_closing boolean;
  v_others integer;
  v_other_owners integer;
  v_keys jsonb;
  v_remaining bigint;
begin
  if p_user is null then
    return jsonb_build_object('error', 'not_signed_in');
  end if;

  select id, email into v_auth_id, v_auth_email
    from auth.users
   where id = p_user
   for update;
  if v_auth_id is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  v_email := lower(nullif(btrim(coalesce(nullif(p_email, ''), v_auth_email, '')), ''));

  foreach v_table in array v_lock_tables loop
    if to_regclass(format('public.%I', v_table)) is null then
      raise exception 'erasure_schema_missing:%', v_table;
    end if;
  end loop;

  -- A new exact user_id/member_id key is a schema gap until its erasure rule
  -- is deliberately added. created_by/actor-style organization attribution is
  -- separate historical evidence and is nulled by its auth foreign keys.
  select array_agg(c.relname || '.' || a.attname order by c.relname || '.' || a.attname)
    into v_missing
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    join pg_attribute a on a.attrelid = c.oid
   where n.nspname = 'public'
     and c.relkind in ('r', 'p')
     and a.attnum > 0
     and not a.attisdropped
     and (
       (a.attname = 'user_id' and c.relname <> all (v_user_tables))
       or (a.attname = 'member_id' and c.relname <> all (v_member_tables))
     );
  if v_missing is not null then
    raise exception 'erasure_schema_gap:%', array_to_string(v_missing, ',');
  end if;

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

  -- Admission is decided after the locks. An organization left with nobody
  -- closes on the same lifecycle as an owner closing it; an organization
  -- with other members but no other open owner blocks erasure.
  for v_membership in
    select id, organization_id, role
      from public.organization_members
     where user_id = p_user
     order by organization_id
  loop
    v_memberships := array_append(v_memberships, v_membership.id);
    v_orgs := array_append(v_orgs, v_membership.organization_id);
    select closing_requested_at is not null into v_closing
      from public.organizations
     where id = v_membership.organization_id;
    select count(*) into v_others
      from public.organization_members
     where organization_id = v_membership.organization_id
       and user_id <> p_user;
    if v_others = 0 then
      if not coalesce(v_closing, false) then
        v_emptied := array_append(v_emptied, v_membership.organization_id);
      end if;
    elsif v_membership.role = 'owner' and not coalesce(v_closing, false) then
      select count(*) into v_other_owners
        from public.organization_members
       where organization_id = v_membership.organization_id
         and user_id <> p_user
         and role = 'owner';
      if v_other_owners = 0 then
        v_blocked := array_append(v_blocked, v_membership.organization_id);
      end if;
    end if;
  end loop;
  if array_length(v_blocked, 1) is not null then
    return jsonb_build_object('error', 'last_owner', 'org_ids', to_jsonb(v_blocked));
  end if;

  -- Capture exact keys after the locks. Legacy keys are arbitrary, so this
  -- committed receipt is the only durable complete map after the rows cascade.
  select coalesce(jsonb_agg(a.storage_path order by a.storage_path), '[]'::jsonb)
    into v_keys
    from public.helm_chat_attachments a
   where a.member_id = any (v_memberships);

  insert into public.ops_erasure_cleanups (erased_user_id, bucket, storage_keys)
  values (p_user, 'helm-chat-attachments', coalesce(v_keys, '[]'::jsonb))
  on conflict (erased_user_id) do update set
    bucket = excluded.bucket,
    storage_keys = excluded.storage_keys,
    attempts = 0,
    last_error = null,
    updated_at = now();

  foreach v_org in array v_emptied loop
    update public.organizations
       set closing_requested_at = now(),
           closing_requested_by = null,
           purge_after = now() + interval '30 days'
     where id = v_org
       and closing_requested_at is null;
  end loop;

  if v_email is not null then
    delete from public.org_invites where lower(email) = v_email;
  end if;

  -- Organization cost/safety evidence stays aggregate, without the person.
  update public.ai_usage_claims set user_id = null where user_id = p_user;
  update public.ai_telemetry_events set user_id = null where user_id = p_user;

  -- Auth is deliberately last. Its cascades remove memberships and every
  -- member-keyed Helm/notification row in this same transaction; any failure
  -- rolls back invitations, closures and usage unkeying with them.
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
  foreach v_table in array v_member_tables loop
    execute format('select count(*) from public.%I where member_id = any ($1)', v_table)
      into v_remaining
      using v_memberships;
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

  return jsonb_build_object(
    'ok', true,
    'bucket', 'helm-chat-attachments',
    'storage_keys', coalesce(v_keys, '[]'::jsonb),
    'closing_org_ids', to_jsonb(coalesce(v_emptied, '{}'::uuid[]))
  );
end;
$$;

revoke execute on function public.ops_erase_account(uuid, text)
  from public, anon, authenticated;
grant execute on function public.ops_erase_account(uuid, text) to service_role;

comment on function public.ops_erase_account(uuid, text) is
  'Atomic Ops erasure: ownership admission, organization closure, member rows and the auth user in one transaction, with exact attachment keys preserved for storage cleanup.';
