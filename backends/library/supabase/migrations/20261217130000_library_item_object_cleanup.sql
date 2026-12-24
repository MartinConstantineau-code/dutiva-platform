-- ADR-0028/0029 migration 20261217130000: exact client-visible evidence for
-- hosted item object cleanup. A tombstoned item's chunk list is captured before
-- those references are removed, because the object-deletion outbox alone cannot
-- distinguish "this item's cleanup is still waiting behind another upload"
-- from "nothing remains to do". Finishing an object deletion completes the
-- matching captured cleanup rows; the edge can then answer per-item pending
-- state honestly across lost responses and retries.

create table public.shelf_item_object_cleanup (
  user_id uuid not null references public.shelf_accounts(user_id) on delete cascade,
  item_id uuid not null,
  chunk_id text not null check (chunk_id ~ '^[0-9a-f]{64}$'),
  object_key text not null,
  created_at timestamptz not null default now(),
  completed_at timestamptz,
  primary key (user_id, item_id, chunk_id)
);
create index shelf_item_object_cleanup_pending_idx
on public.shelf_item_object_cleanup (user_id, item_id)
where completed_at is null;
alter table public.shelf_item_object_cleanup enable row level security;
revoke all on public.shelf_item_object_cleanup from public, anon, authenticated;
comment on table public.shelf_item_object_cleanup is
  'Captured opaque chunk/object evidence for tombstoned-item cleanup. Members have no direct access; the storage edge uses it through service-only RPCs to report exact per-item pending state.';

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
    -- A missing row means a prior finish committed. That transaction already
    -- completed the cleanup rows existing at the time. Do not complete rows
    -- captured later for a reuploaded object reusing the same deterministic
    -- key; key reuse must not let a stale exact retry delete new evidence.
    return;
  end if;
  if deletion.chunk_id <> p_chunk_id or deletion.lease_token is distinct from p_lease_token then
    raise exception 'deletion_lease_mismatch' using errcode = 'P0001';
  end if;
  if deletion.delete_ledger and exists (
    select 1
    from public.shelf_item_chunks referenced
    join public.shelf_items owner
      on owner.user_id = referenced.user_id
     and owner.item_id = referenced.item_id
    where referenced.user_id = p_user_id
      and referenced.chunk_id = p_chunk_id
      and owner.tombstoned_at is null
  ) then
    raise exception 'chunk_referenced' using errcode = 'P0001';
  end if;
  if deletion.delete_ledger then
    -- Tombstoned references are logically deleted already. One item's cleanup
    -- may legitimately win before another tombstoned item using the same
    -- deduplicated chunk has been prepared; leaving those rows would otherwise
    -- make both the foreign key and the live-reference guard impossible to
    -- satisfy. Their own later preparation has nothing to capture, which is
    -- correct because this confirmed deletion already removed the object.
    delete from public.shelf_item_chunks referenced
    using public.shelf_items owner
    where owner.user_id = referenced.user_id
      and owner.item_id = referenced.item_id
      and referenced.user_id = p_user_id
      and referenced.chunk_id = p_chunk_id
      and owner.tombstoned_at is not null;
  end if;
  update public.shelf_item_object_cleanup
  set completed_at = now()
  where user_id = p_user_id
    and object_key = p_object_key
    and completed_at is null;
  delete from public.shelf_object_deletions
  where user_id = p_user_id and object_key = p_object_key;
  if deletion.delete_ledger then
    delete from public.shelf_chunks
    where user_id = p_user_id and chunk_id = p_chunk_id;
  end if;
end $$;
revoke execute on function public.shelf_finish_object_deletion(uuid, text, text, uuid) from public, anon, authenticated;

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
  -- Item admission uses this same account-row serialization point. Cleanup can
  -- therefore never mistake an in-flight admission for absent references.
  perform 1 from public.shelf_accounts where user_id = p_user_id for update;
  if not found then raise exception 'item_not_found' using errcode = 'P0001'; end if;
  select tombstoned_at into item_tombstoned from public.shelf_items
  where user_id = p_user_id and item_id = p_item_id;
  if not found then raise exception 'item_not_found' using errcode = 'P0001'; end if;
  if item_tombstoned is null then raise exception 'item_not_tombstoned' using errcode = 'P0001'; end if;

  -- Capture the item's opaque chunk list before removing its mutable latest
  -- references. Exact retry uses these durable rows, not the item's current
  -- state, to decide whether cleanup still has work.
  insert into public.shelf_item_object_cleanup(user_id, item_id, chunk_id, object_key)
  select ic.user_id, ic.item_id, ic.chunk_id,
    coalesce(
      ledger.object_key,
      'owner/' || ic.user_id::text || '/chunks/' || ic.chunk_id
    )
  from public.shelf_item_chunks ic
  left join public.shelf_chunks ledger
    on ledger.user_id = ic.user_id and ledger.chunk_id = ic.chunk_id
  where ic.user_id = p_user_id and ic.item_id = p_item_id
  on conflict (user_id, item_id, chunk_id) do update set
    object_key = excluded.object_key,
    created_at = now(),
    completed_at = null
  where public.shelf_item_object_cleanup.completed_at is not null;
  delete from public.shelf_item_chunks
  where user_id = p_user_id and item_id = p_item_id;

  -- A chunk referenced by a non-tombstoned item is live content for that item;
  -- this tombstone no longer owns a deletion obligation for it. References on
  -- tombstoned items do not complete cleanup: those rows are removed by their
  -- own preparation and must not become a circular reason to do nothing.
  update public.shelf_item_object_cleanup cleanup
  set completed_at = now()
  where cleanup.user_id = p_user_id
    and cleanup.item_id = p_item_id
    and cleanup.completed_at is null
    and exists (
      select 1
      from public.shelf_item_chunks referenced
      join public.shelf_items owner
        on owner.user_id = referenced.user_id
       and owner.item_id = referenced.item_id
      where referenced.user_id = p_user_id
        and referenced.chunk_id = cleanup.chunk_id
        and owner.tombstoned_at is null
    );

  -- Keep the cleanup row's object key aligned with the current ledger
  -- generation. A rewrite cannot occur while no live item references the
  -- chunk; when one already exists, deleting the current generation is the
  -- logical cleanup object.
  update public.shelf_item_object_cleanup cleanup
  set object_key = ledger.object_key
  from public.shelf_chunks ledger
  where cleanup.user_id = p_user_id
    and cleanup.item_id = p_item_id
    and cleanup.completed_at is null
    and ledger.user_id = cleanup.user_id
    and ledger.chunk_id = cleanup.chunk_id
    and ledger.object_key <> cleanup.object_key;

  insert into public.shelf_object_deletions(user_id, chunk_id, object_key, not_before, delete_ledger)
  with pending_chunks as (
    select cleanup.chunk_id, cleanup.object_key,
      exists (
        select 1
        from public.shelf_item_chunks referenced
        join public.shelf_items owner
          on owner.user_id = referenced.user_id
         and owner.item_id = referenced.item_id
        where referenced.user_id = p_user_id
          and referenced.chunk_id = cleanup.chunk_id
          and owner.tombstoned_at is null
      ) as referenced,
      exists (
        select 1
        from public.shelf_manifest_chunks expected
        join public.shelf_manifests upload
          on upload.user_id = expected.user_id
         and upload.manifest_id = expected.manifest_id
        where expected.user_id = p_user_id
          and expected.chunk_id = cleanup.chunk_id
          and (
            upload.state = 'open'
            or (
              upload.state = 'committed'
              and upload.item_admitted_at is null
              and (
                upload.expires_at > now()
                or upload.orphan_cleaned_at is null
              )
            )
          )
      ) as upload_protected
    from public.shelf_item_object_cleanup cleanup
    where cleanup.user_id = p_user_id
      and cleanup.item_id = p_item_id
      and cleanup.completed_at is null
  )
  select p_user_id, rows.chunk_id, rows.object_key,
    greatest(now(), coalesce(public.shelf_latest_chunk_sign(p_user_id, rows.chunk_id) + interval '16 minutes', now())),
    true
  from pending_chunks rows
  where not rows.referenced and not rows.upload_protected
  on conflict (user_id, object_key) do update set
    delete_ledger = public.shelf_object_deletions.delete_ledger or excluded.delete_ledger,
    not_before = greatest(public.shelf_object_deletions.not_before, excluded.not_before),
    lease_token = null,
    lease_expires_at = null;
  get diagnostics prepared = row_count;
  return prepared;
end $$;
revoke execute on function public.shelf_prepare_item_chunk_deletion(uuid, uuid) from public, anon, authenticated;


-- Correct the committed-upload protection handoff in the same migration:
-- an admitted manifest is no longer independent object evidence. Its item
-- reference is the dependency, so after that reference is tombstoned and
-- removed the manifest must not keep object cleanup pending forever.

create or replace function public.shelf_prepare_committed_upload(
  p_user_id uuid,
  p_manifest_id uuid
) returns integer
language plpgsql set search_path = pg_catalog, public as $$
declare
  manifest record;
  prepared integer;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  -- Item admission serializes on the account row. Take the same row before
  -- deciding that no admitted item exists so an admission which started before
  -- expiry cannot race cleanup preparation after it.
  perform 1 from public.shelf_accounts where user_id = p_user_id for update;
  if not found then raise exception 'invalid_lifecycle' using errcode = 'P0001'; end if;
  select * into manifest from public.shelf_manifests
  where user_id = p_user_id and manifest_id = p_manifest_id for update;
  if not found then raise exception 'invalid_lifecycle' using errcode = 'P0001'; end if;
  if manifest.state <> 'committed' then return 0; end if;
  if manifest.expires_at > now() then
    raise exception 'invalid_lifecycle' using errcode = 'P0001';
  end if;
  if manifest.orphan_cleaned_at is not null then return 0; end if;
  if manifest.item_admitted_at is not null then return 0; end if;

  update public.shelf_manifests
  set orphan_cleaned_at = now()
  where user_id = p_user_id and manifest_id = p_manifest_id;

  -- Queue object cleanup only when no admitted item and no still-useful upload
  -- depends on the chunk. An unexpired committed upload, or an expired
  -- committed upload whose own cleanup has not yet been prepared, is still
  -- useful evidence. Once that other upload is admitted, expires or is swept,
  -- its own lifecycle path either creates the item reference or queues the
  -- object. This deterministic handoff prevents mutually referencing expired
  -- uploads from either deleting a needed object or protecting it forever.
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
          and (
            other_upload.state = 'open'
            or (
              other_upload.state = 'committed'
              -- Admission transfers the dependency to the item reference.
              -- Counting an already-admitted manifest again would protect the
              -- object forever after that item is later tombstoned.
              and other_upload.item_admitted_at is null
              and (
                other_upload.expires_at > now()
                or other_upload.orphan_cleaned_at is null
              )
            )
          )
      ) as upload_protected
    from public.shelf_manifest_chunks expected
    left join public.shelf_chunks ledger
      on ledger.user_id = p_user_id and ledger.chunk_id = expected.chunk_id
    where expected.user_id = p_user_id
      and expected.manifest_id = p_manifest_id
  ), deletion_rows as (
    select chunk_id, coalesce(object_key, canonical_key) as object_key, true as delete_ledger
    from expected_chunks
    where not referenced and not upload_protected
    union all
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
revoke execute on function public.shelf_prepare_committed_upload(uuid, uuid) from public, anon, authenticated;
grant execute on function public.shelf_prepare_committed_upload(uuid, uuid) to service_role;
comment on function public.shelf_prepare_committed_upload(uuid, uuid) is
  'Service-only lifecycle preparation for an expired committed upload whose item metadata was never admitted. Exact retry is a no-op after orphan_cleaned_at is written.';

create or replace function public.shelf_item_object_cleanup_pending(
  p_user_id uuid,
  p_item_id uuid
) returns integer
language plpgsql set search_path = pg_catalog, public as $$
declare
  pending integer;
begin
  select count(*) into pending
  from public.shelf_item_object_cleanup
  where user_id = p_user_id
    and item_id = p_item_id
    and completed_at is null;
  return pending;
end $$;
revoke execute on function public.shelf_item_object_cleanup_pending(uuid, uuid) from public, anon, authenticated;
grant execute on function public.shelf_item_object_cleanup_pending(uuid, uuid) to service_role;
comment on function public.shelf_item_object_cleanup_pending(uuid, uuid) is
  'Service-only exact count of captured tombstoned-item object cleanup rows not yet completed.';
