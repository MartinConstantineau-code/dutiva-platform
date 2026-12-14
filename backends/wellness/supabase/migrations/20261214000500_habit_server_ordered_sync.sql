-- Server-ordered, idempotent habit and habit-tick admission. Habits keep
-- delete-like archive ordering without making an archive a content tombstone;
-- ticks are naturally re-tickable, so their ordering comes from durable
-- operation receipts rather than permanent tombstones.
begin;

-- ---------- shared receipt ledger widened to composite row keys -------------
alter table public.portal_member_sync_operations
  alter column row_id type text;

alter table public.portal_member_sync_operations
  drop constraint if exists portal_member_sync_operations_coll_check;
alter table public.portal_member_sync_operations
  add constraint portal_member_sync_operations_coll_check
  check (coll in (
    'portal_journal_entries',
    'portal_health_items',
    'portal_habits',
    'portal_habit_logs'
  ));

-- ---------- server-owned ordering -------------------------------------------
alter table public.portal_habits
  add column if not exists sync_revision bigint;
alter table public.portal_habit_logs
  add column if not exists sync_revision bigint;

update public.portal_habits
   set sync_revision = nextval('public.portal_sync_revision_seq')
 where sync_revision is null;
update public.portal_habit_logs
   set sync_revision = nextval('public.portal_sync_revision_seq')
 where sync_revision is null;

alter table public.portal_habits
  alter column sync_revision set not null;
alter table public.portal_habit_logs
  alter column sync_revision set not null;

drop trigger if exists portal_habits_sync_stamp on public.portal_habits;
create trigger portal_habits_sync_stamp
  before insert or update on public.portal_habits
  for each row execute function public.portal_member_row_sync_stamp();

drop trigger if exists portal_habit_logs_sync_stamp on public.portal_habit_logs;
create trigger portal_habit_logs_sync_stamp
  before insert or update on public.portal_habit_logs
  for each row execute function public.portal_member_row_sync_stamp();

-- Removing a habit archives it. A later write may enrich the archived row,
-- but it cannot silently make it live again.
create or replace function public.portal_habits_no_reopen()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if old.archived_at is not null and new.archived_at is null then
    raise exception 'habit_archived' using errcode = '22023';
  end if;
  return new;
end;
$$;

drop trigger if exists portal_habits_no_reopen on public.portal_habits;
create trigger portal_habits_no_reopen
  before update on public.portal_habits
  for each row execute function public.portal_habits_no_reopen();

-- Product removal is archival, never a member hard delete. Erasure runs
-- through the service-only function without an authenticated member JWT;
-- direct member hard deletes fail loudly rather than erasing the archive
-- ordering state a late idempotent retry is measured against.
create or replace function public.portal_habits_no_member_hard_delete()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if auth.uid() is not null then
    raise exception 'habit_delete_denied' using errcode = '42501';
  end if;
  return old;
end;
$$;

drop trigger if exists portal_habits_no_member_hard_delete on public.portal_habits;
create trigger portal_habits_no_member_hard_delete
  before delete on public.portal_habits
  for each row execute function public.portal_habits_no_member_hard_delete();

-- ---------- atomic habit admission -------------------------------------------
create or replace function public.portal_habit_sync_write(
  p_operation_id uuid,
  p_habit_id uuid,
  p_name text,
  p_small_version text,
  p_sort_order integer,
  p_created_at timestamptz,
  p_archived_at timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_existing jsonb;
  v_revision bigint;
  v_result jsonb;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_habit_id is null then
    raise exception 'bad_habit_sync_write' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  select result into v_existing
    from public.portal_member_sync_operations
   where user_id = v_user and operation_id = p_operation_id;
  if found then
    return v_existing;
  end if;

  if p_name is null or btrim(p_name) = '' or char_length(p_name) > 200
     or (p_small_version is not null and char_length(p_small_version) > 200)
     or p_sort_order is null then
    raise exception 'bad_habit' using errcode = '22023';
  end if;

  insert into public.portal_habits (
    id, user_id, name, small_version, sort_order, created_at, archived_at
  ) values (
    p_habit_id, v_user, btrim(p_name), nullif(btrim(p_small_version), ''),
    p_sort_order, coalesce(p_created_at, now()), p_archived_at
  )
  on conflict (id) do update set
    name = excluded.name,
    small_version = excluded.small_version,
    sort_order = excluded.sort_order,
    archived_at = excluded.archived_at
    where public.portal_habits.user_id = v_user
  returning sync_revision into v_revision;

  if v_revision is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'habit_id', p_habit_id
  );
  insert into public.portal_member_sync_operations (user_id, operation_id, coll, row_id, result)
  values (v_user, p_operation_id, 'portal_habits', p_habit_id::text, v_result);
  return v_result;
end;
$$;

revoke execute on function public.portal_habit_sync_write(uuid, uuid, text, text, integer, timestamptz, timestamptz)
  from public, anon, authenticated;
grant execute on function public.portal_habit_sync_write(uuid, uuid, text, text, integer, timestamptz, timestamptz)
  to authenticated;

-- ---------- atomic tick admission --------------------------------------------
create or replace function public.portal_habit_tick_write(
  p_operation_id uuid,
  p_habit_id uuid,
  p_day date,
  p_done boolean
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_existing jsonb;
  v_revision bigint;
  v_result jsonb;
  v_row_key text;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_habit_id is null or p_day is null or p_done is null then
    raise exception 'bad_habit_tick_write' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  select result into v_existing
    from public.portal_member_sync_operations
   where user_id = v_user and operation_id = p_operation_id;
  if found then
    return v_existing;
  end if;

  if not exists (
    select 1 from public.portal_habits
     where id = p_habit_id and user_id = v_user
  ) then
    raise exception 'access_denied' using errcode = '42501';
  end if;

  v_row_key := p_habit_id::text || ':' || p_day::text;
  if p_done then
    insert into public.portal_habit_logs (habit_id, user_id, day)
    values (p_habit_id, v_user, p_day)
    on conflict (habit_id, day) do update set
      user_id = public.portal_habit_logs.user_id
    returning sync_revision into v_revision;
  else
    delete from public.portal_habit_logs
     where habit_id = p_habit_id and day = p_day and user_id = v_user;
    -- An absent tick is the intended state too. The operation still needs
    -- a server-ordered receipt even when there was no row left to delete.
    v_revision := nextval('public.portal_sync_revision_seq');
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'habit_id', p_habit_id,
    'day', p_day,
    'done', p_done
  );
  insert into public.portal_member_sync_operations (user_id, operation_id, coll, row_id, result)
  values (v_user, p_operation_id, 'portal_habit_logs', v_row_key, v_result);
  return v_result;
end;
$$;

revoke execute on function public.portal_habit_tick_write(uuid, uuid, date, boolean)
  from public, anon, authenticated;
grant execute on function public.portal_habit_tick_write(uuid, uuid, date, boolean)
  to authenticated;

comment on function public.portal_habit_sync_write(uuid, uuid, text, text, integer, timestamptz, timestamptz) is
  'Atomic idempotent server-ordered habit upsert admission; archived habits cannot be silently reopened.';
comment on function public.portal_habit_tick_write(uuid, uuid, date, boolean) is
  'Atomic idempotent server-ordered habit tick/untick admission; a later tick intentionally remains possible after an untick.';

commit;
