-- Server-authoritative admission for HR's collaboratively written compliance
-- tasks and findings. Workspace members share these rows, so each write carries
-- the server revision it read. A stale base conflicts rather than overwriting
-- a newer decision, and durable operation receipts make lost responses exact.
begin;

create sequence if not exists public.hr_sync_revision_seq;

create or replace function public.hr_row_sync_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- In an UPDATE trigger an omitted revision naturally carries the current
  -- value in NEW. A different caller-supplied value is stale or forged.
  if tg_op = 'UPDATE' and new.sync_revision is distinct from old.sync_revision then
    raise exception 'sync_conflict';
  end if;
  new.sync_revision := nextval('public.hr_sync_revision_seq');
  return new;
end;
$$;

revoke execute on function public.hr_row_sync_guard() from public, anon, authenticated;

do $$
declare
  t text;
  tables constant text[] := array['compliance_tasks', 'compliance_findings'];
begin
  foreach t in array tables loop
    execute format('alter table public.%I add column if not exists sync_revision bigint', t);
    execute format(
      'update public.%I set sync_revision = nextval(''public.hr_sync_revision_seq'') where sync_revision is null',
      t
    );
    execute format('alter table public.%I alter column sync_revision set not null', t);
    execute format('drop trigger if exists %I on public.%I', t || '_sync_guard', t);
    execute format(
      'create trigger %I before insert or update on public.%I for each row execute function public.hr_row_sync_guard()',
      t || '_sync_guard', t
    );
  end loop;
end $$;

-- Collaborative mutation now enters through admission. Service-role server
-- writers are not authenticated members and are unaffected by the revocation.
drop policy if exists "Workspace members can insert compliance findings" on public.compliance_findings;
drop policy if exists "Workspace members can update compliance findings" on public.compliance_findings;
drop policy if exists "Workspace members can delete compliance findings" on public.compliance_findings;
drop policy if exists "Workspace members can insert compliance tasks" on public.compliance_tasks;
drop policy if exists "Workspace members can update compliance tasks" on public.compliance_tasks;
drop policy if exists "Workspace members can delete compliance tasks" on public.compliance_tasks;
revoke insert, update, delete on public.compliance_findings from authenticated;
revoke insert, update, delete on public.compliance_tasks from authenticated;

create or replace function hr_private.hr_row_sync_write(
  p_operation_id uuid,
  p_table text,
  p_row_id uuid,
  p_organization_id uuid,
  p_base_revision bigint,
  p_body jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  tables constant text[] := array['compliance_tasks', 'compliance_findings'];
  v_user uuid;
  v_existing jsonb;
  v_receipt_fingerprint text;
  v_request_fingerprint text;
  v_revision bigint;
  v_row_org uuid;
  v_found boolean;
  v_body jsonb;
  v_table_sql text;
  v_key text;
  v_allowed text[];
  v_columns text;
  v_values text;
  v_assignments text;
  v_result jsonb;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_row_id is null or p_organization_id is null
     or not (p_table = any(tables))
     or p_body is null or jsonb_typeof(p_body) <> 'object' then
    raise exception 'bad_sync_write' using errcode = '22023';
  end if;
  if not public.is_org_workspace_writer(p_organization_id, v_user) then
    raise exception 'access_denied' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  v_request_fingerprint := pg_catalog.encode(extensions.digest(
    jsonb_build_object(
      'table', p_table,
      'row_id', p_row_id,
      'organization_id', p_organization_id,
      'base_revision', p_base_revision,
      'body', p_body
    )::text,
    'sha256'
  ), 'hex');
  select result, request_fingerprint into v_existing, v_receipt_fingerprint
    from hr_private.hr_row_sync_operations
   where user_id = v_user and operation_id = p_operation_id;
  if found then
    if v_receipt_fingerprint is distinct from v_request_fingerprint then
      raise exception 'key_conflict';
    end if;
    return v_existing;
  end if;

  perform pg_advisory_xact_lock(hashtext(p_table || ':' || p_row_id::text));
  v_table_sql := format('public.%I', p_table);
  execute format('select true, sync_revision, organization_id from %s where id = $1 for update', v_table_sql)
    into v_found, v_revision, v_row_org
    using p_row_id;

  if p_table = 'compliance_tasks' then
    v_allowed := array[
      'title','description','jurisdiction','category','priority','status','assigned_to',
      'document_id','due_at','completed_at','metadata'
    ];
  else
    v_allowed := array[
      'title','description','recommendation','severity','category','status','document_id','resolved_at'
    ];
  end if;

  -- Server-owned and server-attribution fields never come from the client.
  v_body := p_body - 'id' - 'organization_id' - 'sync_revision' - 'created_at'
    - 'updated_at' - '_op_id';
  v_body := jsonb_set(v_body, '{id}', to_jsonb(p_row_id), true);
  v_body := jsonb_set(v_body, '{organization_id}', to_jsonb(p_organization_id), true);

  for v_key in select jsonb_object_keys(v_body) loop
    if not (v_key = any(v_allowed) or v_key in ('id', 'organization_id')) then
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

  if coalesce(v_found, false) then
    if v_row_org is distinct from p_organization_id then
      raise exception 'access_denied' using errcode = '42501';
    end if;
    if p_base_revision is null or v_revision <> p_base_revision then
      raise exception 'sync_conflict';
    end if;
    select string_agg(quote_ident(k) || ' = x.' || quote_ident(k), ', ' order by k)
      into v_assignments
      from jsonb_object_keys(v_body) k
     where not (k = any(array['id', 'organization_id']));
    if v_assignments is null then
      raise exception 'bad_sync_write' using errcode = '22023';
    end if;
    execute format(
      'update %s t set %s from jsonb_populate_record(null::%s, $1) x where t.id = $2 returning t.sync_revision',
      v_table_sql, v_assignments, v_table_sql
    ) into v_revision using v_body, p_row_id;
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

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'table', p_table,
    'row_id', p_row_id,
    'organization_id', p_organization_id
  );
  insert into hr_private.hr_row_sync_operations
    (user_id, operation_id, table_name, row_id, request_fingerprint, result)
  values
    (v_user, p_operation_id, p_table, p_row_id, v_request_fingerprint, v_result);
  return v_result;
end;
$$;

create or replace function public.hr_row_sync_write(
  p_operation_id uuid,
  p_table text,
  p_row_id uuid,
  p_organization_id uuid,
  p_base_revision bigint,
  p_body jsonb
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return hr_private.hr_row_sync_write(
    p_operation_id, p_table, p_row_id, p_organization_id, p_base_revision, p_body);
end;
$$;

revoke execute on function public.hr_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb)
  from public, anon;
grant execute on function public.hr_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb)
  to authenticated;
revoke all on function hr_private.hr_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb)
  from public, anon;
grant execute on function hr_private.hr_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb)
  to authenticated;

comment on function public.hr_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb) is
  'Admits one collaborative HR row mutation by exact server revision and durable operation receipt.';

commit;
