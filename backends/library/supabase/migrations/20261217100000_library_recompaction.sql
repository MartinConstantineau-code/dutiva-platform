-- Library hosted recompaction object semantics (ADR-0029). A recompacted
-- chunk never overwrites the object other devices may still be reading. It is
-- uploaded to a rewrite-specific key, verified by size, then atomically made
-- the ledger object; the superseded object enters the durable deletion outbox.
-- The server still sees only the opaque chunk id, ciphertext sizes and
-- lifecycle timestamps needed for quota and garbage collection.

alter table public.shelf_rate_windows drop constraint if exists shelf_rate_windows_action_check;
alter table public.shelf_rate_windows add constraint shelf_rate_windows_action_check
  check (action in (
    'open_upload', 'add_chunks', 'sign_upload', 'complete_chunk',
    'commit_upload', 'sign_download', 'delete_item_chunks', 'sync_write', 'sync_feed',
    'register_device', 'export', 'export_chunks', 'erase_account', 'put_recovery_key',
    'sign_rewrite', 'complete_rewrite'
  ));

create or replace function public.shelf_claim_storage_rate(
  p_user_id uuid,
  p_action text
) returns boolean
language plpgsql set search_path = pg_catalog, public as $$
declare
  hourly integer;
  claimed integer;
begin
  hourly := case p_action
    when 'open_upload' then 60
    when 'add_chunks' then 600
    when 'sign_upload' then 5000
    when 'complete_chunk' then 5000
    when 'commit_upload' then 120
    when 'sign_download' then 10000
    when 'delete_item_chunks' then 120
    when 'sync_write' then 300
    when 'sync_feed' then 600
    when 'register_device' then 60
    when 'export' then 120
    when 'export_chunks' then 600
    when 'erase_account' then 12
    when 'put_recovery_key' then 60
    when 'sign_rewrite' then 5000
    when 'complete_rewrite' then 5000
    else 0
  end;
  if hourly = 0 then return false; end if;
  if not exists (select 1 from public.shelf_accounts where user_id = p_user_id) then
    raise exception 'account_required' using errcode = 'P0001';
  end if;
  insert into public.shelf_rate_windows(user_id, action, window_started_at, request_count)
  values (p_user_id, p_action, now(), 1)
  on conflict (user_id, action) do update set
    window_started_at = case
      when public.shelf_rate_windows.window_started_at + interval '1 hour' <= now()
        then now()
      else public.shelf_rate_windows.window_started_at
    end,
    request_count = case
      when public.shelf_rate_windows.window_started_at + interval '1 hour' <= now()
        then 1
      else case
        when public.shelf_rate_windows.request_count >= hourly then hourly + 1
        else public.shelf_rate_windows.request_count + 1
      end
    end
  returning request_count into claimed;
  return claimed <= hourly;
end $$;
revoke execute on function public.shelf_claim_storage_rate(uuid, text) from public, anon, authenticated;

-- Recompaction can make two object rows exist for one logical chunk: the
-- superseded object and, later, the current rewrite object. The outbox therefore
-- keys each object independently instead of pretending one chunk can have only
-- one pending object deletion. `delete_ledger` separates removal of the logical
-- chunk ledger from cleanup of a superseded object for a still-referenced chunk.
alter table public.shelf_object_deletions
  add column if not exists delete_ledger boolean not null default true;
alter table public.shelf_object_deletions
  drop constraint if exists shelf_object_deletions_pkey;
alter table public.shelf_object_deletions
  add primary key (user_id, object_key);
create index if not exists shelf_object_deletions_chunk_idx
  on public.shelf_object_deletions (user_id, chunk_id);

-- Rewrite rows have no account/chunk foreign key: cancellation evidence must
-- survive account-row erasure long enough for the sweep to remove an object
-- that a non-revocable signed PUT may still recreate. Rows are deleted only
-- after that external cleanup is confirmed. Completed rows are ordinary exact
-- retry evidence until product erasure removes them.
create table if not exists public.shelf_chunk_rewrites (
  user_id uuid not null,
  operation_id uuid not null,
  chunk_id text not null check (chunk_id ~ '^[0-9a-f]{64}$'),
  object_key text not null unique,
  declared_sealed_bytes bigint not null check (declared_sealed_bytes between 43 and 262186),
  state text not null check (state in ('signing', 'completed', 'cancelled')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  last_signed_at timestamptz not null,
  finished_at timestamptz,
  lease_token uuid,
  lease_expires_at timestamptz,
  primary key (user_id, operation_id),
  check (object_key = 'owner/' || user_id::text || '/chunks/' || chunk_id || '/rewrite/' || operation_id::text),
  check (expires_at > created_at),
  check ((state = 'signing') = (finished_at is null)),
  check ((lease_token is null) = (lease_expires_at is null))
);
create unique index if not exists shelf_chunk_rewrites_one_signing_idx
  on public.shelf_chunk_rewrites (user_id, chunk_id) where state = 'signing';
create index if not exists shelf_chunk_rewrites_cleanup_idx
  on public.shelf_chunk_rewrites (user_id, state, last_signed_at);
alter table public.shelf_chunk_rewrites enable row level security;
drop policy if exists shelf_chunk_rewrites_select on public.shelf_chunk_rewrites;
create policy shelf_chunk_rewrites_select on public.shelf_chunk_rewrites
  for select to authenticated using ((select auth.uid()) = user_id);

-- The first object key remains canonical. Rewrite completions may use only
-- the exact rewrite-specific key for the same owner/chunk/operation.
alter table public.shelf_chunks drop constraint if exists shelf_chunks_object_key_check;
alter table public.shelf_chunks drop constraint if exists shelf_chunks_check;
alter table public.shelf_chunks add constraint shelf_chunks_object_key_check
  check (
    object_key = 'owner/' || user_id::text || '/chunks/' || chunk_id
    or object_key ~ ('^owner/' || user_id::text || '/chunks/' || chunk_id ||
      '/rewrite/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
  );

-- Usage accounting already handles negative size deltas. Reassert the trigger
-- here because object keys are no longer universally immutable: only a signing
-- rewrite row for exactly the new key permits the completion function's guarded
-- object-key update. Direct service writes cannot accidentally rewrite keys.
create or replace function public.shelf_chunk_usage_delta() returns trigger
language plpgsql set search_path = pg_catalog, public as $$
declare
  delta bigint := 0;
  owner uuid;
  allowance bigint;
  total bigint;
begin
  if tg_op = 'UPDATE' and (
    new.user_id <> old.user_id or
    new.chunk_id <> old.chunk_id
  ) then
    raise exception 'chunk_identity_immutable';
  end if;
  if tg_op = 'UPDATE' and new.object_key <> old.object_key then
    if pg_catalog.current_setting('shelf.rewrite_object_key', true) is distinct from 'on'
       or not exists (
         select 1 from public.shelf_chunk_rewrites rewrite
         where rewrite.user_id = new.user_id
           and rewrite.chunk_id = new.chunk_id
           and rewrite.object_key = new.object_key
           and rewrite.state = 'signing'
       ) then
      raise exception 'chunk_identity_immutable';
    end if;
  end if;
  if tg_op = 'INSERT' then
    delta := new.sealed_bytes;
    owner := new.user_id;
  elsif tg_op = 'UPDATE' then
    delta := new.sealed_bytes - old.sealed_bytes;
    owner := new.user_id;
  elsif tg_op = 'DELETE' then
    delta := -old.sealed_bytes;
    owner := old.user_id;
  end if;
  if owner is not null and delta <> 0 then
    if delta > 0 then
      insert into public.shelf_usage(user_id, stored_bytes) values (owner, 0)
        on conflict (user_id) do nothing;
    end if;
    update public.shelf_usage
      set stored_bytes = stored_bytes + delta, updated_at = now()
      where user_id = owner
      returning stored_bytes into total;
    if delta > 0 then
      select allowance_bytes into allowance
      from public.shelf_accounts where user_id = owner;
      if total > allowance then
        raise exception 'quota_exceeded';
      end if;
    end if;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
revoke execute on function public.shelf_chunk_usage_delta() from public, anon, authenticated;

-- Signing is exact-retry by operation id. Only one signing operation may exist
-- for a chunk, but because every rewrite uses its own object key there is no
-- overwrite race and no need to wait out a prior completed rewrite before the
-- next one. The declared size must be smaller than the currently ledgered size;
-- completion verifies the actual object size before accounting changes.
create or replace function public.shelf_sign_rewrite(
  p_user_id uuid,
  p_operation_id uuid,
  p_chunk_id text,
  p_declared_sealed_bytes bigint
) returns jsonb
language plpgsql set search_path = pg_catalog, public as $$
declare
  chunk record;
  rewrite record;
  active_operation uuid;
  object_key text;
begin
  if p_user_id is null or p_operation_id is null
    or p_chunk_id is null or p_chunk_id !~ '^[0-9a-f]{64}$'
    or p_declared_sealed_bytes is null
    or p_declared_sealed_bytes < 43 or p_declared_sealed_bytes > 262186 then
    raise exception 'invalid_rewrite' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  perform 1 from public.shelf_accounts where user_id = p_user_id for update;
  if not found then raise exception 'account_required' using errcode = 'P0001'; end if;

  select * into chunk from public.shelf_chunks
  where user_id = p_user_id and chunk_id = p_chunk_id for update;
  if not found then raise exception 'chunk_not_found' using errcode = 'P0001'; end if;
  if p_declared_sealed_bytes >= chunk.sealed_bytes then
    raise exception 'invalid_rewrite' using errcode = 'P0001';
  end if;
  if public.shelf_chunk_deletion_pending(p_user_id, p_chunk_id) then
    raise exception 'chunk_deleting' using errcode = 'P0001';
  end if;
  if not exists (
    select 1
    from public.shelf_item_chunks reference
    join public.shelf_items item
      on item.user_id = reference.user_id and item.item_id = reference.item_id
    where reference.user_id = p_user_id and reference.chunk_id = p_chunk_id
      and item.tombstoned_at is null
  ) then
    raise exception 'rewrite_not_referenced' using errcode = 'P0001';
  end if;

  update public.shelf_chunk_rewrites
  set state = 'cancelled', finished_at = now(),
    lease_token = null, lease_expires_at = null
  where user_id = p_user_id and chunk_id = p_chunk_id
    and state = 'signing' and expires_at <= now();

  select * into rewrite from public.shelf_chunk_rewrites
  where user_id = p_user_id and operation_id = p_operation_id for update;
  if found then
    if rewrite.chunk_id <> p_chunk_id
      or rewrite.declared_sealed_bytes <> p_declared_sealed_bytes then
      raise exception 'operation_conflict' using errcode = 'P0001';
    end if;
    if rewrite.state <> 'signing' then
      return jsonb_build_object(
        'state', rewrite.state,
        'objectKey', rewrite.object_key,
        'declaredSealedBytes', rewrite.declared_sealed_bytes,
        'expiresAt', rewrite.expires_at
      );
    end if;
    update public.shelf_chunk_rewrites
    set last_signed_at = now(), lease_token = null, lease_expires_at = null
    where user_id = p_user_id and operation_id = p_operation_id
    returning * into rewrite;
    return jsonb_build_object(
      'state', rewrite.state,
      'objectKey', rewrite.object_key,
      'declaredSealedBytes', rewrite.declared_sealed_bytes,
      'expiresAt', rewrite.expires_at
    );
  end if;

  select operation_id into active_operation from public.shelf_chunk_rewrites
  where user_id = p_user_id and chunk_id = p_chunk_id and state = 'signing';
  if active_operation is not null then
    raise exception 'rewrite_in_progress' using errcode = 'P0001';
  end if;

  object_key := 'owner/' || p_user_id::text || '/chunks/' || p_chunk_id ||
    '/rewrite/' || p_operation_id::text;
  insert into public.shelf_chunk_rewrites(
    user_id, operation_id, chunk_id, object_key, declared_sealed_bytes,
    state, expires_at, last_signed_at
  ) values (
    p_user_id, p_operation_id, p_chunk_id, object_key, p_declared_sealed_bytes,
    'signing', now() + interval '1 hour', now()
  ) returning * into rewrite;
  return jsonb_build_object(
    'state', rewrite.state,
    'objectKey', rewrite.object_key,
    'declaredSealedBytes', rewrite.declared_sealed_bytes,
    'expiresAt', rewrite.expires_at
  );
end $$;
revoke execute on function public.shelf_sign_rewrite(uuid, uuid, text, bigint)
  from public, anon, authenticated;

-- Completion preparation is a read-only exact-operation lookup. The endpoint
-- must still HEAD the object and complete through the database; a signed URL
-- or a successful PUT is never ledger evidence by itself.
create or replace function public.shelf_rewrite_operation(
  p_user_id uuid,
  p_operation_id uuid,
  p_chunk_id text
) returns table(
  state text,
  object_key text,
  declared_sealed_bytes bigint,
  expires_at timestamptz
)
language plpgsql set search_path = pg_catalog, public as $$
declare
  rewrite record;
begin
  if p_user_id is null or p_operation_id is null
    or p_chunk_id is null or p_chunk_id !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_rewrite' using errcode = 'P0001';
  end if;
  select * into rewrite
  from public.shelf_chunk_rewrites row_rewrite
  where row_rewrite.user_id = p_user_id
    and row_rewrite.operation_id = p_operation_id
    and row_rewrite.chunk_id = p_chunk_id;
  if not found then raise exception 'rewrite_not_found' using errcode = 'P0001'; end if;
  return query
  select rewrite.state, rewrite.object_key, rewrite.declared_sealed_bytes, rewrite.expires_at;
end $$;
revoke execute on function public.shelf_rewrite_operation(uuid, uuid, text)
  from public, anon, authenticated;

create or replace function public.shelf_complete_rewrite(
  p_user_id uuid,
  p_operation_id uuid,
  p_chunk_id text,
  p_sealed_bytes bigint
) returns bigint
language plpgsql set search_path = pg_catalog, public as $$
declare
  rewrite record;
  chunk record;
  old_key text;
  signed_at timestamptz;
begin
  if p_user_id is null or p_operation_id is null
    or p_chunk_id is null or p_chunk_id !~ '^[0-9a-f]{64}$'
    or p_sealed_bytes is null or p_sealed_bytes < 43 or p_sealed_bytes > 262186 then
    raise exception 'invalid_rewrite' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));

  select * into rewrite from public.shelf_chunk_rewrites
  where user_id = p_user_id and operation_id = p_operation_id for update;
  if not found then raise exception 'rewrite_not_found' using errcode = 'P0001'; end if;
  if rewrite.chunk_id <> p_chunk_id then
    raise exception 'operation_conflict' using errcode = 'P0001';
  end if;
  if rewrite.state = 'completed' then
    if p_sealed_bytes <> rewrite.declared_sealed_bytes then
      raise exception 'operation_conflict' using errcode = 'P0001';
    end if;
    return rewrite.declared_sealed_bytes;
  end if;
  if rewrite.state <> 'signing' then
    raise exception 'rewrite_cancelled' using errcode = 'P0001';
  end if;
  -- PostgreSQL exception rollback cannot persist a cancellation in the same
  -- call that reports a refusal. The endpoint cancels explicitly after HEAD
  -- evidence; expiry is cancelled by signing/cleanup paths before reuse.
  if rewrite.expires_at <= now() then
    raise exception 'rewrite_expired' using errcode = 'P0001';
  end if;
  if rewrite.declared_sealed_bytes <> p_sealed_bytes then
    raise exception 'rewrite_size_conflict' using errcode = 'P0001';
  end if;
  if public.shelf_chunk_deletion_pending(p_user_id, p_chunk_id) then
    raise exception 'chunk_deleting' using errcode = 'P0001';
  end if;

  select * into chunk from public.shelf_chunks
  where user_id = p_user_id and chunk_id = p_chunk_id for update;
  if not found then raise exception 'chunk_not_found' using errcode = 'P0001'; end if;
  old_key := chunk.object_key;

  select max(signed.signed_at) into signed_at
  from (
    select max(manifest.last_signed_at) as signed_at
    from public.shelf_manifest_chunks manifest
    where manifest.user_id = p_user_id and manifest.chunk_id = p_chunk_id
    union all
    select max(previous.last_signed_at) as signed_at
    from public.shelf_chunk_rewrites previous
    where previous.user_id = p_user_id and previous.chunk_id = p_chunk_id
      and previous.object_key = old_key
  ) signed;

  perform pg_catalog.set_config('shelf.completing_rewrite', 'on', true);
  insert into public.shelf_object_deletions(user_id, chunk_id, object_key, not_before, delete_ledger)
  values (
    p_user_id, p_chunk_id, old_key,
    greatest(now(), coalesce(signed_at + interval '16 minutes', now())),
    false
  );

  perform pg_catalog.set_config('shelf.rewrite_object_key', 'on', true);
  update public.shelf_chunks
  set object_key = rewrite.object_key, sealed_bytes = p_sealed_bytes
  where user_id = p_user_id and chunk_id = p_chunk_id;

  update public.shelf_chunk_rewrites
  set state = 'completed', finished_at = now(),
    lease_token = null, lease_expires_at = null
  where user_id = p_user_id and operation_id = p_operation_id;
  return p_sealed_bytes;
end $$;
revoke execute on function public.shelf_complete_rewrite(uuid, uuid, text, bigint)
  from public, anon, authenticated;

create or replace function public.shelf_cancel_rewrite(
  p_user_id uuid,
  p_operation_id uuid,
  p_chunk_id text
) returns void
language plpgsql set search_path = pg_catalog, public as $$
declare
  rewrite record;
begin
  if p_user_id is null or p_operation_id is null
    or p_chunk_id is null or p_chunk_id !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_rewrite' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into rewrite from public.shelf_chunk_rewrites
  where user_id = p_user_id and operation_id = p_operation_id for update;
  if not found then raise exception 'rewrite_not_found' using errcode = 'P0001'; end if;
  if rewrite.chunk_id <> p_chunk_id then
    raise exception 'operation_conflict' using errcode = 'P0001';
  end if;
  if rewrite.state = 'completed' then
    raise exception 'operation_conflict' using errcode = 'P0001';
  end if;
  if rewrite.state = 'signing' then
    update public.shelf_chunk_rewrites
    set state = 'cancelled', finished_at = now(),
      lease_token = null, lease_expires_at = null
    where user_id = p_user_id and operation_id = p_operation_id;
  end if;
end $$;
revoke execute on function public.shelf_cancel_rewrite(uuid, uuid, text)
  from public, anon, authenticated;

-- Any deletion of the current object makes an active rewrite pointless. This
-- trigger covers item deletion, expired upload cleanup and erasure uniformly.
-- The rewrite-specific object is not deleted here because a signed PUT may
-- still be usable; the cancelled row remains until the sweep reaches its
-- 16-minute drain boundary and confirms DELETE/404.
create or replace function public.shelf_cancel_rewrite_on_deletion() returns trigger
language plpgsql set search_path = pg_catalog, public as $$
begin
  if new.delete_ledger
    and pg_catalog.current_setting('shelf.completing_rewrite', true) is distinct from 'on' then
    update public.shelf_chunk_rewrites
    set state = 'cancelled', finished_at = now(),
      lease_token = null, lease_expires_at = null
    where user_id = new.user_id and chunk_id = new.chunk_id and state = 'signing';
  end if;
  return new;
end $$;
revoke execute on function public.shelf_cancel_rewrite_on_deletion() from public, anon, authenticated;
drop trigger if exists shelf_object_deletions_cancel_rewrite on public.shelf_object_deletions;
create trigger shelf_object_deletions_cancel_rewrite
  after insert on public.shelf_object_deletions
  for each row execute function public.shelf_cancel_rewrite_on_deletion();

create or replace function public.shelf_object_deletion_users(
  p_after_user uuid,
  p_limit integer
) returns table(user_id uuid, has_more boolean)
language plpgsql set search_path = pg_catalog, public as $$
begin
  if p_limit is null or p_limit < 1 or p_limit > 64 then
    raise exception 'invalid_lifecycle' using errcode = 'P0001';
  end if;
  return query
  with work_users as (
    select d.user_id from public.shelf_object_deletions d
    union
    select r.user_id from public.shelf_chunk_rewrites r
    where r.state in ('signing', 'cancelled')
  ), candidates as (
    select distinct work_users.user_id
    from work_users
    where p_after_user is null or work_users.user_id > p_after_user
    order by work_users.user_id
    limit p_limit + 1
  ), numbered as (
    select candidates.user_id,
      row_number() over (order by candidates.user_id) as row_index,
      count(*) over () as candidate_count
    from candidates
  )
  select numbered.user_id, numbered.candidate_count > p_limit
  from numbered
  where numbered.row_index <= p_limit
  order by numbered.user_id;
end $$;
revoke execute on function public.shelf_object_deletion_users(uuid, integer) from public, anon, authenticated;

create or replace function public.shelf_claim_rewrite_cleanups(
  p_user_id uuid,
  p_lease_token uuid,
  p_limit integer,
  p_lease_seconds integer
) returns table(operation_id uuid, chunk_id text, object_key text)
language plpgsql set search_path = pg_catalog, public as $$
begin
  if p_user_id is null or p_lease_token is null
    or p_limit < 1 or p_limit > 64 or p_lease_seconds < 60 or p_lease_seconds > 900 then
    raise exception 'invalid_deletion_claim' using errcode = 'P0001';
  end if;
  update public.shelf_chunk_rewrites
  set state = 'cancelled', finished_at = now(),
    lease_token = null, lease_expires_at = null
  where user_id = p_user_id and state = 'signing' and expires_at <= now();

  return query
  with candidates as (
    select rewrite.user_id, rewrite.operation_id
    from public.shelf_chunk_rewrites rewrite
    where rewrite.user_id = p_user_id
      and rewrite.state = 'cancelled'
      and rewrite.last_signed_at + interval '16 minutes' <= now()
      and (rewrite.lease_expires_at is null
        or rewrite.lease_expires_at <= now()
        or rewrite.lease_token = p_lease_token)
    order by rewrite.finished_at, rewrite.operation_id
    limit p_limit
    for update skip locked
  ), updated as (
    update public.shelf_chunk_rewrites rewrite
    set lease_token = p_lease_token,
      lease_expires_at = now() + make_interval(secs => p_lease_seconds)
    from candidates
    where rewrite.user_id = candidates.user_id and rewrite.operation_id = candidates.operation_id
    returning rewrite.operation_id, rewrite.chunk_id, rewrite.object_key
  )
  select updated.operation_id, updated.chunk_id, updated.object_key from updated;
end $$;
revoke execute on function public.shelf_claim_rewrite_cleanups(uuid, uuid, integer, integer)
  from public, anon, authenticated;

create or replace function public.shelf_finish_rewrite_cleanup(
  p_user_id uuid,
  p_operation_id uuid,
  p_lease_token uuid
) returns void
language plpgsql set search_path = pg_catalog, public as $$
declare
  rewrite record;
begin
  select * into rewrite from public.shelf_chunk_rewrites
  where user_id = p_user_id and operation_id = p_operation_id for update;
  if not found then
    -- DELETE/404 already happened before a lost response; the missing row is
    -- this exact retry's completed state.
    return;
  end if;
  if rewrite.state <> 'cancelled' or rewrite.lease_token is distinct from p_lease_token then
    raise exception 'cleanup_lease_conflict' using errcode = 'P0001';
  end if;
  delete from public.shelf_chunk_rewrites
  where user_id = p_user_id and operation_id = p_operation_id;
end $$;
revoke execute on function public.shelf_finish_rewrite_cleanup(uuid, uuid, uuid)
  from public, anon, authenticated;

create or replace function public.shelf_pending_rewrite_cleanups(
  p_user_id uuid
) returns bigint
language plpgsql set search_path = pg_catalog, public as $$
begin
  return (
    select count(*) from public.shelf_chunk_rewrites
    where user_id = p_user_id and state in ('signing', 'cancelled')
  );
end $$;
revoke execute on function public.shelf_pending_rewrite_cleanups(uuid)
  from public, anon, authenticated;

-- Conservative signing evidence for deletion drainage. Using the latest
-- signature for the logical chunk, rather than trying to prove which object key
-- a client retry may target, can delay cleanup but cannot delete underneath a
-- non-revocable PUT.
create or replace function public.shelf_latest_chunk_sign(
  p_user_id uuid,
  p_chunk_id text
) returns timestamptz
language plpgsql set search_path = pg_catalog, public as $$
declare
  latest timestamptz;
begin
  select max(signed.signed_at) into latest
  from (
    select max(manifest.last_signed_at) as signed_at
    from public.shelf_manifest_chunks manifest
    where manifest.user_id = p_user_id and manifest.chunk_id = p_chunk_id
    union all
    select max(rewrite.last_signed_at) as signed_at
    from public.shelf_chunk_rewrites rewrite
    where rewrite.user_id = p_user_id and rewrite.chunk_id = p_chunk_id
  ) signed;
  return latest;
end $$;
revoke execute on function public.shelf_latest_chunk_sign(uuid, text) from public, anon, authenticated;

create or replace function public.shelf_chunk_deletion_pending(
  p_user_id uuid,
  p_chunk_id text
) returns boolean
language plpgsql set search_path = pg_catalog, public as $$
begin
  if p_user_id is null or p_chunk_id is null or p_chunk_id !~ '^[0-9a-f]{64}$' then
    return true;
  end if;
  -- A superseded rewrite object does not make the current object unavailable.
  -- When the ledger row is already gone, any remaining row for the chunk is
  -- deletion evidence and stays pending.
  return exists (
    select 1
    from public.shelf_object_deletions deletion
    left join public.shelf_chunks chunk
      on chunk.user_id = deletion.user_id and chunk.chunk_id = deletion.chunk_id
    where deletion.user_id = p_user_id and deletion.chunk_id = p_chunk_id
      and (chunk.object_key is null or deletion.object_key = chunk.object_key)
  );
end $$;
revoke execute on function public.shelf_chunk_deletion_pending(uuid, text) from public, anon, authenticated;

create or replace function public.shelf_claim_object_deletions(
  p_user_id uuid,
  p_lease_token uuid,
  p_limit integer,
  p_lease_seconds integer
) returns table(chunk_id text, object_key text)
language plpgsql set search_path = pg_catalog, public as $$
begin
  if p_limit < 1 or p_limit > 64 or p_lease_seconds < 60 or p_lease_seconds > 900 then
    raise exception 'invalid_deletion_claim' using errcode = 'P0001';
  end if;
  return query
  with candidates as (
    select d.user_id, d.chunk_id, d.object_key
    from public.shelf_object_deletions d
    where d.user_id = p_user_id
      and d.not_before <= now()
      and (d.lease_expires_at is null or d.lease_expires_at <= now() or d.lease_token = p_lease_token)
    order by d.requested_at, d.chunk_id, d.object_key
    limit p_limit
    for update skip locked
  ), updated as (
    update public.shelf_object_deletions d
    set lease_token = p_lease_token,
      lease_expires_at = now() + make_interval(secs => p_lease_seconds)
    from candidates
    where d.user_id = candidates.user_id and d.object_key = candidates.object_key
    returning d.chunk_id, d.object_key
  )
  select updated.chunk_id, updated.object_key from updated;
end $$;
revoke execute on function public.shelf_claim_object_deletions(uuid, uuid, integer, integer) from public, anon, authenticated;

drop function if exists public.shelf_finish_object_deletion(uuid, text, uuid);
create or replace function public.shelf_finish_object_deletion(
  p_user_id uuid,
  p_chunk_id text,
  p_object_key text,
  p_lease_token uuid
) returns void
language plpgsql set search_path = pg_catalog, public as $$
declare
  deletion record;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into deletion from public.shelf_object_deletions
  where user_id = p_user_id and object_key = p_object_key for update;
  if not found then
    -- The object operation already happened before a lost response. A missing
    -- row is the exact retry's completed state; object keys are unique and the
    -- endpoint only reaches this boundary after DELETE/404.
    return;
  end if;
  if deletion.chunk_id <> p_chunk_id or deletion.lease_token is distinct from p_lease_token then
    raise exception 'deletion_lease_mismatch' using errcode = 'P0001';
  end if;
  if deletion.delete_ledger and exists (
    select 1 from public.shelf_item_chunks
    where user_id = p_user_id and chunk_id = p_chunk_id
  ) then
    raise exception 'chunk_referenced' using errcode = 'P0001';
  end if;
  delete from public.shelf_object_deletions
  where user_id = p_user_id and object_key = p_object_key;
  if deletion.delete_ledger then
    delete from public.shelf_chunks
    where user_id = p_user_id and chunk_id = p_chunk_id;
  end if;
end $$;
revoke execute on function public.shelf_finish_object_deletion(uuid, text, text, uuid) from public, anon, authenticated;

create or replace function public.shelf_add_manifest_chunks(
  p_user_id uuid,
  p_manifest_id uuid,
  p_chunks jsonb
) returns integer
language plpgsql set search_path = pg_catalog, public as $$
declare
  manifest record;
  chunk_count integer;
  distinct_count integer;
  bad_count integer;
  total_count integer;
  conflicting integer;
  uploading integer;
  deleting integer;
  inserted integer;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into manifest from public.shelf_manifests
  where user_id = p_user_id and manifest_id = p_manifest_id for update;
  if not found then raise exception 'manifest_not_found' using errcode = 'P0001'; end if;
  if manifest.state = 'committed' then raise exception 'manifest_not_open' using errcode = 'P0001'; end if;
  if manifest.state <> 'open' or manifest.expires_at <= now() then
    raise exception 'manifest_expired' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_chunks) <> 'array' then
    raise exception 'invalid_chunk_batch' using errcode = 'P0001';
  end if;
  select count(*), count(distinct value->>'chunkId'),
    count(*) filter (where
      coalesce(value->>'chunkId', '') !~ '^[0-9a-f]{64}$'
      or case
        when coalesce(value->>'sealedBytes', '') !~ '^[0-9]+$' then true
        when (value->>'sealedBytes')::bigint < 43 then true
        when (value->>'sealedBytes')::bigint > 262186 then true
        else false
      end
    )
    into chunk_count, distinct_count, bad_count
  from jsonb_array_elements(p_chunks);
  if chunk_count < 1 or chunk_count > 512 or distinct_count <> chunk_count or bad_count <> 0 then
    raise exception 'invalid_chunk_batch' using errcode = 'P0001';
  end if;
  select count(*) into conflicting
  from jsonb_array_elements(p_chunks) input
  join public.shelf_manifest_chunks existing on
    existing.user_id = p_user_id
    and existing.manifest_id = p_manifest_id
    and existing.chunk_id = input.value->>'chunkId'
    and existing.sealed_bytes <> (input.value->>'sealedBytes')::bigint;
  if conflicting <> 0 then raise exception 'operation_conflict' using errcode = 'P0001'; end if;
  -- Canonical first-upload objects can be concurrently overwritten only when
  -- every signer is writing the same sealed byte length. Compression bits may
  -- differ for the same plaintext chunk id, but a different-length generation
  -- would make ledger size accounting uncertain if it overwrote the object
  -- after another upload completed. Cross-generation dedupe becomes safe only
  -- after the first completion creates the ledger row.
  select count(*) into uploading
  from jsonb_array_elements(p_chunks) input
  join public.shelf_manifest_chunks other_expected
    on other_expected.user_id = p_user_id
   and other_expected.chunk_id = input.value->>'chunkId'
   and other_expected.manifest_id <> p_manifest_id
   and other_expected.sealed_bytes <> (input.value->>'sealedBytes')::bigint
  join public.shelf_manifests other_upload
    on other_upload.user_id = other_expected.user_id
   and other_upload.manifest_id = other_expected.manifest_id
   and other_upload.state = 'open';
  if uploading <> 0 then raise exception 'chunk_upload_in_progress' using errcode = 'P0001'; end if;
  select count(*) into deleting
  from jsonb_array_elements(p_chunks) input
  where public.shelf_chunk_deletion_pending(p_user_id, input.value->>'chunkId');
  if deleting <> 0 then raise exception 'chunk_deleting' using errcode = 'P0001'; end if;
  select count(*) into total_count from public.shelf_manifest_chunks
  where user_id = p_user_id and manifest_id = p_manifest_id;
  if total_count + chunk_count - (
    select count(*)
    from jsonb_array_elements(p_chunks) input
    join public.shelf_manifest_chunks existing on
      existing.user_id = p_user_id
      and existing.manifest_id = p_manifest_id
      and existing.chunk_id = input.value->>'chunkId'
  ) > manifest.expected_chunks then
    raise exception 'manifest_overflow' using errcode = 'P0001';
  end if;
  insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes)
  select p_user_id, p_manifest_id, value->>'chunkId', (value->>'sealedBytes')::bigint
  from jsonb_array_elements(p_chunks)
  on conflict (user_id, manifest_id, chunk_id) do nothing;
  get diagnostics inserted = row_count;
  return inserted;
end $$;
revoke execute on function public.shelf_add_manifest_chunks(uuid, uuid, jsonb) from public, anon, authenticated;

-- A chunk id identifies the same plaintext independent of the compression
-- generation sealing it. Once recompaction exists, an already-ledgered chunk is
-- therefore a successful deduplication even when the device's sealed copy has a
-- different byte length; the server never overwrites the existing object.
create or replace function public.shelf_complete_chunk(
  p_user_id uuid,
  p_manifest_id uuid,
  p_chunk_id text,
  p_sealed_bytes bigint
) returns void
language plpgsql set search_path = pg_catalog, public as $$
declare
  manifest record;
  expected bigint;
  existing record;
  key text;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into manifest from public.shelf_manifests
  where user_id = p_user_id and manifest_id = p_manifest_id for update;
  if not found then raise exception 'manifest_not_found' using errcode = 'P0001'; end if;
  if manifest.state = 'aborted' then raise exception 'manifest_not_open' using errcode = 'P0001'; end if;
  select sealed_bytes into expected from public.shelf_manifest_chunks
  where user_id = p_user_id and manifest_id = p_manifest_id and chunk_id = p_chunk_id;
  if expected is null then raise exception 'unexpected_chunk' using errcode = 'P0001'; end if;
  if public.shelf_chunk_deletion_pending(p_user_id, p_chunk_id) then
    raise exception 'chunk_deleting' using errcode = 'P0001';
  end if;
  key := 'owner/' || p_user_id::text || '/chunks/' || p_chunk_id;
  select * into existing from public.shelf_chunks
  where user_id = p_user_id and chunk_id = p_chunk_id;
  if found then
    -- A first-upload canonical object can already be obsolete when the ledger
    -- points at a rewrite generation. Completion evidence means this manifest
    -- no longer needs that duplicate, so queue object-only cleanup while the
    -- non-revocable signed-PUT drain is observed.
    if existing.object_key <> key then
      insert into public.shelf_object_deletions(user_id, chunk_id, object_key, not_before, delete_ledger)
      values (
        p_user_id, p_chunk_id, key,
        greatest(now(), coalesce(public.shelf_latest_chunk_sign(p_user_id, p_chunk_id) + interval '16 minutes', now())),
        false
      )
      on conflict (user_id, object_key) do update set
        delete_ledger = public.shelf_object_deletions.delete_ledger or excluded.delete_ledger,
        not_before = greatest(public.shelf_object_deletions.not_before, excluded.not_before),
        lease_token = null,
        lease_expires_at = null;
    end if;
    return;
  end if;
  if expected <> p_sealed_bytes then raise exception 'upload_incomplete' using errcode = 'P0001'; end if;
  if manifest.state = 'committed' then
    raise exception 'manifest_not_open' using errcode = 'P0001';
  end if;
  if manifest.state <> 'open' or manifest.expires_at <= now() then
    raise exception 'manifest_expired' using errcode = 'P0001';
  end if;
  insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes)
  values (p_user_id, p_chunk_id, key, p_sealed_bytes)
  on conflict (user_id, chunk_id) do nothing;
  perform 1 from public.shelf_chunks
  where user_id = p_user_id and chunk_id = p_chunk_id;
  if not found then raise exception 'chunk_ledger_uncertain' using errcode = 'P0001'; end if;
end $$;
revoke execute on function public.shelf_complete_chunk(uuid, uuid, text, bigint) from public, anon, authenticated;

create or replace function public.shelf_commit_manifest(
  p_user_id uuid,
  p_manifest_id uuid
) returns void
language plpgsql set search_path = pg_catalog, public as $$
declare
  manifest record;
  missing integer;
  byte_total bigint;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into manifest from public.shelf_manifests
  where user_id = p_user_id and manifest_id = p_manifest_id for update;
  if not found then raise exception 'manifest_not_found' using errcode = 'P0001'; end if;
  if manifest.state = 'committed' then return; end if;
  if manifest.state = 'aborted' then raise exception 'manifest_not_open' using errcode = 'P0001'; end if;
  if manifest.state <> 'open' or manifest.expires_at <= now() then
    raise exception 'manifest_expired' using errcode = 'P0001';
  end if;
  select count(*) into missing
  from public.shelf_manifest_chunks mc
  left join public.shelf_chunks c on
    c.user_id = mc.user_id and c.chunk_id = mc.chunk_id
  where mc.user_id = p_user_id and mc.manifest_id = p_manifest_id
    and c.chunk_id is null;
  select coalesce(sum(sealed_bytes), 0) into byte_total
  from public.shelf_manifest_chunks
  where user_id = p_user_id and manifest_id = p_manifest_id;
  if missing <> 0 or byte_total <> manifest.total_sealed_bytes or (
    select count(*) from public.shelf_manifest_chunks
    where user_id = p_user_id and manifest_id = p_manifest_id
  ) <> manifest.expected_chunks then
    raise exception 'upload_incomplete' using errcode = 'P0001';
  end if;
  -- Chunks deduplicated into rewrite generations can still have obsolete
  -- canonical first-upload objects from concurrent or interrupted uploads.
  -- Commit is the final point at which this manifest no longer needs those
  -- duplicates, so queue object-only cleanup with signed-URL drainage.
  insert into public.shelf_object_deletions(user_id, chunk_id, object_key, not_before, delete_ledger)
  select mc.user_id, mc.chunk_id,
    'owner/' || mc.user_id::text || '/chunks/' || mc.chunk_id,
    greatest(now(), coalesce(public.shelf_latest_chunk_sign(mc.user_id, mc.chunk_id) + interval '16 minutes', now())),
    false
  from public.shelf_manifest_chunks mc
  join public.shelf_chunks ledger
    on ledger.user_id = mc.user_id and ledger.chunk_id = mc.chunk_id
  where mc.user_id = p_user_id and mc.manifest_id = p_manifest_id
    and ledger.object_key <> 'owner/' || mc.user_id::text || '/chunks/' || mc.chunk_id
  on conflict (user_id, object_key) do update set
    delete_ledger = public.shelf_object_deletions.delete_ledger or excluded.delete_ledger,
    not_before = greatest(public.shelf_object_deletions.not_before, excluded.not_before),
    lease_token = null,
    lease_expires_at = null;

  update public.shelf_manifests
  set state = 'committed', committed_at = now()
  where user_id = p_user_id and manifest_id = p_manifest_id;
end $$;
revoke execute on function public.shelf_commit_manifest(uuid, uuid) from public, anon, authenticated;

create or replace function public.shelf_mark_chunk_sign(
  p_user_id uuid,
  p_manifest_id uuid,
  p_chunk_id text
) returns bigint
language plpgsql set search_path = pg_catalog, public as $$
declare
  manifest record;
  declared bigint;
begin
  if p_chunk_id is null or p_chunk_id !~ '^[0-9a-f]{64}$' then
    raise exception 'unexpected_chunk' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into manifest from public.shelf_manifests
  where user_id = p_user_id and manifest_id = p_manifest_id for update;
  if not found then raise exception 'manifest_not_found' using errcode = 'P0001'; end if;
  if manifest.state <> 'open' then raise exception 'manifest_not_open' using errcode = 'P0001'; end if;
  if manifest.expires_at <= now() then
    raise exception 'manifest_expired' using errcode = 'P0001';
  end if;
  select sealed_bytes into declared from public.shelf_manifest_chunks
  where user_id = p_user_id and manifest_id = p_manifest_id and chunk_id = p_chunk_id
  for update;
  if declared is null then raise exception 'unexpected_chunk' using errcode = 'P0001'; end if;
  if public.shelf_chunk_deletion_pending(p_user_id, p_chunk_id) then
    raise exception 'chunk_deleting' using errcode = 'P0001';
  end if;
  update public.shelf_manifest_chunks
  set last_signed_at = now()
  where user_id = p_user_id and manifest_id = p_manifest_id and chunk_id = p_chunk_id;
  return declared;
end $$;
revoke execute on function public.shelf_mark_chunk_sign(uuid, uuid, text) from public, anon, authenticated;

create or replace function public.shelf_prepare_item_chunk_deletion(
  p_user_id uuid,
  p_item_id uuid
) returns integer
language plpgsql set search_path = pg_catalog, public as $$
declare
  item_tombstoned timestamptz;
  prepared integer;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select tombstoned_at into item_tombstoned from public.shelf_items
  where user_id = p_user_id and item_id = p_item_id;
  if not found then raise exception 'item_not_found' using errcode = 'P0001'; end if;
  if item_tombstoned is null then raise exception 'item_not_tombstoned' using errcode = 'P0001'; end if;
  insert into public.shelf_object_deletions(user_id, chunk_id, object_key, not_before, delete_ledger)
  with item_chunks as (
    select distinct c.user_id, c.chunk_id, c.object_key,
      'owner/' || c.user_id::text || '/chunks/' || c.chunk_id as canonical_key,
      exists (
        select 1 from public.shelf_item_chunks other
        where other.user_id = ic.user_id and other.chunk_id = ic.chunk_id
          and other.item_id <> ic.item_id
      ) as referenced_elsewhere,
      exists (
        select 1
        from public.shelf_manifest_chunks expected
        join public.shelf_manifests upload
          on upload.user_id = expected.user_id
         and upload.manifest_id = expected.manifest_id
        where expected.user_id = ic.user_id
          and expected.chunk_id = ic.chunk_id
          and upload.state = 'open'
      ) as open_upload
    from public.shelf_item_chunks ic
    join public.shelf_chunks c on c.user_id = ic.user_id and c.chunk_id = ic.chunk_id
    where ic.user_id = p_user_id and ic.item_id = p_item_id
  ), deletion_rows as (
    -- Only the current generation may carry logical ledger deletion, and only
    -- when no other item or open upload still depends on the chunk.
    select user_id, chunk_id, object_key, true as delete_ledger
    from item_chunks
    where not referenced_elsewhere and not open_upload
    union all
    -- A canonical first-upload object can be an orphaned duplicate when the
    -- ledger already points at a rewrite generation. It is object cleanup only:
    -- deleting it must never remove the live ledger.
    select user_id, chunk_id, canonical_key, false
    from item_chunks
    where canonical_key <> object_key
  )
  select rows.user_id, rows.chunk_id, rows.object_key,
    greatest(now(), coalesce(public.shelf_latest_chunk_sign(rows.user_id, rows.chunk_id) + interval '16 minutes', now())),
    rows.delete_ledger
  from deletion_rows rows
  on conflict (user_id, object_key) do update set
    delete_ledger = public.shelf_object_deletions.delete_ledger or excluded.delete_ledger,
    not_before = greatest(public.shelf_object_deletions.not_before, excluded.not_before),
    lease_token = null,
    lease_expires_at = null;
  get diagnostics prepared = row_count;
  delete from public.shelf_item_chunks
  where user_id = p_user_id and item_id = p_item_id;
  return prepared;
end $$;
revoke execute on function public.shelf_prepare_item_chunk_deletion(uuid, uuid) from public, anon, authenticated;

create or replace function public.shelf_prepare_expired_upload(
  p_user_id uuid,
  p_manifest_id uuid
) returns integer
language plpgsql set search_path = pg_catalog, public as $$
declare
  manifest record;
  prepared integer;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into manifest from public.shelf_manifests
  where user_id = p_user_id and manifest_id = p_manifest_id for update;
  if not found then raise exception 'invalid_lifecycle' using errcode = 'P0001'; end if;
  if manifest.state <> 'open' then return 0; end if;
  if manifest.expires_at > now() then
    raise exception 'invalid_lifecycle' using errcode = 'P0001';
  end if;
  update public.shelf_manifests
  set state = 'aborted', aborted_at = now()
  where user_id = p_user_id and manifest_id = p_manifest_id;

  -- Queue the deterministic object key even when no ledger row exists: a PUT
  -- may have landed while its completion response was lost. A ledgered chunk
  -- uses its current object key, which may already be rewrite-specific.
  insert into public.shelf_object_deletions(user_id, chunk_id, object_key, not_before, delete_ledger)
  with expected_chunks as (
    select distinct expected.chunk_id,
      ledger.object_key,
      'owner/' || p_user_id::text || '/chunks/' || expected.chunk_id as canonical_key,
      exists (
        select 1 from public.shelf_item_chunks referenced
        where referenced.user_id = p_user_id
          and referenced.chunk_id = expected.chunk_id
      ) as referenced,
      exists (
        select 1
        from public.shelf_manifest_chunks other_expected
        join public.shelf_manifests other_upload
          on other_upload.user_id = other_expected.user_id
         and other_upload.manifest_id = other_expected.manifest_id
        where other_expected.user_id = p_user_id
          and other_expected.chunk_id = expected.chunk_id
          and other_expected.manifest_id <> p_manifest_id
          and other_upload.state = 'open'
      ) as other_open
    from public.shelf_manifest_chunks expected
    left join public.shelf_chunks ledger
      on ledger.user_id = p_user_id and ledger.chunk_id = expected.chunk_id
    where expected.user_id = p_user_id
      and expected.manifest_id = p_manifest_id
  ), deletion_rows as (
    -- An unreferenced expired upload may remove the current logical object (or
    -- its deterministic never-completed first-upload key).
    select chunk_id, coalesce(object_key, canonical_key) as object_key, true as delete_ledger
    from expected_chunks
    where not referenced and not other_open
    union all
    -- A canonical upload object is orphaned once the ledger points at a
    -- rewrite generation, even when that rewritten chunk remains live. Clean it
    -- without treating object cleanup as logical chunk deletion.
    select chunk_id, canonical_key, false
    from expected_chunks
    where object_key is not null and object_key <> canonical_key
  )
  select p_user_id, rows.chunk_id, rows.object_key,
    greatest(now(), coalesce(public.shelf_latest_chunk_sign(p_user_id, rows.chunk_id) + interval '16 minutes', now())),
    rows.delete_ledger
  from deletion_rows rows
  on conflict (user_id, object_key) do update set
    delete_ledger = public.shelf_object_deletions.delete_ledger or excluded.delete_ledger,
    not_before = greatest(public.shelf_object_deletions.not_before, excluded.not_before),
    lease_token = null,
    lease_expires_at = null;
  get diagnostics prepared = row_count;
  return prepared;
end $$;
revoke execute on function public.shelf_prepare_expired_upload(uuid, uuid) from public, anon, authenticated;

create or replace function public.shelf_begin_account_erasure(
  p_user_id uuid,
  p_operation_id uuid
) returns jsonb
language plpgsql set search_path = pg_catalog, public as $$
declare
  receipt public.shelf_erasure_operations%rowtype;
  chunk_total bigint;
  byte_total bigint;
begin
  if p_user_id is null or p_operation_id is null then
    raise exception 'invalid_erasure' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));

  select * into receipt from public.shelf_erasure_operations
  where user_id = p_user_id;
  if found then
    if receipt.operation_id <> p_operation_id then
      raise exception 'operation_conflict' using errcode = 'P0001';
    end if;
    return public.shelf_erasure_result(receipt);
  end if;

  perform 1 from public.shelf_accounts where user_id = p_user_id for update;
  if not found then raise exception 'account_required' using errcode = 'P0001'; end if;

  select count(*), coalesce(sum(coalesce(c.sealed_bytes, expected.sealed_bytes)), 0)
    into chunk_total, byte_total
  from (
    select chunk_id, sealed_bytes from public.shelf_chunks
    where user_id = p_user_id
  ) c
  full join (
    select chunk_id, max(sealed_bytes) as sealed_bytes
    from public.shelf_manifest_chunks
    where user_id = p_user_id
    group by chunk_id
  ) expected using (chunk_id);

  -- Queue every ledgered object at its current key and every deterministic
  -- uncompleted upload key. Rewrite completion evidence is operational product
  -- metadata: completed rows are erased here, while signing/cancelled rows stay
  -- only until their rewrite-specific object cleanup is confirmed.
  insert into public.shelf_object_deletions(user_id, chunk_id, object_key, not_before, delete_ledger)
  with object_ids as (
    select chunk_id from public.shelf_chunks where user_id = p_user_id
    union
    select chunk_id from public.shelf_manifest_chunks where user_id = p_user_id
  ), keyed_objects as (
    select object_ids.chunk_id,
      ledger.object_key,
      'owner/' || p_user_id::text || '/chunks/' || object_ids.chunk_id as canonical_key
    from object_ids
    left join public.shelf_chunks ledger
      on ledger.user_id = p_user_id and ledger.chunk_id = object_ids.chunk_id
  ), deletion_rows as (
    select chunk_id, coalesce(object_key, canonical_key) as object_key, true as delete_ledger
    from keyed_objects
    union all
    select chunk_id, canonical_key, false
    from keyed_objects
    where object_key is not null and object_key <> canonical_key
  )
  select p_user_id, rows.chunk_id, rows.object_key,
    greatest(now(), coalesce(public.shelf_latest_chunk_sign(p_user_id, rows.chunk_id) + interval '16 minutes', now())),
    rows.delete_ledger
  from deletion_rows rows
  on conflict (user_id, object_key) do update set
    delete_ledger = public.shelf_object_deletions.delete_ledger or excluded.delete_ledger,
    not_before = greatest(public.shelf_object_deletions.not_before, excluded.not_before),
    lease_token = null,
    lease_expires_at = null;

  delete from public.shelf_chunk_rewrites
  where user_id = p_user_id and state = 'completed';

  delete from public.shelf_item_chunks where user_id = p_user_id;
  delete from public.shelf_manifest_chunks where user_id = p_user_id;
  delete from public.shelf_manifests where user_id = p_user_id;
  delete from public.shelf_sync_operations where user_id = p_user_id;
  delete from public.shelf_items where user_id = p_user_id;
  delete from public.shelf_collections where user_id = p_user_id;
  delete from public.shelf_devices where user_id = p_user_id;
  delete from public.shelf_keys where user_id = p_user_id;
  delete from public.shelf_key_operations where user_id = p_user_id;
  delete from public.shelf_rate_windows where user_id = p_user_id;
  delete from public.shelf_chunks where user_id = p_user_id;
  delete from public.shelf_usage where user_id = p_user_id;
  delete from public.shelf_accounts where user_id = p_user_id;

  insert into public.shelf_erasure_operations(
    user_id, operation_id, stage, chunk_count, sealed_bytes
  ) values (
    p_user_id, p_operation_id, 'objects_pending', chunk_total, byte_total
  );
  return jsonb_build_object(
    'stage', 'objects_pending',
    'chunkCount', chunk_total,
    'sealedBytes', byte_total
  );
end $$;
revoke execute on function public.shelf_begin_account_erasure(uuid, uuid) from public, anon, authenticated;

create or replace function public.shelf_finish_account_erasure(
  p_user_id uuid,
  p_operation_id uuid
) returns jsonb
language plpgsql set search_path = pg_catalog, public as $$
declare
  receipt public.shelf_erasure_operations%rowtype;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into receipt from public.shelf_erasure_operations
  where user_id = p_user_id for update;
  if not found then raise exception 'erasure_not_found' using errcode = 'P0001'; end if;
  if receipt.operation_id <> p_operation_id then
    raise exception 'operation_conflict' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.shelf_accounts where user_id = p_user_id) then
    raise exception 'erasure_incomplete' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.shelf_object_deletions where user_id = p_user_id)
     or exists (
       select 1 from public.shelf_chunk_rewrites
       where user_id = p_user_id and state in ('signing', 'cancelled')
     ) then
    if receipt.stage = 'finished' then
      raise exception 'deletion_incomplete' using errcode = 'P0001';
    end if;
    return public.shelf_erasure_result(receipt);
  end if;
  if receipt.stage <> 'finished' then
    update public.shelf_erasure_operations
    set stage = 'finished', updated_at = now()
    where user_id = p_user_id
    returning * into receipt;
  end if;
  return public.shelf_erasure_result(receipt);
end $$;
revoke execute on function public.shelf_finish_account_erasure(uuid, uuid) from public, anon, authenticated;

revoke all on public.shelf_chunk_rewrites from public, anon, authenticated;
grant select on public.shelf_chunk_rewrites to authenticated;
grant select, insert, update, delete on public.shelf_chunk_rewrites to service_role;
grant execute on function public.shelf_chunk_deletion_pending(uuid, text) to service_role;
grant execute on function public.shelf_claim_object_deletions(uuid, uuid, integer, integer) to service_role;
grant execute on function public.shelf_finish_object_deletion(uuid, text, text, uuid) to service_role;
grant execute on function public.shelf_add_manifest_chunks(uuid, uuid, jsonb) to service_role;
grant execute on function public.shelf_complete_chunk(uuid, uuid, text, bigint) to service_role;
grant execute on function public.shelf_commit_manifest(uuid, uuid) to service_role;
grant execute on function public.shelf_mark_chunk_sign(uuid, uuid, text) to service_role;
grant execute on function public.shelf_sign_rewrite(uuid, uuid, text, bigint) to service_role;
grant execute on function public.shelf_rewrite_operation(uuid, uuid, text) to service_role;
grant execute on function public.shelf_cancel_rewrite(uuid, uuid, text) to service_role;
grant execute on function public.shelf_complete_rewrite(uuid, uuid, text, bigint) to service_role;
grant execute on function public.shelf_claim_rewrite_cleanups(uuid, uuid, integer, integer) to service_role;
grant execute on function public.shelf_finish_rewrite_cleanup(uuid, uuid, uuid) to service_role;
grant execute on function public.shelf_pending_rewrite_cleanups(uuid) to service_role;

comment on table public.shelf_chunk_rewrites is
  'Exact-retry ciphertext recompaction operations and cleanup evidence for rewrite-specific object keys.';
comment on function public.shelf_sign_rewrite(uuid, uuid, text, bigint) is
  'Admit or exactly retry one rewrite signing operation; never overwrites the current chunk object.';
comment on function public.shelf_complete_rewrite(uuid, uuid, text, bigint) is
  'Atomically ledger a verified rewrite object and queue the superseded object for delayed deletion.';
