-- Conditional habit-tick writes on server-issued state revisions.
--
-- A tick is unusual in Wellness because its member-visible fact is physical
-- presence in `portal_habit_logs`: an untick deletes that row. Compare-write
-- safety still needs authority for an intentionally absent tick, so this
-- migration adds `portal_habit_log_states` as synchronization metadata keyed
-- by habit/day. It is select-only to members; the RPC and the legacy-write
-- trigger maintain it atomically with the physical row. It never changes what
-- legacy clients read: a present tick is still exactly a row in
-- `portal_habit_logs`.
--
-- The legacy four-argument RPC remains during client cutover and keeps its
-- historic unconditional behavior, including its exact-receipt fingerprint.
-- The five-argument form is the safe client contract. Changing only the base
-- on a new conditional receipt remains `key_conflict`; an otherwise identical
-- upgraded retry may replay a pre-conditional legacy receipt because that
-- receipt could not contain a base revision.

create table public.portal_habit_log_states (
  habit_id uuid not null references public.portal_habits (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null,
  present boolean not null,
  updated_at timestamptz not null default now(),
  sync_revision bigint not null,
  primary key (habit_id, day)
);

insert into public.portal_habit_log_states
  (habit_id, user_id, day, present, updated_at, sync_revision)
select habit_id, user_id, day, true, updated_at, sync_revision
  from public.portal_habit_logs;

alter table public.portal_habit_log_states enable row level security;
create policy portal_habit_log_states_select_own
  on public.portal_habit_log_states for select to authenticated
  using (user_id = auth.uid());
revoke all on table public.portal_habit_log_states from public, anon, authenticated;
grant select on table public.portal_habit_log_states to authenticated;
comment on table public.portal_habit_log_states is
  'Server synchronization authority for present and intentionally absent habit ticks; not member-editable content.';

create or replace function public.portal_habit_log_state_write(
  p_user_id uuid,
  p_habit_id uuid,
  p_day date,
  p_present boolean
) returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_revision bigint;
begin
  insert into public.portal_habit_log_states as state
    (habit_id, user_id, day, present, updated_at, sync_revision)
  values
    (p_habit_id, p_user_id, p_day, p_present, now(), nextval('public.portal_sync_revision_seq'))
  on conflict (habit_id, day) do update set
    user_id = excluded.user_id,
    present = excluded.present,
    updated_at = case when state.present is distinct from excluded.present
                      then now() else state.updated_at end,
    sync_revision = case when state.present is distinct from excluded.present
                         then nextval('public.portal_sync_revision_seq')
                         else state.sync_revision end
  returning sync_revision into v_revision;
  if v_revision is null then
    raise exception 'habit_tick_state_failed' using errcode = '22023';
  end if;
  return v_revision;
end;
$$;

create or replace function public.portal_habit_log_state_trigger()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    perform public.portal_habit_log_state_write(new.user_id, new.habit_id, new.day, true);
    return new;
  end if;
  perform public.portal_habit_log_state_write(old.user_id, old.habit_id, old.day, false);
  return old;
end;
$$;

drop trigger if exists portal_habit_log_state_trigger on public.portal_habit_logs;
create trigger portal_habit_log_state_trigger
after insert or delete on public.portal_habit_logs
for each row execute function public.portal_habit_log_state_trigger();

create or replace function public.portal_habit_tick_write_impl(
  p_operation_id uuid,
  p_habit_id uuid,
  p_day date,
  p_done boolean,
  p_base_revision bigint,
  p_enforce_base boolean
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_existing jsonb;
  v_request_fingerprint text;
  v_legacy_fingerprint text;
  v_revision bigint;
  v_current bigint;
  v_result jsonb;
  v_row_key text;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_habit_id is null or p_day is null or p_done is null
     or p_enforce_base is null then
    raise exception 'bad_habit_tick_write' using errcode = '22023';
  end if;
  if not exists (
    select 1 from public.portal_habits
     where id = p_habit_id and user_id = v_user
  ) then
    raise exception 'access_denied' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  -- Keep the legacy fingerprint byte-for-byte compatible with receipts
  -- written before conditional writes existed.
  v_legacy_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_habit_tick_write',
    'habit_id', p_habit_id,
    'day', p_day,
    'done', p_done
  ));
  if p_enforce_base then
    v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
      'function', 'portal_habit_tick_write',
      'habit_id', p_habit_id,
      'day', p_day,
      'done', p_done,
      'base_revision', p_base_revision
    ));
  else
    v_request_fingerprint := v_legacy_fingerprint;
  end if;
  v_row_key := p_habit_id::text || ':' || p_day::text;
  v_existing := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_habit_logs', v_row_key,
    case when p_enforce_base then v_legacy_fingerprint end
  );
  if v_existing is not null then
    return v_existing;
  end if;

  -- Independent operations for one member tick state serialize here before
  -- either the compare-write check or the physical/state mutation.
  perform pg_advisory_xact_lock(hashtext(v_user::text || ':member-row:portal_habit_logs:' || v_row_key));
  if p_enforce_base then
    select sync_revision into v_current
      from public.portal_habit_log_states
     where user_id = v_user and habit_id = p_habit_id and day = p_day
     for update;
    if found then
      if p_base_revision is distinct from v_current then
        raise exception 'sync_conflict' using errcode = '22023';
      end if;
    elsif p_base_revision is not null then
      raise exception 'sync_conflict' using errcode = '22023';
    end if;
  end if;

  -- Write authoritative state first; the physical-row trigger then sees the
  -- same state and does not advance the revision a second time. The whole
  -- pair is one transaction, so a physical-write failure rolls both back.
  v_revision := public.portal_habit_log_state_write(v_user, p_habit_id, p_day, p_done);
  if p_done then
    insert into public.portal_habit_logs (habit_id, user_id, day)
    values (p_habit_id, v_user, p_day)
    on conflict (habit_id, day) do nothing;
  else
    delete from public.portal_habit_logs
     where habit_id = p_habit_id and day = p_day and user_id = v_user;
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'habit_id', p_habit_id,
    'day', p_day,
    'done', p_done
  );
  insert into public.portal_member_sync_operations
    (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values
    (v_user, p_operation_id, 'portal_habit_logs', v_row_key, v_request_fingerprint, v_result);
  return v_result;
end;
$$;

-- The pre-conditional four-argument contract remains during client cutover.
create or replace function public.portal_habit_tick_write(
  p_operation_id uuid,
  p_habit_id uuid,
  p_day date,
  p_done boolean
) returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.portal_habit_tick_write_impl(
    p_operation_id, p_habit_id, p_day, p_done, null, false
  );
$$;

-- The conditional client contract.
create or replace function public.portal_habit_tick_write(
  p_operation_id uuid,
  p_habit_id uuid,
  p_day date,
  p_done boolean,
  p_base_revision bigint
) returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.portal_habit_tick_write_impl(
    p_operation_id, p_habit_id, p_day, p_done, p_base_revision, true
  );
$$;

revoke execute on function public.portal_habit_log_state_write(uuid, uuid, date, boolean)
  from public, anon, authenticated;
revoke execute on function public.portal_habit_tick_write_impl(uuid, uuid, date, boolean, bigint, boolean)
  from public, anon, authenticated;
revoke execute on function public.portal_habit_tick_write(uuid, uuid, date, boolean)
  from public, anon, authenticated;
revoke execute on function public.portal_habit_tick_write(uuid, uuid, date, boolean, bigint)
  from public, anon, authenticated;
grant execute on function public.portal_habit_tick_write(uuid, uuid, date, boolean)
  to authenticated;
grant execute on function public.portal_habit_tick_write(uuid, uuid, date, boolean, bigint)
  to authenticated;

comment on function public.portal_habit_tick_write(uuid, uuid, date, boolean) is
  'Legacy unconditional idempotent habit-tick admission during client cutover.';
comment on function public.portal_habit_tick_write(uuid, uuid, date, boolean, bigint) is
  'Conditional habit-tick admission on authoritative present/absent state revision; stale bases are sync_conflict.';
