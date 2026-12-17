-- Library's server-ordered ciphertext sync admission and feed. The server
-- cannot inspect sealed records, so admission order is the authority shared by
-- every device; conditional base revisions protect a client from blindly
-- overwriting a server state it has not read. Exact operation receipts make a
-- lost response retry without a second write.

alter table public.shelf_rate_windows drop constraint if exists shelf_rate_windows_action_check;
alter table public.shelf_rate_windows add constraint shelf_rate_windows_action_check
  check (action in (
    'open_upload', 'add_chunks', 'sign_upload', 'complete_chunk',
    'commit_upload', 'sign_download', 'delete_item_chunks', 'sync_write', 'sync_feed'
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

create or replace function public.shelf_valid_ciphertext(
  p_target_kind text,
  p_ciphertext_base64 text
) returns bytea
language plpgsql immutable set search_path = pg_catalog as $$
declare
  bytes bytea;
  limit_bytes integer;
begin
  if p_ciphertext_base64 is null
    or length(p_ciphertext_base64) % 4 <> 0
    or p_ciphertext_base64 !~ '^[A-Za-z0-9+/]*={0,2}$' then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  bytes := decode(p_ciphertext_base64, 'base64');
  -- Re-encoding rejects nonzero unused padding bits, so one ciphertext has
  -- exactly one accepted transport representation.
  if encode(bytes, 'base64') <> p_ciphertext_base64 then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  limit_bytes := case p_target_kind when 'item' then 67108864 when 'collection' then 1048576 else 0 end;
  if limit_bytes = 0 or octet_length(bytes) < 40 or octet_length(bytes) > limit_bytes then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  return bytes;
end $$;
revoke execute on function public.shelf_valid_ciphertext(text, text) from public, anon, authenticated;

create or replace function public.shelf_apply_sync_write(
  p_user_id uuid,
  p_operation_id uuid,
  p_target_kind text,
  p_target_id uuid,
  p_write_kind text,
  p_base_revision bigint,
  p_ciphertext_base64 text,
  p_manifest_id uuid,
  p_payload_sha256 text
) returns jsonb
language plpgsql set search_path = pg_catalog, public as $$
declare
  receipt record;
  cipher bytea;
  existing_revision bigint;
  revision bigint;
  outcome text;
  hash bytea;
  manifest_state text;
  manifest_item uuid;
  missing integer;
begin
  if p_target_kind is null or p_target_kind not in ('item', 'collection')
    or p_write_kind is null or p_write_kind not in ('upsert', 'delete')
    or p_operation_id is null or p_target_id is null
    or p_base_revision is not null and p_base_revision < 1
    or p_payload_sha256 is null or p_payload_sha256 !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  if p_target_kind = 'collection' and p_manifest_id is not null then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  if p_write_kind = 'delete' and p_manifest_id is not null then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  if p_target_kind = 'item' and p_write_kind = 'upsert' and p_manifest_id is null then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  cipher := public.shelf_valid_ciphertext(p_target_kind, p_ciphertext_base64);
  hash := decode(p_payload_sha256, 'hex');

  -- This row lock is the per-member admission serialization point. Because it
  -- is held through commit, sequence order and commit order agree for writes
  -- admitted here; the high-watermark feed cannot pass a still-uncommitted
  -- lower revision.
  perform 1 from public.shelf_accounts where user_id = p_user_id for update;
  if not found then raise exception 'account_required' using errcode = 'P0001'; end if;

  select * into receipt from public.shelf_sync_operations
  where user_id = p_user_id and operation_id = p_operation_id;
  if found then
    if receipt.target_kind <> p_target_kind
      or receipt.target_id <> p_target_id
      or receipt.write_kind <> p_write_kind
      or receipt.payload_sha256 <> hash then
      raise exception 'operation_conflict' using errcode = 'P0001';
    end if;
    return jsonb_build_object(
      'outcome', receipt.outcome,
      'serverRevision', receipt.server_revision
    );
  end if;

  if p_target_kind = 'item' then
    select server_revision into existing_revision from public.shelf_items
    where user_id = p_user_id and item_id = p_target_id;
  else
    select server_revision into existing_revision from public.shelf_collections
    where user_id = p_user_id and collection_id = p_target_id;
  end if;

  if p_base_revision is distinct from existing_revision then
    outcome := 'conflict';
    revision := null;
  else
    outcome := 'applied';
    if p_target_kind = 'item' then
      if p_write_kind = 'upsert' then
        select state, item_id into manifest_state, manifest_item
        from public.shelf_manifests
        where user_id = p_user_id and manifest_id = p_manifest_id;
        if not found then raise exception 'manifest_not_found' using errcode = 'P0001'; end if;
        if manifest_item <> p_target_id or manifest_state <> 'committed' then
          raise exception 'upload_incomplete' using errcode = 'P0001';
        end if;
        select count(*) into missing
        from public.shelf_manifest_chunks mc
        left join public.shelf_chunks c
          on c.user_id = mc.user_id and c.chunk_id = mc.chunk_id
         and c.sealed_bytes = mc.sealed_bytes
        left join public.shelf_object_deletions d
          on d.user_id = mc.user_id and d.chunk_id = mc.chunk_id
        where mc.user_id = p_user_id and mc.manifest_id = p_manifest_id
          and (c.chunk_id is null or d.chunk_id is not null);
        if missing <> 0 then
          if exists (
            select 1 from public.shelf_manifest_chunks mc
            join public.shelf_object_deletions d
              on d.user_id = mc.user_id and d.chunk_id = mc.chunk_id
            where mc.user_id = p_user_id and mc.manifest_id = p_manifest_id
          ) then
            raise exception 'chunk_deleting' using errcode = 'P0001';
          end if;
          raise exception 'upload_incomplete' using errcode = 'P0001';
        end if;
      end if;

      -- Use explicit insert/update rather than INSERT ON CONFLICT: PostgreSQL
      -- can fire both before-insert and before-update trigger paths for an
      -- upserted row, which would consume two feed revisions for one logical
      -- write. The member admission lock makes this check/write pair atomic.
      if existing_revision is null then
        insert into public.shelf_items(
          user_id, item_id, record_version, ciphertext, tombstoned_at, operation_id
        ) values (
          p_user_id, p_target_id, 2, cipher,
          case when p_write_kind = 'delete' then now() else null end,
          p_operation_id
        ) returning server_revision into revision;
      else
        update public.shelf_items set
          ciphertext = cipher,
          tombstoned_at = case when p_write_kind = 'delete' then now() else null end,
          operation_id = p_operation_id
        where user_id = p_user_id and item_id = p_target_id
        returning server_revision into revision;
      end if;

      if p_write_kind = 'upsert' then
        delete from public.shelf_item_chunks
        where user_id = p_user_id and item_id = p_target_id;
        insert into public.shelf_item_chunks(user_id, item_id, chunk_id)
        select p_user_id, p_target_id, chunk_id
        from public.shelf_manifest_chunks
        where user_id = p_user_id and manifest_id = p_manifest_id
        on conflict do nothing;
      end if;
    else
      if existing_revision is null then
        insert into public.shelf_collections(
          user_id, collection_id, record_version, ciphertext, tombstoned_at, operation_id
        ) values (
          p_user_id, p_target_id, 1, cipher,
          case when p_write_kind = 'delete' then now() else null end,
          p_operation_id
        ) returning server_revision into revision;
      else
        update public.shelf_collections set
          ciphertext = cipher,
          tombstoned_at = case when p_write_kind = 'delete' then now() else null end,
          operation_id = p_operation_id
        where user_id = p_user_id and collection_id = p_target_id
        returning server_revision into revision;
      end if;
    end if;
  end if;

  insert into public.shelf_sync_operations(
    user_id, operation_id, target_kind, target_id, write_kind,
    payload_sha256, outcome, server_revision
  ) values (
    p_user_id, p_operation_id, p_target_kind, p_target_id, p_write_kind,
    hash, outcome, revision
  );
  return jsonb_build_object('outcome', outcome, 'serverRevision', revision);
end $$;
revoke execute on function public.shelf_apply_sync_write(uuid, uuid, text, uuid, text, bigint, text, uuid, text)
  from public, anon, authenticated;

create or replace function public.shelf_sync_feed(
  p_user_id uuid,
  p_cursor bigint,
  p_limit integer
) returns table(
  target_kind text,
  target_id uuid,
  record_version smallint,
  ciphertext text,
  tombstoned boolean,
  server_revision bigint,
  server_updated_at timestamptz,
  has_more boolean
)
language plpgsql set search_path = pg_catalog, public as $$
begin
  if p_cursor is null or p_cursor < 0 or p_limit is null or p_limit < 1 or p_limit > 50 then
    raise exception 'invalid_feed' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.shelf_accounts where user_id = p_user_id) then
    raise exception 'account_required' using errcode = 'P0001';
  end if;

  -- Keep key selection and ciphertext projection in one SQL statement. Splitting
  -- them across PL/pgSQL statements could mix rows committed at different read
  -- snapshots. The recursive keyset walk reads at most one row beyond the row
  -- or byte boundary instead of scanning every remaining change for the member;
  -- length measurement does not detoast ciphertext, and the encode join happens
  -- only after that bounded keyset is selected.
  return query
  with recursive walk(
    target_kind,
    target_id,
    server_revision,
    ciphertext_bytes,
    walk_index,
    included_count,
    running_bytes,
    is_extra
  ) as (
    select first.target_kind, first.target_id, first.server_revision,
      first.ciphertext_bytes, 1::integer, 1::integer, first.ciphertext_bytes, false
    from (
      select
        'item'::text as target_kind,
        i.item_id as target_id,
        octet_length(i.ciphertext)::bigint as ciphertext_bytes,
        i.server_revision
      from public.shelf_items i
      where i.user_id = p_user_id and i.server_revision > p_cursor
      union all
      select
        'collection'::text,
        c.collection_id,
        octet_length(c.ciphertext)::bigint,
        c.server_revision
      from public.shelf_collections c
      where c.user_id = p_user_id and c.server_revision > p_cursor
      order by server_revision
      limit 1
    ) first
    union all
    select n.target_kind, n.target_id, n.server_revision, n.ciphertext_bytes,
      w.walk_index + 1,
      case
        when w.included_count >= p_limit
          or w.running_bytes + n.ciphertext_bytes > 8 * 1024 * 1024
        then w.included_count
        else w.included_count + 1
      end,
      case
        when w.included_count >= p_limit
          or w.running_bytes + n.ciphertext_bytes > 8 * 1024 * 1024
        then w.running_bytes
        else w.running_bytes + n.ciphertext_bytes
      end,
      w.included_count >= p_limit
        or w.running_bytes + n.ciphertext_bytes > 8 * 1024 * 1024
    from walk w
    cross join lateral (
      select united.target_kind, united.target_id, united.ciphertext_bytes,
        united.server_revision
      from (
        select
          'item'::text as target_kind,
          i.item_id as target_id,
          octet_length(i.ciphertext)::bigint as ciphertext_bytes,
          i.server_revision
        from public.shelf_items i
        where i.user_id = p_user_id and i.server_revision > w.server_revision
        union all
        select
          'collection'::text,
          c.collection_id,
          octet_length(c.ciphertext)::bigint,
          c.server_revision
        from public.shelf_collections c
        where c.user_id = p_user_id and c.server_revision > w.server_revision
      ) united
      order by united.server_revision
      limit 1
    ) n
    where not w.is_extra
  ), walk_page as (
    select walk.*,
      count(*) filter (where not walk.is_extra) over () as included_total,
      bool_or(walk.is_extra) over () as has_extra
    from walk
  ), page as materialized (
    select walk_page.target_kind, walk_page.target_id, walk_page.server_revision,
      (walk_page.walk_index < walk_page.included_total or walk_page.has_extra) as has_more
    from walk_page
    where not walk_page.is_extra
  ), ciphertext_page as (
    select
      page.target_kind,
      page.target_id,
      i.record_version,
      encode(i.ciphertext, 'base64') as ciphertext,
      (i.tombstoned_at is not null) as tombstoned,
      page.server_revision,
      i.server_updated_at,
      page.has_more
    from page
    join public.shelf_items i
      on page.target_kind = 'item'
     and i.user_id = p_user_id
     and i.item_id = page.target_id
    union all
    select
      page.target_kind,
      page.target_id,
      c.record_version,
      encode(c.ciphertext, 'base64'),
      (c.tombstoned_at is not null),
      page.server_revision,
      c.server_updated_at,
      page.has_more
    from page
    join public.shelf_collections c
      on page.target_kind = 'collection'
     and c.user_id = p_user_id
     and c.collection_id = page.target_id
  )
  select ciphertext_page.target_kind, ciphertext_page.target_id,
    ciphertext_page.record_version, ciphertext_page.ciphertext,
    ciphertext_page.tombstoned, ciphertext_page.server_revision,
    ciphertext_page.server_updated_at, ciphertext_page.has_more
  from ciphertext_page
  order by ciphertext_page.server_revision;
end $$;
revoke execute on function public.shelf_sync_feed(uuid, bigint, integer) from public, anon, authenticated;

grant execute on function public.shelf_valid_ciphertext(text, text) to service_role;
grant execute on function public.shelf_claim_storage_rate(uuid, text) to service_role;
grant execute on function public.shelf_apply_sync_write(uuid, uuid, text, uuid, text, bigint, text, uuid, text)
  to service_role;
grant execute on function public.shelf_sync_feed(uuid, bigint, integer) to service_role;

comment on function public.shelf_apply_sync_write(uuid, uuid, text, uuid, text, bigint, text, uuid, text) is
  'Atomic conditional exact-once admission of sealed item/collection sync writes with per-member serialization.';
comment on function public.shelf_sync_feed(uuid, bigint, integer) is
  'Server-revision ordered sealed item/collection feed for one Library member.';
