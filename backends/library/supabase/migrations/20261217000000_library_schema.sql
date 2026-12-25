-- Library's hosted ciphertext storage boundary (ADR-0028/0029), schema only.
-- No plaintext title, file name, note, tag, search text, thumbnail, library
-- key, file key or sharing/public-link data is stored here. Opaque chunk ids,
-- ciphertext sizes and lifecycle timestamps are the quota/sync metadata ADR-0028
-- permits the server to see.

create sequence if not exists public.shelf_change_seq;
revoke all on sequence public.shelf_change_seq from public, anon, authenticated;

-- One self-serve account row. Launch has the founder-approved 5 GB synced
-- allowance; plans are a later migration/product change, never a client edit.
create table if not exists public.shelf_accounts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  allowance_bytes bigint not null default 5000000000
    check (allowance_bytes = 5000000000),
  created_at timestamptz not null default now()
);
alter table public.shelf_accounts enable row level security;
drop policy if exists shelf_accounts_select on public.shelf_accounts;
create policy shelf_accounts_select on public.shelf_accounts
  for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists shelf_accounts_insert on public.shelf_accounts;
create policy shelf_accounts_insert on public.shelf_accounts
  for insert to authenticated with check ((select auth.uid()) = user_id);

-- A registered device. The label is ciphertext. Pairing/device authentication
-- key material is deliberately absent until its protocol is implemented.
create table if not exists public.shelf_devices (
  user_id uuid not null references public.shelf_accounts(user_id) on delete cascade,
  device_id uuid not null,
  label_ciphertext bytea not null
    check (octet_length(label_ciphertext) between 1 and 1024),
  registered_at timestamptz not null default now(),
  revoked_at timestamptz,
  primary key (user_id, device_id)
);
alter table public.shelf_devices enable row level security;
drop policy if exists shelf_devices_select on public.shelf_devices;
create policy shelf_devices_select on public.shelf_devices
  for select to authenticated using ((select auth.uid()) = user_id);

-- The recovery-code envelope. `ciphertext` is the library key wrapped for the
-- recovery code; the code and every unwrapped key stay on the member's devices.
create table if not exists public.shelf_keys (
  user_id uuid primary key references public.shelf_accounts(user_id) on delete cascade,
  format smallint not null check (format = 1),
  ciphertext bytea not null
    check (octet_length(ciphertext) between 32 and 4096),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.shelf_keys enable row level security;
drop policy if exists shelf_keys_select on public.shelf_keys;
create policy shelf_keys_select on public.shelf_keys
  for select to authenticated using ((select auth.uid()) = user_id);

-- The database, not endpoint code, owns revision allocation and server write
-- time. Every insert or update receives the next shared sequence atomically
-- with its row write. The sync endpoint must serialize one member's writes
-- through commit before a high-watermark feed can rely on that sequence.
create or replace function public.shelf_prepare_change() returns trigger
language plpgsql set search_path = pg_catalog, public as $$
begin
  new.server_revision := nextval('public.shelf_change_seq');
  new.server_updated_at := now();
  return new;
end $$;
revoke execute on function public.shelf_prepare_change() from public, anon, authenticated;

-- Latest sealed item records. `ciphertext` is the shelf@2 item record envelope;
-- the server cannot inspect its manifest or descriptive fields. `operation_id`
-- is for exact retry reconciliation in the sync endpoint; `server_revision` is
-- the change-feed cursor. Members may read their rows but cannot write the
-- server-assigned ledger directly.
create table if not exists public.shelf_items (
  user_id uuid not null references public.shelf_accounts(user_id) on delete cascade,
  item_id uuid not null,
  record_version smallint not null check (record_version = 2),
  ciphertext bytea not null
    check (octet_length(ciphertext) between 40 and 67108864),
  tombstoned_at timestamptz,
  operation_id uuid not null,
  server_revision bigint not null,
  server_updated_at timestamptz not null default now(),
  primary key (user_id, item_id),
  unique (user_id, operation_id),
  unique (server_revision)
);
create index if not exists shelf_items_feed_idx
  on public.shelf_items (user_id, server_revision);
create index if not exists shelf_items_tombstone_idx
  on public.shelf_items (user_id, tombstoned_at) where tombstoned_at is not null;
drop trigger if exists shelf_items_prepare_change on public.shelf_items;
create trigger shelf_items_prepare_change
  before insert or update on public.shelf_items
  for each row execute function public.shelf_prepare_change();
alter table public.shelf_items enable row level security;
drop policy if exists shelf_items_select on public.shelf_items;
create policy shelf_items_select on public.shelf_items
  for select to authenticated using ((select auth.uid()) = user_id);

-- Latest sealed collection records, separate because a collection can change
-- independently of the items it names.
create table if not exists public.shelf_collections (
  user_id uuid not null references public.shelf_accounts(user_id) on delete cascade,
  collection_id uuid not null,
  record_version smallint not null check (record_version = 1),
  ciphertext bytea not null
    check (octet_length(ciphertext) between 40 and 1048576),
  tombstoned_at timestamptz,
  operation_id uuid not null,
  server_revision bigint not null,
  server_updated_at timestamptz not null default now(),
  primary key (user_id, collection_id),
  unique (user_id, operation_id),
  unique (server_revision)
);
create index if not exists shelf_collections_feed_idx
  on public.shelf_collections (user_id, server_revision);
drop trigger if exists shelf_collections_prepare_change on public.shelf_collections;
create trigger shelf_collections_prepare_change
  before insert or update on public.shelf_collections
  for each row execute function public.shelf_prepare_change();
alter table public.shelf_collections enable row level security;
drop policy if exists shelf_collections_select on public.shelf_collections;
create policy shelf_collections_select on public.shelf_collections
  for select to authenticated using ((select auth.uid()) = user_id);

-- Durable sync-operation receipts. A latest item/collection row carries only
-- its newest operation id, so exact retry reconciliation needs independent
-- evidence that survives a newer admitted write. `payload_sha256` is the
-- endpoint's canonical fingerprint of the encrypted write, never plaintext.
create table if not exists public.shelf_sync_operations (
  user_id uuid not null references public.shelf_accounts(user_id) on delete cascade,
  operation_id uuid not null,
  target_kind text not null check (target_kind in ('item', 'collection')),
  target_id uuid not null,
  write_kind text not null check (write_kind in ('upsert', 'delete')),
  payload_sha256 bytea not null check (octet_length(payload_sha256) = 32),
  outcome text not null check (outcome in ('applied', 'conflict')),
  server_revision bigint,
  created_at timestamptz not null default now(),
  primary key (user_id, operation_id),
  check ((outcome = 'applied') = (server_revision is not null))
);
create index if not exists shelf_sync_operations_target_idx
  on public.shelf_sync_operations (user_id, target_kind, target_id, created_at);
alter table public.shelf_sync_operations enable row level security;
drop policy if exists shelf_sync_operations_select on public.shelf_sync_operations;
create policy shelf_sync_operations_select on public.shelf_sync_operations
  for select to authenticated using ((select auth.uid()) = user_id);

-- A stored ciphertext chunk once per library. ADR-0029's within-library
-- deduplication means the object key cannot name only one item.
create table if not exists public.shelf_chunks (
  user_id uuid not null references public.shelf_accounts(user_id) on delete cascade,
  chunk_id text not null check (chunk_id ~ '^[0-9a-f]{64}$'),
  object_key text not null unique
    check (object_key = 'owner/' || user_id::text || '/chunks/' || chunk_id),
  -- shelf@2: 256 KiB plaintext + one method byte + 41 bytes of seal overhead.
  sealed_bytes bigint not null check (sealed_bytes between 43 and 262186),
  uploaded_at timestamptz not null default now(),
  primary key (user_id, chunk_id)
);
alter table public.shelf_chunks enable row level security;
drop policy if exists shelf_chunks_select on public.shelf_chunks;
create policy shelf_chunks_select on public.shelf_chunks
  for select to authenticated using ((select auth.uid()) = user_id);

-- Which stored chunks an item references. Order and offsets stay inside the
-- item's encrypted manifest; the server needs only this reference set for
-- referential integrity and garbage collection.
create table if not exists public.shelf_item_chunks (
  user_id uuid not null,
  item_id uuid not null,
  chunk_id text not null check (chunk_id ~ '^[0-9a-f]{64}$'),
  primary key (user_id, item_id, chunk_id),
  foreign key (user_id, item_id)
    references public.shelf_items(user_id, item_id) on delete cascade,
  foreign key (user_id, chunk_id)
    references public.shelf_chunks(user_id, chunk_id) on delete restrict
);
create index if not exists shelf_item_chunks_chunk_idx
  on public.shelf_item_chunks (user_id, chunk_id);
alter table public.shelf_item_chunks enable row level security;
drop policy if exists shelf_item_chunks_select on public.shelf_item_chunks;
create policy shelf_item_chunks_select on public.shelf_item_chunks
  for select to authenticated using ((select auth.uid()) = user_id);

-- A resumable upload manifest/session. It declares only the unique opaque
-- chunk ids and sealed sizes needed to prove completion; it never carries the
-- shelf manifest's plaintext offsets or content.
create table if not exists public.shelf_manifests (
  user_id uuid not null references public.shelf_accounts(user_id) on delete cascade,
  manifest_id uuid not null,
  item_id uuid not null,
  shelf_format smallint not null check (shelf_format = 2),
  operation_id uuid not null,
  -- The accepted 16 GiB import gate can cut into at most 1,048,576
  -- minimum-size (16 KiB) chunks. Its worst raw stored size adds 42 bytes
  -- per chunk: 17,179,869,184 + 42 * 1,048,576 = 17,223,909,376.
  expected_chunks integer not null check (expected_chunks >= 0 and expected_chunks <= 1048576),
  total_sealed_bytes bigint not null
    check (total_sealed_bytes >= 0 and total_sealed_bytes <= 17223909376)
    check (total_sealed_bytes between expected_chunks::bigint * 43
      and expected_chunks::bigint * 262186),
  state text not null default 'open' check (state in ('open', 'committed', 'aborted')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  committed_at timestamptz,
  check (expires_at > created_at),
  check ((state = 'committed') = (committed_at is not null)),
  primary key (user_id, manifest_id),
  unique (user_id, operation_id)
);
create unique index if not exists shelf_manifests_one_open_idx
  on public.shelf_manifests (user_id, item_id) where state = 'open';
alter table public.shelf_manifests enable row level security;
drop policy if exists shelf_manifests_select on public.shelf_manifests;
create policy shelf_manifests_select on public.shelf_manifests
  for select to authenticated using ((select auth.uid()) = user_id);

create table if not exists public.shelf_manifest_chunks (
  user_id uuid not null,
  manifest_id uuid not null,
  chunk_id text not null check (chunk_id ~ '^[0-9a-f]{64}$'),
  sealed_bytes bigint not null check (sealed_bytes between 43 and 262186),
  primary key (user_id, manifest_id, chunk_id),
  foreign key (user_id, manifest_id)
    references public.shelf_manifests(user_id, manifest_id) on delete cascade
);
create index if not exists shelf_manifest_chunks_chunk_idx
  on public.shelf_manifest_chunks (user_id, chunk_id);
alter table public.shelf_manifest_chunks enable row level security;
drop policy if exists shelf_manifest_chunks_select on public.shelf_manifest_chunks;
create policy shelf_manifest_chunks_select on public.shelf_manifest_chunks
  for select to authenticated using ((select auth.uid()) = user_id);

-- Stored-byte rollup for quota. Rows are maintained only by the chunk trigger;
-- members can read usage but cannot write it.
create table if not exists public.shelf_usage (
  user_id uuid primary key references public.shelf_accounts(user_id) on delete cascade,
  stored_bytes bigint not null default 0 check (stored_bytes >= 0),
  updated_at timestamptz not null default now()
);
alter table public.shelf_usage enable row level security;
drop policy if exists shelf_usage_select on public.shelf_usage;
create policy shelf_usage_select on public.shelf_usage
  for select to authenticated using ((select auth.uid()) = user_id);

-- Every account starts with a zero usage row, including a self-provisioned
-- account. The stored-byte triggers then maintain that row; account erasure
-- must never recreate it while cascading.
create or replace function public.shelf_create_usage() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.shelf_usage(user_id, stored_bytes) values (new.user_id, 0);
  return new;
end $$;
revoke execute on function public.shelf_create_usage() from public, anon, authenticated;
drop trigger if exists shelf_accounts_create_usage on public.shelf_accounts;
create trigger shelf_accounts_create_usage
  after insert on public.shelf_accounts
  for each row execute function public.shelf_create_usage();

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
    new.chunk_id <> old.chunk_id or
    new.object_key <> old.object_key
  ) then
    raise exception 'chunk_identity_immutable';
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
drop trigger if exists shelf_chunks_usage on public.shelf_chunks;
create trigger shelf_chunks_usage
  after insert or update or delete on public.shelf_chunks
  for each row execute function public.shelf_chunk_usage_delta();

-- Supabase's public-schema default privileges are broad. Narrow them for
-- this product ledger instead of relying on row security alone: members read
-- their ciphertext metadata and may self-provision only the account row;
-- service credentials perform ordered writes, lifecycle work and erasure.
revoke all on
  public.shelf_accounts,
  public.shelf_devices,
  public.shelf_keys,
  public.shelf_items,
  public.shelf_collections,
  public.shelf_sync_operations,
  public.shelf_chunks,
  public.shelf_item_chunks,
  public.shelf_manifests,
  public.shelf_manifest_chunks,
  public.shelf_usage
  from public, anon, authenticated;
grant select on
  public.shelf_accounts,
  public.shelf_devices,
  public.shelf_keys,
  public.shelf_items,
  public.shelf_collections,
  public.shelf_sync_operations,
  public.shelf_chunks,
  public.shelf_item_chunks,
  public.shelf_manifests,
  public.shelf_manifest_chunks,
  public.shelf_usage
  to authenticated;
grant insert on public.shelf_accounts to authenticated;
grant select, insert, update, delete on
  public.shelf_accounts,
  public.shelf_devices,
  public.shelf_keys,
  public.shelf_items,
  public.shelf_collections,
  public.shelf_sync_operations,
  public.shelf_chunks,
  public.shelf_item_chunks,
  public.shelf_manifests,
  public.shelf_manifest_chunks,
  public.shelf_usage
  to service_role;
grant usage on sequence public.shelf_change_seq to service_role;

comment on table public.shelf_accounts is 'Library entitlement and erasure anchor; launch allowance is fixed at 5 GB.';
comment on table public.shelf_devices is 'Library devices; labels are ciphertext and no key material is stored.';
comment on table public.shelf_keys is 'Wrapped recovery-code envelopes only; no unwrapped library key or recovery code.';
comment on table public.shelf_items is 'Server-assigned sealed shelf item records and tombstone lifecycle metadata.';
comment on table public.shelf_collections is 'Server-assigned sealed shelf collection records.';
comment on table public.shelf_sync_operations is 'Durable exact-retry receipts for item and collection sync writes; payload hashes cover ciphertext only.';
comment on table public.shelf_chunks is 'Deduplicated ciphertext chunk ledger; rows count toward usage until lifecycle hard deletion after object removal.';
comment on table public.shelf_item_chunks is 'Opaque item chunk references used for referential integrity and garbage collection.';
comment on table public.shelf_manifests is 'Resumable ciphertext upload manifests and commit state.';
comment on table public.shelf_manifest_chunks is 'Expected opaque chunks for one resumable upload manifest.';
comment on table public.shelf_usage is 'Server-maintained stored ciphertext byte rollup used for Library quota.';
