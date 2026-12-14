-- Server-authoritative admission for the desk's mutable rows. A whole-row
-- write carries the server revision it was based on; a stale base is a
-- conflict, never silent last-arrival overwrite. New clients use one atomic
-- operation-identified RPC so a lost response can retry exactly.
begin;

create sequence if not exists public.press_sync_revision_seq;

create or replace function public.press_row_sync_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- In an UPDATE trigger an untouched narrow patch naturally carries the
  -- current revision in NEW. A full-row upsert carries the base revision it
  -- read. Any different value is therefore stale or forged; it must not
  -- overwrite a row the server has since admitted. The RPC checks the same
  -- base itself and strips this caller-owned field before writing.
  if tg_op = 'UPDATE' and new.sync_revision is distinct from old.sync_revision then
    raise exception 'sync_conflict';
  end if;
  new.sync_revision := nextval('public.press_sync_revision_seq');
  return new;
end;
$$;

revoke execute on function public.press_row_sync_guard() from public, anon, authenticated;


-- ---------- revisions and stale whole-row protection -----------------------
do $$
declare
  t text;
  tables constant text[] := array[
    'press_campaigns',
    'press_content_items',
    'press_releases',
    'press_outlets',
    'press_media_contacts',
    'press_lists',
    'press_list_members',
    'press_pitches',
    'press_keywords',
    'press_mentions',
    'press_geo_prompts',
    'press_feeds',
    'press_briefs',
    'press_assets'
  ];
begin
  foreach t in array tables loop
    execute format('alter table public.%I add column if not exists sync_revision bigint', t);
    execute format(
      'update public.%I set sync_revision = nextval(''public.press_sync_revision_seq'') where sync_revision is null',
      t
    );
    execute format('alter table public.%I alter column sync_revision set not null', t);
    execute format('drop trigger if exists %I on public.%I', t || '_sync_guard', t);
    execute format(
      'create trigger %I before insert or update on public.%I for each row execute function public.press_row_sync_guard()',
      t || '_sync_guard', t
    );
    -- Inserts cannot overwrite an existing row by themselves. Mutation and
    -- deletion must come through compare-and-write admission; a legacy merge
    -- upsert needs UPDATE and therefore fails closed instead of silently
    -- bypassing the base revision.
    execute format('revoke update, delete on public.%I from authenticated', t);
  end loop;
end $$;

-- ---------- durable operation receipts ------------------------------------
create table if not exists public.press_row_sync_operations (
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  operation_id uuid not null,
  table_name text not null,
  row_id uuid not null,
  request_fingerprint text not null,
  result jsonb not null,
  created_at timestamptz not null default now(),
  primary key (org_id, operation_id)
);

alter table public.press_row_sync_operations enable row level security;
revoke all on public.press_row_sync_operations from public, anon, authenticated;

-- ---------- atomic compare-and-write admission ------------------------------
create or replace function public.press_row_sync_write(
  p_operation_id uuid,
  p_table text,
  p_row_id uuid,
  p_org_id uuid,
  p_base_revision bigint,
  p_body jsonb,
  p_deleted boolean
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  tables constant text[] := array[
    'press_campaigns',
    'press_content_items',
    'press_releases',
    'press_outlets',
    'press_media_contacts',
    'press_lists',
    'press_list_members',
    'press_pitches',
    'press_keywords',
    'press_mentions',
    'press_geo_prompts',
    'press_feeds',
    'press_briefs',
    'press_assets'
  ];
  immutable constant text[] := array['id', 'org_id', 'created_at', 'created_by', 'sync_revision', 'updated_at', '_op_id'];
  v_existing jsonb;
  v_revision bigint;
  v_found boolean;
  v_body jsonb;
  v_table_sql text;
  v_key text;
  v_columns text;
  v_values text;
  v_assignments text;
  v_result jsonb;
  v_request_fingerprint text;
  v_receipt_fingerprint text;
begin
  if auth.uid() is null or not public.is_press_member(p_org_id) then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_row_id is null or p_org_id is null
     or p_deleted is null or not (p_table = any(tables)) then
    raise exception 'bad_sync_write' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(p_org_id::text || ':' || p_operation_id::text));
  -- The id belongs to one exact mutation. A re-used id with different facts
  -- is a conflict, never evidence that the different mutation was applied.
  v_request_fingerprint := pg_catalog.encode(extensions.digest(
    jsonb_build_object(
      'table', p_table,
      'row_id', p_row_id,
      'base_revision', p_base_revision,
      'body', p_body,
      'deleted', p_deleted
    )::text,
    'sha256'
  ), 'hex');
  select result, request_fingerprint into v_existing, v_receipt_fingerprint
    from public.press_row_sync_operations
   where org_id = p_org_id and operation_id = p_operation_id;
  if found then
    if v_receipt_fingerprint is distinct from v_request_fingerprint then
      raise exception 'key_conflict';
    end if;
    return v_existing;
  end if;

  -- Serialize admission for this row. Direct legacy writes do not take this
  -- lock, but their full-row upserts are still bounded by the revision guard.
  perform pg_advisory_xact_lock(hashtext(p_org_id::text || ':' || p_table || ':' || p_row_id::text));
  v_table_sql := format('public.%I', p_table);

  if p_deleted then
    execute format('select true, sync_revision from %s where id = $1 and org_id = $2 for update', v_table_sql)
      into v_found, v_revision
      using p_row_id, p_org_id;
    if coalesce(v_found, false) then
      if p_base_revision is null or v_revision <> p_base_revision then
        raise exception 'sync_conflict';
      end if;
      execute format('delete from %s where id = $1 and org_id = $2', v_table_sql)
        using p_row_id, p_org_id;
    end if;
    -- An absent row means the delete's end state is already established.
    -- The durable receipt makes this exact retry safe even when the first
    -- response was lost.
    v_revision := coalesce(v_revision, 0);
  else
    if p_body is null or jsonb_typeof(p_body) <> 'object' then
      raise exception 'bad_sync_write' using errcode = '22023';
    end if;
    v_body := p_body - 'sync_revision' - 'updated_at' - '_op_id';
    v_body := jsonb_set(v_body, '{id}', to_jsonb(p_row_id), true);
    v_body := jsonb_set(v_body, '{org_id}', to_jsonb(p_org_id), true);
    if p_table <> 'press_list_members' then
      v_body := jsonb_set(v_body, '{created_by}', to_jsonb(auth.uid()), true);
    else
      v_body := v_body - 'created_by';
    end if;

    -- Only real columns may enter the generated statement. Keys are quoted
    -- after this validation, and table names come only from the whitelist.
    for v_key in select jsonb_object_keys(v_body) loop
      perform 1
        from information_schema.columns c
       where c.table_schema = 'public'
         and c.table_name = p_table
         and c.column_name = v_key;
      if not found then
        raise exception 'bad_sync_write' using errcode = '22023';
      end if;
    end loop;

    execute format('select true, sync_revision from %s where id = $1 and org_id = $2 for update', v_table_sql)
      into v_found, v_revision
      using p_row_id, p_org_id;

    if coalesce(v_found, false) then
      if p_base_revision is null or v_revision <> p_base_revision then
        raise exception 'sync_conflict';
      end if;
      select string_agg(quote_ident(k) || ' = x.' || quote_ident(k), ', ' order by k)
        into v_assignments
        from jsonb_object_keys(v_body) k
       where not (k = any(immutable));
      if v_assignments is null then
        raise exception 'bad_sync_write' using errcode = '22023';
      end if;
      execute format(
        'update %s t set %s from jsonb_populate_record(null::%s, $1) x where t.id = $2 and t.org_id = $3 returning t.sync_revision',
        v_table_sql, v_assignments, v_table_sql
      ) into v_revision using v_body, p_row_id, p_org_id;
    else
      if p_base_revision is not null then
        raise exception 'sync_conflict';
      end if;
      select string_agg(quote_ident(k), ', ' order by k),
             string_agg('x.' || quote_ident(k), ', ' order by k)
        into v_columns, v_values
        from jsonb_object_keys(v_body) k;
      execute format(
        'insert into %s (%s) select %s from jsonb_populate_record(null::%s, $1) x returning sync_revision',
        v_table_sql, v_columns, v_values, v_table_sql
      ) into v_revision using v_body;
    end if;
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'table', p_table,
    'row_id', p_row_id,
    'deleted', p_deleted
  );
  insert into public.press_row_sync_operations (org_id, operation_id, table_name, row_id, request_fingerprint, result)
  values (p_org_id, p_operation_id, p_table, p_row_id, v_request_fingerprint, v_result);
  return v_result;
end;
$$;

revoke execute on function public.press_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb, boolean)
  from public, anon;
grant execute on function public.press_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb, boolean)
  to authenticated;

comment on function public.press_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb, boolean) is
  'Atomic operation-identified compare-and-write admission for mutable Press desk rows.';

commit;
