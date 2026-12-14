/* 0016_ops_row_sync — server-authoritative admission for collaborative rows.

   Direct PostgREST upserts, patches and deletes could not tell a retry from
   a stale overwrite: two members could edit the same row and the later whole-row
   write silently erased the first. Mutable organization rows now carry a
   server-owned revision. Every member insert, update or delete goes through one
   compare-and-write RPC that locks the durable operation receipt and the row in
   one transaction, proves the caller's base revision, applies the existing
   lifecycle triggers, and records an exact replay receipt. A deleted key is
   tombstoned so a later insert cannot resurrect it as a new row. */

begin;

create schema if not exists ops_private;
revoke all on schema ops_private from public, anon;
grant usage on schema ops_private to authenticated, service_role;

create sequence if not exists public.ops_sync_revision_seq;
revoke all on sequence public.ops_sync_revision_seq from public, anon, authenticated, service_role;

create table if not exists ops_private.ops_row_sync_operations (
  user_id uuid not null references auth.users(id) on delete cascade,
  operation_id uuid not null,
  table_name text not null,
  row_id uuid not null,
  organization_id uuid not null,
  request_fingerprint text not null,
  result jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, operation_id)
);
revoke all on ops_private.ops_row_sync_operations from public, anon, authenticated, service_role;

create table if not exists ops_private.ops_row_sync_tombstones (
  table_name text not null,
  row_id uuid not null,
  organization_id uuid not null,
  deleted_by uuid references auth.users(id) on delete set null,
  deleted_at timestamptz not null default now(),
  primary key (table_name, row_id)
);
revoke all on ops_private.ops_row_sync_tombstones from public, anon, authenticated, service_role;

create or replace function public.ops_row_sync_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- The revision is the server's admission order for client-mutable facts,
  -- never a value supplied by the row writer. A document version's nested
  -- pointer update is server-owned and independent of those facts; counting it
  -- as a client base revision would make the document's own deferred status
  -- transition impossible without weakening conflict detection elsewhere. The
  -- same is true of the server RPC's position-only plan-step reordering.
  if tg_op = 'UPDATE'
     and ((tg_table_name = 'documents'
           and pg_trigger_depth() > 1
           and ((((to_jsonb(new) - 'current_version_id') - 'content_hash') - 'updated_at') - 'sync_revision')
             = ((((to_jsonb(old) - 'current_version_id') - 'content_hash') - 'updated_at') - 'sync_revision'))
          or (tg_table_name = 'plan_steps'
              and (((to_jsonb(new) - 'position') - 'updated_at') - 'sync_revision')
                = (((to_jsonb(old) - 'position') - 'updated_at') - 'sync_revision'))) then
    new.sync_revision := old.sync_revision;
  else
    new.sync_revision := nextval('public.ops_sync_revision_seq');
  end if;
  return new;
end;
$$;


do $$
declare
  t text;
  tables constant text[] := array[
    'crm_companies','crm_contacts','crm_opportunities','crm_activities','comms_drafts','comms_log',
    'tasks','plans','plan_steps','workflows','approvals',
    'documents','document_links','knowledge_entries',
    'finance_entities','finance_parties','finance_accounts','finance_movements','finance_deals',
    'finance_commitments','finance_capital_calls','finance_holdings','finance_decisions',
    'gov_records','gov_decisions','gov_officers','gov_shareholders','gov_filings',
    'notifications'
  ];
begin
  foreach t in array tables loop
    execute format('alter table public.%I add column if not exists sync_revision bigint', t);
    execute format(
      'update public.%I set sync_revision = nextval(''public.ops_sync_revision_seq'') where sync_revision is null',
      t
    );
    execute format('alter table public.%I alter column sync_revision set not null', t);
    execute format('drop trigger if exists %I on public.%I', t || '_sync_guard', t);
    execute format(
      'create trigger %I before insert or update on public.%I for each row execute function public.ops_row_sync_guard()',
      t || '_sync_guard', t
    );
  end loop;
end $$;

-- Close the broad direct mutation surface for rows admitted through the RPC.
-- Reads stay exactly as before; server-defined RPCs and the service role keep
-- their existing write paths. document_versions remains insert-only and is
-- handled by its immutable exact-replay path, while workflow_runs and the audit
-- trail were never member-writable.
do $$
declare
  t text;
  tables constant text[] := array[
    'crm_companies','crm_contacts','crm_opportunities','crm_activities','comms_drafts','comms_log',
    'tasks','plans','plan_steps','workflows','approvals',
    'documents','document_links','knowledge_entries',
    'finance_entities','finance_parties','finance_accounts','finance_movements','finance_deals',
    'finance_commitments','finance_capital_calls','finance_holdings','finance_decisions',
    'gov_records','gov_decisions','gov_officers','gov_shareholders','gov_filings'
  ];
begin
  foreach t in array tables loop
    execute format('drop policy if exists "Members write" on public.%I', t);
    execute format('drop policy if exists "Members edit" on public.%I', t);
    execute format('drop policy if exists "Managers delete" on public.%I', t);
    execute format('revoke insert, update, delete on public.%I from authenticated', t);
  end loop;
end $$;

-- The admission revision is server metadata, not a member-facing fact in the
-- audit trail. Keep the rest of migration 0002's audit shape unchanged.
create or replace function public.ops_audit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
  v_old jsonb;
  v_org uuid;
  v_changed text[];
  v_detail jsonb := '{}'::jsonb;
  v_k text;
begin
  v_org := case when tg_table_name = 'organizations' then (v_row ->> 'id')::uuid
                else (v_row ->> 'organization_id')::uuid end;
  if tg_op = 'UPDATE' then
    v_old := to_jsonb(old);
    select coalesce(array_agg(k order by k), '{}') into v_changed
      from jsonb_object_keys(v_row) k
     where k not in ('updated_at', 'sync_revision') and (v_row -> k) is distinct from (v_old -> k);
    if cardinality(v_changed) = 0 then
      return null;
    end if;
    v_detail := jsonb_build_object('changed', to_jsonb(v_changed));
    foreach v_k in array array['status','stage','role'] loop
      if v_k = any (v_changed) then
        v_detail := v_detail || jsonb_build_object(v_k,
          jsonb_build_object('from', v_old -> v_k, 'to', v_row -> v_k));
      end if;
    end loop;
  end if;
  if not exists (select 1 from public.organizations where id = v_org) then
    return null;
  end if;
  insert into public.audit_events (organization_id, actor_user_id, action, entity_type, entity_id, detail)
  values (v_org, auth.uid(), lower(tg_op), tg_table_name, (v_row ->> 'id')::uuid, v_detail);
  return null;
end;
$$;

drop policy if exists "A member marks their notifications read" on public.notifications;
drop policy if exists "A member clears their notifications" on public.notifications;
revoke update, delete on public.notifications from authenticated;

-- Step ordering remains a narrow server RPC rather than a client patch of the
-- ordering column. The function already proves Work write reach before its
-- transaction; making it definer keeps that server path available after the
-- broad member UPDATE grant is closed.
create or replace function public.ops_move_plan_step(p_step uuid, p_position integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org uuid;
  v_plan uuid;
  v_n integer;
begin
  select organization_id, plan_id into v_org, v_plan from public.plan_steps where id = p_step;
  if v_plan is null or not public.can_reach_module(v_org, 'work') then
    return jsonb_build_object('error', 'not_found');
  end if;
  if not public.can_write_module(v_org, 'work') then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  perform 1 from public.plan_steps where plan_id = v_plan order by id for update;
  select count(*)::integer into v_n from public.plan_steps where plan_id = v_plan;
  if p_position is null or p_position < 1 or p_position > v_n then
    return jsonb_build_object('error', 'bad_position');
  end if;
  set constraints public.plan_steps_position_uniq deferred;
  with others as (
    select id, row_number() over (order by position, id)::integer as rn
      from public.plan_steps where plan_id = v_plan and id <> p_step
  ), target as (
    select id, case when rn < p_position then rn else rn + 1 end as pos from others
    union all
    select p_step, p_position
  )
  update public.plan_steps s set position = t.pos
    from target t where s.id = t.id and s.position <> t.pos;
  set constraints public.plan_steps_position_uniq immediate;
  return '{}'::jsonb;
end;
$$;

create or replace function ops_private.ops_sha256_hex(p_value text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_schema text;
  v_out text;
begin
  select n.nspname into v_schema
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'digest' and n.nspname in ('extensions', 'public')
   order by case n.nspname when 'extensions' then 0 else 1 end
   limit 1;
  if v_schema is null then
    raise exception 'bad_sync_write' using errcode = '22023';
  end if;
  execute format('select pg_catalog.encode(%I.digest($1, ''sha256''), ''hex'')', v_schema)
    into v_out using p_value;
  return v_out;
end;
$$;

revoke all on function ops_private.ops_sha256_hex(text) from public, anon, authenticated, service_role;

create or replace function ops_private.ops_row_sync_write(
  p_operation_id uuid,
  p_table text,
  p_row_id uuid,
  p_organization_id uuid,
  p_base_revision bigint,
  p_action text,
  p_body jsonb
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  tables constant text[] := array[
    'crm_companies','crm_contacts','crm_opportunities','crm_activities','comms_drafts','comms_log',
    'tasks','plans','plan_steps','workflows','approvals',
    'documents','document_links','knowledge_entries',
    'finance_entities','finance_parties','finance_accounts','finance_movements','finance_deals',
    'finance_commitments','finance_capital_calls','finance_holdings','finance_decisions',
    'gov_records','gov_decisions','gov_officers','gov_shareholders','gov_filings',
    'notifications'
  ];
  v_user uuid;
  v_existing jsonb;
  v_receipt_fingerprint text;
  v_request_fingerprint text;
  v_revision bigint;
  v_row jsonb;
  v_row_org uuid;
  v_body jsonb;
  v_key text;
  v_forbidden text[];
  v_columns text;
  v_values text;
  v_assignments text;
  v_result jsonb;
  v_modules text[];
  v_module text;
  v_allowed boolean := false;
  v_member uuid;
  v_constraint text;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_row_id is null or p_organization_id is null
     or not (p_table = any(tables))
     or p_action not in ('insert', 'update', 'delete')
     or (p_action <> 'delete' and (p_body is null or jsonb_typeof(p_body) <> 'object')) then
    raise exception 'bad_sync_write' using errcode = '22023';
  end if;

  if p_table = 'notifications' then
    if p_action = 'insert' then
      raise exception 'bad_sync_write' using errcode = '22023';
    end if;
  else
    v_modules := case
      when p_table in ('crm_companies','crm_contacts','crm_opportunities','crm_activities','comms_drafts','comms_log') then array['relationships']
      when p_table in ('tasks','plans','plan_steps','workflows','approvals') then array['work']
      when p_table in ('documents','document_links','knowledge_entries') then array['records']
      when p_table in ('finance_entities','finance_parties') then array['finance','governance']
      when p_table like 'finance\_%' then array['finance']
      else array['governance']
    end;
    foreach v_module in array v_modules loop
      if p_action = 'delete' then
        v_allowed := v_allowed or public.can_delete_module(p_organization_id, v_module);
      else
        v_allowed := v_allowed or public.can_write_module(p_organization_id, v_module);
      end if;
    end loop;
    if not v_allowed then
      raise exception 'access_denied' using errcode = '42501';
    end if;
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  v_body := coalesce(p_body, '{}'::jsonb);
  v_request_fingerprint := ops_private.ops_sha256_hex(
    jsonb_build_object(
      'table', p_table,
      'row_id', p_row_id,
      'organization_id', p_organization_id,
      'base_revision', p_base_revision,
      'action', p_action,
      'body', v_body
    )::text
  );
  select result, request_fingerprint into v_existing, v_receipt_fingerprint
    from ops_private.ops_row_sync_operations
   where user_id = v_user and operation_id = p_operation_id;
  if found then
    if v_receipt_fingerprint is distinct from v_request_fingerprint then
      raise exception 'key_conflict';
    end if;
    return v_existing;
  end if;

  perform pg_advisory_xact_lock(hashtext(p_table || ':' || p_row_id::text));
  execute format('select to_jsonb(t) from public.%I t where id = $1 for update', p_table)
    into v_row using p_row_id;

  if v_row is not null then
    v_row_org := (v_row ->> 'organization_id')::uuid;
    if v_row_org is distinct from p_organization_id then
      raise exception 'access_denied' using errcode = '42501';
    end if;
    if p_table = 'notifications' then
      v_member := public.ops_member_id(p_organization_id);
      if v_member is null or (v_row ->> 'member_id')::uuid is distinct from v_member then
        raise exception 'access_denied' using errcode = '42501';
      end if;
    end if;
    v_revision := (v_row ->> 'sync_revision')::bigint;
    if p_action = 'insert' then
      raise exception 'key_conflict';
    end if;
    if p_base_revision is null or v_revision <> p_base_revision then
      raise exception 'sync_conflict';
    end if;
  else
    if p_action <> 'insert' then
      raise exception 'sync_conflict';
    end if;
    if p_base_revision is not null then
      raise exception 'sync_conflict';
    end if;
    perform 1 from ops_private.ops_row_sync_tombstones
     where table_name = p_table and row_id = p_row_id;
    if found then
      raise exception 'key_conflict';
    end if;
  end if;

  if p_action = 'delete' then
    execute format('delete from public.%I where id = $1', p_table) using p_row_id;
    insert into ops_private.ops_row_sync_tombstones (table_name, row_id, organization_id, deleted_by)
    values (p_table, p_row_id, p_organization_id, v_user)
    on conflict (table_name, row_id) do nothing;
    v_revision := nextval('public.ops_sync_revision_seq');
  else
    v_forbidden := array[
      'sync_revision','created_by','created_at','updated_at','_op_id','_deleted'
    ];
    if p_table = 'finance_commitments' then
      v_forbidden := v_forbidden || array['called'];
    elsif p_table = 'approvals' then
      v_forbidden := v_forbidden || array['requested_by_member_id','decided_by_member_id','decided_at'];
    elsif p_table = 'documents' then
      v_forbidden := v_forbidden || array['current_version_id','content_hash'];
    elsif p_table in ('crm_activities','comms_drafts','finance_decisions') then
      v_forbidden := v_forbidden || array['author_member_id'];
    elsif p_table = 'comms_log' then
      v_forbidden := v_forbidden || array['logged_by_member_id'];
    elsif p_table = 'plans' then
      v_forbidden := v_forbidden || array['activated_at'];
    elsif p_table = 'tasks' then
      v_forbidden := v_forbidden || array['source_type','source_id','recurrence_of'];
    end if;

    v_body := v_body - 'id' - 'organization_id';
    for v_key in select jsonb_object_keys(v_body) loop
      if v_key = any(v_forbidden)
         or (p_table = 'notifications' and v_key <> 'read_at')
         or (p_table = 'approvals' and p_action = 'update' and v_key not in ('status','note'))
         or (p_table = 'plan_steps' and p_action = 'update' and v_key = 'position') then
        raise exception 'bad_sync_write' using errcode = '22023';
      end if;
      perform 1
        from information_schema.columns c
       where c.table_schema = 'public'
         and c.table_name = p_table
         and c.column_name = v_key;
      if not found then
        raise exception 'bad_sync_write' using errcode = '22023';
      end if;
    end loop;

    -- Assistant provenance may be carried unchanged in a full-row write, but a
    -- member cannot mint or rewrite it. The original guard depends on the
    -- authenticated role and therefore does not fire inside this definer RPC;
    -- Helm's own server RPC writes these rows outside this member path.
    if p_table in ('plans','comms_drafts')
       and ((p_action = 'insert' and coalesce(v_body ->> 'origin', 'manual') <> 'manual')
            or (p_action = 'update'
                and v_body ? 'origin'
                and v_body->'origin' is distinct from v_row->'origin')) then
      raise exception 'origin_by_server' using errcode = 'P0001';
    end if;

    v_body := jsonb_set(v_body, '{id}', to_jsonb(p_row_id), true);
    v_body := jsonb_set(v_body, '{organization_id}', to_jsonb(p_organization_id), true);

    if p_action = 'update' then
      select string_agg(quote_ident(k) || ' = x.' || quote_ident(k), ', ' order by k)
        into v_assignments
        from jsonb_object_keys(v_body) k
       where k not in ('id', 'organization_id');
      if v_assignments is null then
        raise exception 'bad_sync_write' using errcode = '22023';
      end if;
      execute format(
        'update public.%I t set %s from jsonb_populate_record(null::public.%I, $1) x where t.id = $2 returning t.sync_revision',
        p_table, v_assignments, p_table
      ) into v_revision using v_body, p_row_id;
    else
      select string_agg(quote_ident(k), ', ' order by k),
             string_agg('x.' || quote_ident(k), ', ' order by k)
        into v_columns, v_values
        from jsonb_object_keys(v_body) k;
      begin
        execute format(
          'insert into public.%I (%s) select %s from jsonb_populate_record(null::public.%I, $1) x returning sync_revision',
          p_table, v_columns, v_values, p_table
        ) into v_revision using v_body;
      exception when unique_violation then
        get stacked diagnostics v_constraint = constraint_name;
        if v_constraint = p_table || '_pkey' then
          raise exception 'key_conflict';
        end if;
        raise;
      end;
    end if;
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'table', p_table,
    'row_id', p_row_id,
    'organization_id', p_organization_id,
    'action', p_action
  );
  insert into ops_private.ops_row_sync_operations
    (user_id, operation_id, table_name, row_id, organization_id, request_fingerprint, result)
  values
    (v_user, p_operation_id, p_table, p_row_id, p_organization_id, v_request_fingerprint, v_result);
  return v_result;
end;
$$;

create or replace function public.ops_row_sync_write(
  p_operation_id uuid,
  p_table text,
  p_row_id uuid,
  p_organization_id uuid,
  p_base_revision bigint,
  p_action text,
  p_body jsonb
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return ops_private.ops_row_sync_write(
    p_operation_id, p_table, p_row_id, p_organization_id, p_base_revision, p_action, p_body);
end;
$$;

revoke execute on function public.ops_row_sync_write(uuid, text, uuid, uuid, bigint, text, jsonb)
  from public, anon;
grant execute on function public.ops_row_sync_write(uuid, text, uuid, uuid, bigint, text, jsonb)
  to authenticated;
revoke all on function ops_private.ops_row_sync_write(uuid, text, uuid, uuid, bigint, text, jsonb)
  from public, anon;
grant execute on function ops_private.ops_row_sync_write(uuid, text, uuid, uuid, bigint, text, jsonb)
  to authenticated;
revoke all on function public.ops_row_sync_guard() from public, anon, authenticated, service_role;

comment on function public.ops_row_sync_write(uuid, text, uuid, uuid, bigint, text, jsonb) is
  'Admits one collaborative Ops row insert, update or delete by exact server revision and durable operation receipt.';

commit;
