-- Library storage endpoint support: resumable upload batching, distributed
-- rate ceilings and durable object-deletion evidence. Still no project,
-- bucket, deployment or hosted sync is created by this migration.

-- Fixed per-member hourly abuse ceilings. Chunk writes remain constrained by
-- the allowance; these ceilings constrain endpoint churn, not content size.
create table if not exists public.shelf_rate_windows (
  user_id uuid not null references public.shelf_accounts(user_id) on delete cascade,
  action text not null check (action in (
    'open_upload', 'add_chunks', 'sign_upload', 'complete_chunk',
    'commit_upload', 'sign_download', 'delete_item_chunks'
  )),
  window_started_at timestamptz not null default now(),
  request_count integer not null check (request_count >= 0),
  primary key (user_id, action)
);
alter table public.shelf_rate_windows enable row level security;

-- Durable deletion evidence survives the chunk ledger row and, for erasure,
-- can survive the account row. It deliberately has no foreign key to either:
-- a hard foreign key would make erasure impossible before object removal,
-- while removal itself is the uncertain external effect this outbox retries.
create table if not exists public.shelf_object_deletions (
  user_id uuid not null,
  chunk_id text not null check (chunk_id ~ '^[0-9a-f]{64}$'),
  object_key text not null unique,
  requested_at timestamptz not null default now(),
  lease_token uuid,
  lease_expires_at timestamptz,
  primary key (user_id, chunk_id),
  check ((lease_token is null) = (lease_expires_at is null))
);
alter table public.shelf_object_deletions enable row level security;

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

create or replace function public.shelf_open_upload(
  p_user_id uuid,
  p_operation_id uuid,
  p_item_id uuid,
  p_expected_chunks integer,
  p_total_sealed_bytes bigint
) returns uuid
language plpgsql set search_path = pg_catalog, public as $$
declare
  inserted_id uuid;
  existing record;
begin
  if p_expected_chunks < 0 or p_expected_chunks > 1048576
    or p_total_sealed_bytes < 0 or p_total_sealed_bytes > 17223909376
    or p_total_sealed_bytes < p_expected_chunks::bigint * 43
    or p_total_sealed_bytes > p_expected_chunks::bigint * 262186 then
    raise exception 'invalid_manifest' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.shelf_accounts where user_id = p_user_id) then
    raise exception 'account_required' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  insert into public.shelf_manifests(
    user_id, manifest_id, item_id, shelf_format, operation_id,
    expected_chunks, total_sealed_bytes, expires_at
  ) values (
    p_user_id, gen_random_uuid(), p_item_id, 2, p_operation_id,
    p_expected_chunks, p_total_sealed_bytes, now() + interval '24 hours'
  ) on conflict (user_id, operation_id) do nothing
  returning manifest_id into inserted_id;
  if inserted_id is not null then return inserted_id; end if;
  select * into existing from public.shelf_manifests
  where user_id = p_user_id and operation_id = p_operation_id;
  if not found then
    raise exception 'upload_open_uncertain' using errcode = 'P0001';
  end if;
  if existing.item_id is distinct from p_item_id
    or existing.expected_chunks is distinct from p_expected_chunks
    or existing.total_sealed_bytes is distinct from p_total_sealed_bytes then
    raise exception 'operation_conflict' using errcode = 'P0001';
  end if;
  return existing.manifest_id;
end $$;
revoke execute on function public.shelf_open_upload(uuid, uuid, uuid, integer, bigint) from public, anon, authenticated;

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
  existing bigint;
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
  if expected <> p_sealed_bytes then raise exception 'upload_incomplete' using errcode = 'P0001'; end if;
  if exists (select 1 from public.shelf_object_deletions where user_id = p_user_id and chunk_id = p_chunk_id) then
    raise exception 'chunk_deleting' using errcode = 'P0001';
  end if;
  if manifest.state = 'committed' then
    select sealed_bytes into existing from public.shelf_chunks
    where user_id = p_user_id and chunk_id = p_chunk_id;
    if existing = p_sealed_bytes then return; end if;
    raise exception 'manifest_not_open' using errcode = 'P0001';
  end if;
  if manifest.state <> 'open' or manifest.expires_at <= now() then
    raise exception 'manifest_expired' using errcode = 'P0001';
  end if;
  key := 'owner/' || p_user_id::text || '/chunks/' || p_chunk_id;
  insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes)
  values (p_user_id, p_chunk_id, key, p_sealed_bytes)
  on conflict (user_id, chunk_id) do nothing;
  select sealed_bytes into existing from public.shelf_chunks
  where user_id = p_user_id and chunk_id = p_chunk_id;
  if existing is null then raise exception 'chunk_ledger_uncertain' using errcode = 'P0001'; end if;
  if existing <> p_sealed_bytes then raise exception 'chunk_size_conflict' using errcode = 'P0001'; end if;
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
    and (c.chunk_id is null or c.sealed_bytes <> mc.sealed_bytes);
  select coalesce(sum(sealed_bytes), 0) into byte_total
  from public.shelf_manifest_chunks
  where user_id = p_user_id and manifest_id = p_manifest_id;
  if missing <> 0 or byte_total <> manifest.total_sealed_bytes or (
    select count(*) from public.shelf_manifest_chunks
    where user_id = p_user_id and manifest_id = p_manifest_id
  ) <> manifest.expected_chunks then
    raise exception 'upload_incomplete' using errcode = 'P0001';
  end if;
  update public.shelf_manifests
  set state = 'committed', committed_at = now()
  where user_id = p_user_id and manifest_id = p_manifest_id;
end $$;
revoke execute on function public.shelf_commit_manifest(uuid, uuid) from public, anon, authenticated;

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
  insert into public.shelf_object_deletions(user_id, chunk_id, object_key)
  select distinct c.user_id, c.chunk_id, c.object_key
  from public.shelf_item_chunks ic
  join public.shelf_chunks c on c.user_id = ic.user_id and c.chunk_id = ic.chunk_id
  where ic.user_id = p_user_id and ic.item_id = p_item_id
    and not exists (
      select 1 from public.shelf_item_chunks other
      where other.user_id = ic.user_id and other.chunk_id = ic.chunk_id
        and other.item_id <> ic.item_id
    )
  on conflict (user_id, chunk_id) do nothing;
  get diagnostics prepared = row_count;
  delete from public.shelf_item_chunks
  where user_id = p_user_id and item_id = p_item_id;
  return prepared;
end $$;
revoke execute on function public.shelf_prepare_item_chunk_deletion(uuid, uuid) from public, anon, authenticated;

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
    select d.user_id, d.chunk_id
    from public.shelf_object_deletions d
    where d.user_id = p_user_id
      and (d.lease_expires_at is null or d.lease_expires_at <= now() or d.lease_token = p_lease_token)
    order by d.requested_at, d.chunk_id
    limit p_limit
    for update skip locked
  ), updated as (
    update public.shelf_object_deletions d
    set lease_token = p_lease_token,
      lease_expires_at = now() + make_interval(secs => p_lease_seconds)
    from candidates
    where d.user_id = candidates.user_id and d.chunk_id = candidates.chunk_id
    returning d.chunk_id, d.object_key
  )
  select updated.chunk_id, updated.object_key from updated;
end $$;
revoke execute on function public.shelf_claim_object_deletions(uuid, uuid, integer, integer) from public, anon, authenticated;

create or replace function public.shelf_finish_object_deletion(
  p_user_id uuid,
  p_chunk_id text,
  p_lease_token uuid
) returns void
language plpgsql set search_path = pg_catalog, public as $$
declare
  deletion record;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into deletion from public.shelf_object_deletions
  where user_id = p_user_id and chunk_id = p_chunk_id for update;
  if not found then
    if not exists (select 1 from public.shelf_chunks where user_id = p_user_id and chunk_id = p_chunk_id) then
      return;
    end if;
    raise exception 'deletion_lease_mismatch' using errcode = 'P0001';
  end if;
  if deletion.lease_token is distinct from p_lease_token then
    raise exception 'deletion_lease_mismatch' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.shelf_item_chunks where user_id = p_user_id and chunk_id = p_chunk_id) then
    raise exception 'chunk_referenced' using errcode = 'P0001';
  end if;
  delete from public.shelf_object_deletions
  where user_id = p_user_id and chunk_id = p_chunk_id;
  delete from public.shelf_chunks
  where user_id = p_user_id and chunk_id = p_chunk_id;
end $$;
revoke execute on function public.shelf_finish_object_deletion(uuid, text, uuid) from public, anon, authenticated;

revoke all on public.shelf_rate_windows, public.shelf_object_deletions
  from public, anon, authenticated;
grant select, insert, update, delete on public.shelf_rate_windows, public.shelf_object_deletions
  to service_role;
grant execute on function public.shelf_claim_storage_rate(uuid, text) to service_role;
grant execute on function public.shelf_open_upload(uuid, uuid, uuid, integer, bigint) to service_role;
grant execute on function public.shelf_add_manifest_chunks(uuid, uuid, jsonb) to service_role;
grant execute on function public.shelf_complete_chunk(uuid, uuid, text, bigint) to service_role;
grant execute on function public.shelf_commit_manifest(uuid, uuid) to service_role;
grant execute on function public.shelf_prepare_item_chunk_deletion(uuid, uuid) to service_role;
grant execute on function public.shelf_claim_object_deletions(uuid, uuid, integer, integer) to service_role;
grant execute on function public.shelf_finish_object_deletion(uuid, text, uuid) to service_role;

comment on table public.shelf_rate_windows is 'Fixed distributed hourly abuse ceilings for Library storage endpoint actions.';
comment on table public.shelf_object_deletions is 'Durable ciphertext-object deletion outbox; rows survive uncertain external deletion effects until removal is confirmed.';
