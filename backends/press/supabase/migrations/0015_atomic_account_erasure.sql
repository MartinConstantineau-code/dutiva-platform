-- 0015_atomic_account_erasure.sql — Press account erasure commits rows and
-- the auth identity together, with a durable exact-key storage receipt.
--
-- The edge function previously removed rows one PostgREST call at a time and
-- deleted attachment bytes best-effort before the auth user. A crash or one
-- failed update could therefore leave a half-erased account while storage
-- rows (the only map to arbitrary legacy object keys) were already gone.
-- This RPC is the serialized account boundary. Attachment bytes remain
-- outside SQL, so their exact keys commit in a minimal cleanup receipt and
-- are retired only after the objects are gone.

create table if not exists public.press_erasure_cleanups (
  erased_user_id uuid primary key,
  bucket text not null,
  storage_keys jsonb not null default '[]'::jsonb,
  attempts integer not null default 0 check (attempts >= 0),
  last_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (jsonb_typeof(storage_keys) = 'array')
);

alter table public.press_erasure_cleanups enable row level security;
revoke all on public.press_erasure_cleanups from public, anon, authenticated;
grant select, insert, update, delete on public.press_erasure_cleanups to service_role;

comment on table public.press_erasure_cleanups is
  'Minimal operational receipts for finishing Press attachment erasure after the atomic account purge; deleted when the exact stored objects are gone.';

create or replace function public.press_erase_account(p_user uuid, p_email text default null)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user_tables constant text[] := array[
    'ai_telemetry_events',
    'ai_usage_claims',
    'press_access',
    'press_chat_attachments',
    'press_chat_messages',
    'press_chat_threads',
    'press_memories'
  ];
  v_lock_tables constant text[] := array[
    'ai_telemetry_events',
    'ai_usage_claims',
    'press_access',
    'press_chat_attachments',
    'press_chat_messages',
    'press_chat_threads',
    'press_invitations',
    'press_memories',
    'profiles'
  ];
  v_table text;
  v_missing text[];
  v_access jsonb;
  v_keys jsonb;
  v_remaining bigint;
  v_email text := lower(nullif(btrim(coalesce(p_email, '')), ''));
begin
  if p_user is null then
    return jsonb_build_object('error', 'user_required');
  end if;

  perform id from auth.users where id = p_user for update;
  if not found then
    return jsonb_build_object('error', 'not_found');
  end if;

  foreach v_table in array v_lock_tables loop
    if to_regclass(format('public.%I', v_table)) is null then
      raise exception 'erasure_schema_missing:%', v_table;
    end if;
  end loop;

  -- Every user_id-keyed table in Press is either personal and deleted here
  -- or organization usage evidence deliberately unkeyed here. A new one is
  -- a schema gap and refuses erasure rather than being forgotten.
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

  -- One deterministic order. Concurrent writers either commit before the
  -- locks (and are included) or block until the auth identity is gone.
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

  -- Ownership admission stays the serialized rule written for account
  -- deletion, including closing a desk left with no member. Because this is
  -- the same transaction, a later failure rolls that admission back too.
  select press_private.press_delete_account_access(p_user) into v_access;
  if coalesce(v_access ->> 'error', '') <> '' then
    return v_access;
  end if;
  if coalesce((v_access ->> 'ok')::boolean, false) is not true then
    raise exception 'erasure_access_failed';
  end if;

  -- Capture keys after the locks: an attachment committed while this
  -- transaction waited is both in the row purge and in the storage receipt.
  select coalesce(jsonb_agg(storage_key order by storage_key), '[]'::jsonb)
    into v_keys
    from public.press_chat_attachments
   where user_id = p_user;

  insert into public.press_erasure_cleanups (
    erased_user_id, bucket, storage_keys
  ) values (
    p_user, 'press-chat-attachments', coalesce(v_keys, '[]'::jsonb)
  )
  on conflict (erased_user_id) do update set
    bucket = excluded.bucket,
    storage_keys = excluded.storage_keys,
    attempts = 0,
    last_error = null,
    updated_at = now();

  delete from public.press_invitations
   where claimed_by = p_user
      or (v_email is not null and lower(email) = v_email);

  delete from public.press_chat_attachments where user_id = p_user;
  delete from public.press_chat_messages where user_id = p_user;
  delete from public.press_chat_threads where user_id = p_user;
  delete from public.press_memories where user_id = p_user;

  -- Organization cost/safety evidence stays aggregate, without the person.
  update public.ai_usage_claims set user_id = null where user_id = p_user;
  update public.ai_telemetry_events set user_id = null where user_id = p_user;

  delete from public.profiles where id = p_user;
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
  if exists (
    select 1 from public.press_invitations
    where claimed_by = p_user or (v_email is not null and lower(email) = v_email)
  ) then
    raise exception 'erasure_incomplete:press_invitations';
  end if;

  return jsonb_build_object(
    'ok', true,
    'bucket', 'press-chat-attachments',
    'storage_keys', coalesce(v_keys, '[]'::jsonb)
  );
end;
$$;

revoke execute on function public.press_erase_account(uuid, text)
  from public, anon, authenticated;
grant execute on function public.press_erase_account(uuid, text) to service_role;

comment on function public.press_erase_account(uuid, text) is
  'Atomic Press erasure: serialized ownership admission, member rows and the auth user in one transaction, with exact attachment keys preserved for storage cleanup.';
