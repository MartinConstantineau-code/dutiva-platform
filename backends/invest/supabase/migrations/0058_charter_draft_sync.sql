-- 0058_charter_draft_sync — server-authoritative Charter draft writes.
--
-- A draft is one mutable document shared by the holder's devices. Direct
-- PostgREST writes were whole-row last-writer-wins: a device saving a body
-- read before another device's save silently replaced it. Admission is now
-- one RPC with a server-owned revision and a durable exact-operation receipt.
begin;

alter table public.invest_charters
  add column if not exists sync_revision bigint;

update public.invest_charters
   set sync_revision = nextval('public.invest_sync_revision_seq')
 where sync_revision is null;

alter table public.invest_charters
  alter column sync_revision set not null;

create or replace function public.invest_charter_sync_stamp()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- Server ordering, never a device clock or caller-supplied value. This
  -- trigger also covers the server's own signing/evaluation transitions.
  new.sync_revision := nextval('public.invest_sync_revision_seq');
  return new;
end;
$$;

drop trigger if exists invest_charters_sync_stamp on public.invest_charters;
create trigger invest_charters_sync_stamp
  before insert or update on public.invest_charters
  for each row execute function public.invest_charter_sync_stamp();

create table if not exists public.invest_charter_draft_operations (
  user_id uuid not null references auth.users (id) on delete cascade,
  operation_id uuid not null,
  request jsonb not null,
  result jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, operation_id)
);

alter table public.invest_charter_draft_operations enable row level security;
revoke all on public.invest_charter_draft_operations from public, anon, authenticated, service_role;

-- Direct member writes are retired. Reading stays member-scoped; creation,
-- editing and discarding the one draft go through the admission RPC.
drop policy if exists invest_charters_draft_write on public.invest_charters;
drop policy if exists invest_charters_draft_update on public.invest_charters;
drop policy if exists invest_charters_draft_delete on public.invest_charters;

create or replace function public.invest_charter_draft_sync_write(
  p_operation_id uuid,
  p_draft_id uuid,
  p_base_revision bigint,
  p_body jsonb,
  p_op text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_request jsonb;
  v_old record;
  v_draft record;
  v_id uuid;
  v_revision bigint;
  v_result jsonb;
begin
  v_user := auth.uid();
  if v_user is null or not public.invest_has_access() then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null
     or p_op not in ('upsert', 'delete')
     or jsonb_typeof(coalesce(p_body, 'null'::jsonb)) is distinct from 'object'
     or (p_op = 'delete' and p_body <> '{}'::jsonb)
     or (p_op = 'delete' and (p_draft_id is null or p_base_revision is null))
     or (p_op = 'upsert' and p_draft_id is null and p_base_revision is not null)
     or (p_op = 'upsert' and p_draft_id is not null and p_base_revision is null) then
    raise exception 'bad_sync_write' using errcode = '22023';
  end if;

  -- The holder has exactly one draft. Serialize its lifecycle so create,
  -- compare-write, sign preparation and delete cannot interleave half seen.
  perform pg_advisory_xact_lock(hashtext(v_user::text || ':invest_charter_draft'));

  v_request := jsonb_build_object(
    'draft_id', p_draft_id,
    'base_revision', p_base_revision,
    'body', p_body,
    'op', p_op
  );
  select request, result into v_old
    from public.invest_charter_draft_operations
   where user_id = v_user and operation_id = p_operation_id;
  if found then
    if v_old.request <> v_request then
      raise exception 'key_conflict';
    end if;
    return v_old.result;
  end if;

  if p_op = 'upsert' and p_draft_id is null then
    if exists (
      select 1 from public.invest_charters
       where user_id = v_user and status = 'draft'
    ) then
      raise exception 'sync_conflict';
    end if;
    insert into public.invest_charters (user_id, status, body)
    values (v_user, 'draft', p_body)
    returning id, sync_revision into v_id, v_revision;
  elsif p_op = 'upsert' then
    select id, sync_revision into v_draft
      from public.invest_charters
     where user_id = v_user and id = p_draft_id and status = 'draft'
     for update;
    if not found or v_draft.sync_revision is distinct from p_base_revision then
      raise exception 'sync_conflict';
    end if;
    update public.invest_charters
       set body = p_body
     where id = p_draft_id and user_id = v_user and status = 'draft'
    returning id, sync_revision into v_id, v_revision;
  else
    select id, sync_revision into v_draft
      from public.invest_charters
     where user_id = v_user and id = p_draft_id and status = 'draft'
     for update;
    if not found or v_draft.sync_revision is distinct from p_base_revision then
      raise exception 'sync_conflict';
    end if;
    delete from public.invest_charters
     where id = p_draft_id and user_id = v_user and status = 'draft'
    returning id, sync_revision into v_id, v_revision;
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'id', v_id,
    'revision', v_revision,
    'deleted', p_op = 'delete'
  );
  insert into public.invest_charter_draft_operations
    (user_id, operation_id, request, result)
  values (v_user, p_operation_id, v_request, v_result);
  return v_result;
end;
$$;

revoke execute on function public.invest_charter_draft_sync_write(uuid, uuid, bigint, jsonb, text)
  from public, anon, service_role;
grant execute on function public.invest_charter_draft_sync_write(uuid, uuid, bigint, jsonb, text)
  to authenticated;

comment on function public.invest_charter_draft_sync_write(uuid, uuid, bigint, jsonb, text) is
  'Atomic idempotent compare-and-write admission for the holder''s one Charter draft.';

commit;
