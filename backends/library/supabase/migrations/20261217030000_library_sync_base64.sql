-- Append-only correction to Library sync ciphertext transport. PostgreSQL's
-- bytea base64 encoder emits MIME lines; the hosted transport contract is one
-- continuous canonical base64 value. The original migration's comparison and
-- feed projection therefore failed or returned a second representation for
-- ciphertext longer than 57 bytes.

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
  -- exactly one accepted transport representation. PostgreSQL's base64
  -- encoder is MIME-style and inserts newlines every 76 characters; strip
  -- those generated line breaks before comparing with the transport form,
  -- which the shape check above already requires to be one continuous line.
  if replace(encode(bytes, 'base64'), chr(10), '') <> p_ciphertext_base64 then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  limit_bytes := case p_target_kind when 'item' then 67108864 when 'collection' then 1048576 else 0 end;
  if limit_bytes = 0 or octet_length(bytes) < 40 or octet_length(bytes) > limit_bytes then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  return bytes;
end $$;
revoke execute on function public.shelf_valid_ciphertext(text, text) from public, anon, authenticated;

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
      replace(encode(i.ciphertext, 'base64'), chr(10), '') as ciphertext,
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
      replace(encode(c.ciphertext, 'base64'), chr(10), ''),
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
