-- Server-authoritative admission for the estate rows a member can change
-- offline. A write carries the server revision it was based on; a stale base
-- is a conflict, never silent last-arrival overwrite. One operation-identified
-- RPC writes the row and its durable receipt in the same transaction.
begin;

create sequence if not exists public.sentinel_sync_revision_seq;

/* The compare-and-write RPC runs as the database owner so it can write its
   private receipt, but it is still a member write for the estate guards. The
   RPC sets this transactional marker before writing; only the server's own
   service path without the marker is trusted. */
create or replace function public.sentinel_trusted()
returns boolean
language sql
stable
set search_path = ''
as $$
  select current_user not in ('authenticated', 'anon')
    and coalesce(current_setting('sentinel.member_write', true), '') <> 'on';
$$;

create or replace function public.sentinel_row_sync_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- In an UPDATE trigger an untouched narrow server patch naturally carries
  -- the current revision in NEW. A full-row write carries the base revision
  -- it read. Any different value is stale or forged and must not overwrite a
  -- row the server has since admitted.
  if tg_op = 'UPDATE' and new.sync_revision is distinct from old.sync_revision then
    raise exception 'sync_conflict';
  end if;
  new.sync_revision := nextval('public.sentinel_sync_revision_seq');
  return new;
end;
$$;

revoke execute on function public.sentinel_row_sync_guard() from public, anon, authenticated;

-- ---------- revisions and stale whole-row protection -----------------------
do $$
declare
  t text;
  tables constant text[] := array[
    'sentinel_assets',
    'sentinel_checks',
    'sentinel_watch',
    'sentinel_control_states',
    'sentinel_attestations',
    'sentinel_findings',
    'sentinel_suggestions',
    'sentinel_memories'
  ];
begin
  foreach t in array tables loop
    execute format('alter table public.%I add column if not exists sync_revision bigint', t);
    execute format(
      'update public.%I set sync_revision = nextval(''public.sentinel_sync_revision_seq'') where sync_revision is null',
      t
    );
    execute format('alter table public.%I alter column sync_revision set not null', t);
    execute format('drop trigger if exists %I on public.%I', t || '_sync_guard', t);
    execute format(
      'create trigger %I before insert or update on public.%I for each row execute function public.sentinel_row_sync_guard()',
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
create table if not exists public.sentinel_row_sync_operations (
  org_id uuid not null references public.organizations(id) on delete cascade,
  operation_id uuid not null,
  table_name text not null,
  row_id uuid not null,
  request_fingerprint text not null,
  result jsonb not null,
  created_at timestamptz not null default now(),
  primary key (org_id, operation_id)
);

alter table public.sentinel_row_sync_operations enable row level security;
revoke all on public.sentinel_row_sync_operations from public, anon, authenticated;

-- ---------- atomic compare-and-write admission ------------------------------
create or replace function sentinel_private.sentinel_row_sync_write(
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
    'sentinel_assets',
    'sentinel_checks',
    'sentinel_watch',
    'sentinel_control_states',
    'sentinel_attestations',
    'sentinel_findings',
    'sentinel_suggestions',
    'sentinel_memories'
  ];
  immutable constant text[] := array['id', 'organization_id', 'control_id', 'created_at', 'created_by', 'user_id', 'sync_revision', 'updated_at', '_op_id'];
  v_allowed text[];
  v_input jsonb;
  v_body jsonb;
  v_existing jsonb;
  v_revision bigint;
  v_found boolean;
  v_table_sql text;
  v_key text;
  v_columns text;
  v_values text;
  v_assignments text;
  v_result jsonb;
  v_request_fingerprint text;
  v_receipt_fingerprint text;
  v_member boolean;
  v_admin boolean;
begin
  if p_operation_id is null or p_row_id is null or p_org_id is null
     or p_deleted is null or not (p_table = any(tables)) then
    raise exception 'bad_sync_write' using errcode = '22023';
  end if;
  v_member := public.is_sentinel_member(p_org_id);
  v_admin := public.is_sentinel_admin(p_org_id);
  if auth.uid() is null or not v_member then
    raise exception 'access_denied' using errcode = '42501';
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
  select result, request_fingerprint into v_result, v_receipt_fingerprint
    from public.sentinel_row_sync_operations
   where org_id = p_org_id and operation_id = p_operation_id;
  if found then
    if v_receipt_fingerprint is distinct from v_request_fingerprint then
      raise exception 'key_conflict';
    end if;
    return v_result;
  end if;
  v_existing := null;

  -- Serialize admission for this row. Control state is keyed locally by its
  -- catalogue control; every other row is keyed by id.
  perform pg_advisory_xact_lock(hashtext(p_org_id::text || ':' || p_table || ':' || p_row_id::text));
  v_table_sql := format('public.%I', p_table);
  if p_table = 'sentinel_control_states' then
    execute format('select true, sync_revision, to_jsonb(t) from %s t where control_id = $1 and organization_id = $2 for update', v_table_sql)
      into v_found, v_revision, v_existing
      using p_row_id, p_org_id;
  else
    execute format('select true, sync_revision, to_jsonb(t) from %s t where id = $1 and organization_id = $2 for update', v_table_sql)
      into v_found, v_revision, v_existing
      using p_row_id, p_org_id;
  end if;
  v_found := coalesce(v_found, false);

  if p_deleted then
    if v_found then
      if p_table in ('sentinel_assets', 'sentinel_checks') and not v_admin then
        raise exception 'access_denied' using errcode = '42501';
      end if;
      if p_table = 'sentinel_attestations'
         and not (v_admin or v_existing ->> 'created_by' = auth.uid()::text) then
        raise exception 'access_denied' using errcode = '42501';
      end if;
      if p_table = 'sentinel_memories' and v_existing ->> 'user_id' is distinct from auth.uid()::text then
        raise exception 'access_denied' using errcode = '42501';
      end if;
      if p_table in ('sentinel_control_states', 'sentinel_findings', 'sentinel_suggestions') then
        raise exception 'access_denied' using errcode = '42501';
      end if;
      if p_base_revision is null or v_revision <> p_base_revision then
        raise exception 'sync_conflict';
      end if;
      if p_table = 'sentinel_control_states' then
        execute format('delete from %s where control_id = $1 and organization_id = $2', v_table_sql)
          using p_row_id, p_org_id;
      else
        execute format('delete from %s where id = $1 and organization_id = $2', v_table_sql)
          using p_row_id, p_org_id;
      end if;
    end if;
    -- An absent row means the delete's end state is already established.
    v_revision := coalesce(v_revision, 0);
  else
    if p_body is null or jsonb_typeof(p_body) <> 'object' then
      raise exception 'bad_sync_write' using errcode = '22023';
    end if;
    v_allowed := case p_table
      when 'sentinel_assets' then array['kind', 'identifier', 'criticality', 'stack', 'probe_max_tier', 'probe_ports', 'internal', 'tags', 'note', 'archived_at']
      when 'sentinel_checks' then array['kind', 'title', 'scope', 'params', 'severity', 'enabled', 'cadence', 'template']
      when 'sentinel_watch' then array['kind', 'value', 'min_severity']
      when 'sentinel_control_states' then array['status', 'note']
      when 'sentinel_attestations' then array['asset_id', 'subject', 'claim', 'attested_until', 'note']
      when 'sentinel_findings' then array['status', 'triage_note']
      when 'sentinel_suggestions' then array['status']
      when 'sentinel_memories' then array['kind', 'asset_id', 'text', 'source']
      else array[]::text[]
    end;
    v_input := p_body - 'sync_revision' - 'updated_at' - '_op_id';
    for v_key in select jsonb_object_keys(v_input) loop
      if not (v_key = any(v_allowed) or v_key in ('id', 'organization_id', 'control_id')) then
        raise exception 'bad_sync_write' using errcode = '22023';
      end if;
    end loop;
    select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb)
      into v_body
      from jsonb_each(v_input) e
     where e.key = any(v_allowed);
    v_body := jsonb_set(v_body, '{organization_id}', to_jsonb(p_org_id), true);
    if p_table = 'sentinel_control_states' then
      v_body := jsonb_set(v_body, '{control_id}', to_jsonb(p_row_id), true);
    else
      v_body := jsonb_set(v_body, '{id}', to_jsonb(p_row_id), true);
    end if;
    if p_table in ('sentinel_assets', 'sentinel_checks', 'sentinel_watch', 'sentinel_attestations') then
      v_body := jsonb_set(v_body, '{created_by}', to_jsonb(auth.uid()), true);
    elsif p_table = 'sentinel_memories' then
      v_body := jsonb_set(v_body, '{user_id}', to_jsonb(auth.uid()), true);
    end if;

    if not v_found then
      if p_base_revision is not null or p_table in ('sentinel_findings', 'sentinel_suggestions') then
        raise exception 'sync_conflict';
      end if;
    elsif p_base_revision is null or v_revision <> p_base_revision then
      raise exception 'sync_conflict';
    end if;
    if p_table = 'sentinel_control_states' and not v_admin then
      raise exception 'access_denied' using errcode = '42501';
    end if;
    if p_table = 'sentinel_memories' and v_found and v_existing ->> 'user_id' is distinct from auth.uid()::text then
      raise exception 'access_denied' using errcode = '42501';
    end if;

    -- Member rules in the estate guards key off auth.uid(), not the RPC's
    -- owner role. Mark this transaction as a member write before the row SQL.
    perform set_config('sentinel.member_write', 'on', true);
    select string_agg(quote_ident(k) || ' = x.' || quote_ident(k), ', ' order by k)
      into v_assignments
      from jsonb_object_keys(v_body) k
     where not (k = any(immutable));
    if v_found then
      if v_assignments is null then
        raise exception 'bad_sync_write' using errcode = '22023';
      end if;
      if p_table = 'sentinel_control_states' then
        execute format(
          'update %s t set %s from jsonb_populate_record(null::%s, $1) x where t.control_id = $2 and t.organization_id = $3 returning t.sync_revision',
          v_table_sql, v_assignments, v_table_sql
        ) into v_revision using v_body, p_row_id, p_org_id;
      else
        execute format(
          'update %s t set %s from jsonb_populate_record(null::%s, $1) x where t.id = $2 and t.organization_id = $3 returning t.sync_revision',
          v_table_sql, v_assignments, v_table_sql
        ) into v_revision using v_body, p_row_id, p_org_id;
      end if;
    else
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
  insert into public.sentinel_row_sync_operations (org_id, operation_id, table_name, row_id, request_fingerprint, result)
  values (p_org_id, p_operation_id, p_table, p_row_id, v_request_fingerprint, v_result);
  return v_result;
end;
$$;

revoke all on function sentinel_private.sentinel_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb, boolean)
  from public, anon, authenticated, service_role;
grant execute on function sentinel_private.sentinel_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb, boolean)
  to authenticated;

create or replace function public.sentinel_row_sync_write(
  p_operation_id uuid,
  p_table text,
  p_row_id uuid,
  p_org_id uuid,
  p_base_revision bigint,
  p_body jsonb,
  p_deleted boolean
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_row_sync_write(
    p_operation_id, p_table, p_row_id, p_org_id, p_base_revision, p_body, p_deleted);
end;
$$;

revoke all on function public.sentinel_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb, boolean)
  from public, anon, authenticated, service_role;
grant execute on function public.sentinel_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb, boolean)
  to authenticated;

comment on function public.sentinel_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb, boolean) is
  'Atomic operation-identified compare-and-write admission for mutable Sentinel estate rows.';

commit;
