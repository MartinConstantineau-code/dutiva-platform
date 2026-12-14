-- Server-ordered, idempotent check-in admission. Content and day modes are
-- independent client queues, so each operation carries its own durable
-- identity. A mode-only row is deleted when the mode is cleared; no other
-- member hard delete is part of the product.
begin;

alter table public.portal_member_sync_operations
  drop constraint if exists portal_member_sync_operations_coll_check;
alter table public.portal_member_sync_operations
  add constraint portal_member_sync_operations_coll_check
  check (coll in (
    'portal_journal_entries',
    'portal_health_items',
    'portal_habits',
    'portal_habit_logs',
    'portal_checkins'
  ));

alter table public.portal_checkins
  add column if not exists sync_revision bigint;
update public.portal_checkins
   set sync_revision = nextval('public.portal_sync_revision_seq')
 where sync_revision is null;
alter table public.portal_checkins
  alter column sync_revision set not null;

drop trigger if exists portal_checkins_sync_stamp on public.portal_checkins;
create trigger portal_checkins_sync_stamp
  before insert or update on public.portal_checkins
  for each row execute function public.portal_member_row_sync_stamp();

-- A check-in's product lifecycle has no member hard delete. The narrow
-- mode-only cleanup and service-mediated erasure are the exceptions.
create or replace function public.portal_checkins_no_member_hard_delete()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if auth.uid() is not null
     and coalesce(current_setting('portal.allow_checkin_delete', true), '') <> 'on' then
    raise exception 'checkin_delete_denied' using errcode = '42501';
  end if;
  return old;
end;
$$;

drop trigger if exists portal_checkins_no_member_hard_delete on public.portal_checkins;
create trigger portal_checkins_no_member_hard_delete
  before delete on public.portal_checkins
  for each row execute function public.portal_checkins_no_member_hard_delete();

create or replace function public.portal_checkin_sync_write(
  p_operation_id uuid,
  p_day date,
  p_mood integer,
  p_energy integer,
  p_sensory_load integer,
  p_mira_reads boolean,
  p_note text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_existing jsonb;
  v_revision bigint;
  v_checkin_id uuid;
  v_result jsonb;
  v_mode text;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_day is null or p_mira_reads is null then
    raise exception 'bad_checkin_sync_write' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  select result into v_existing
    from public.portal_member_sync_operations
   where user_id = v_user and operation_id = p_operation_id;
  if found then
    return v_existing;
  end if;

  if (p_mood is not null and p_mood not between 1 and 5)
     or (p_energy is not null and p_energy not between 1 and 5)
     or (p_sensory_load is not null and p_sensory_load not between 1 and 5) then
    raise exception 'bad_checkin' using errcode = '22023';
  end if;

  select day_mode into v_mode
    from public.portal_checkins
   where user_id = v_user and day = p_day;
  if p_mood is null and p_energy is null and p_sensory_load is null
     and nullif(btrim(p_note), '') is null and v_mode is null then
    raise exception 'bad_checkin' using errcode = '22023';
  end if;

  insert into public.portal_checkins (
    user_id, day, mood, energy, sensory_load, mira_reads, note
  ) values (
    v_user, p_day, p_mood, p_energy, p_sensory_load, p_mira_reads,
    nullif(btrim(p_note), '')
  )
  on conflict (user_id, day) do update set
    mood = excluded.mood,
    energy = excluded.energy,
    sensory_load = excluded.sensory_load,
    mira_reads = excluded.mira_reads,
    note = excluded.note
  returning id, sync_revision into v_checkin_id, v_revision;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'checkin_id', v_checkin_id,
    'day', p_day
  );
  insert into public.portal_member_sync_operations (user_id, operation_id, coll, row_id, result)
  values (v_user, p_operation_id, 'portal_checkins', p_day::text, v_result);
  return v_result;
end;
$$;

revoke execute on function public.portal_checkin_sync_write(uuid, date, integer, integer, integer, boolean, text)
  from public, anon, authenticated;
grant execute on function public.portal_checkin_sync_write(uuid, date, integer, integer, integer, boolean, text)
  to authenticated;

create or replace function public.portal_checkin_mode_write(
  p_operation_id uuid,
  p_day date,
  p_mode text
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
  v_has_content boolean;
  v_found boolean;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_day is null then
    raise exception 'bad_checkin_mode_write' using errcode = '22023';
  end if;
  if p_mode is not null and p_mode not in ('full', 'steady', 'low') then
    raise exception 'bad_day_mode' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  select result into v_existing
    from public.portal_member_sync_operations
   where user_id = v_user and operation_id = p_operation_id;
  if found then
    return v_existing;
  end if;

  if p_mode is not null then
    insert into public.portal_checkins (user_id, day, day_mode)
    values (v_user, p_day, p_mode)
    on conflict (user_id, day) do update set
      day_mode = excluded.day_mode
    returning sync_revision into v_revision;
  else
    select true,
           mood is not null or energy is not null or sensory_load is not null
             or nullif(btrim(note), '') is not null
      into v_found, v_has_content
      from public.portal_checkins
     where user_id = v_user and day = p_day;

    if coalesce(v_found, false) and v_has_content then
      update public.portal_checkins
         set day_mode = null
       where user_id = v_user and day = p_day
      returning sync_revision into v_revision;
    elsif coalesce(v_found, false) then
      -- The mode was the only thing on the day. Clearing it leaves no
      -- check-in row at all; this is not a member hard-delete path.
      perform set_config('portal.allow_checkin_delete', 'on', true);
      delete from public.portal_checkins
       where user_id = v_user and day = p_day;
      perform set_config('portal.allow_checkin_delete', '', true);
      v_revision := nextval('public.portal_sync_revision_seq');
    else
      -- Clearing an absent mode is already the intended state.
      v_revision := nextval('public.portal_sync_revision_seq');
    end if;
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'day', p_day,
    'mode', p_mode
  );
  insert into public.portal_member_sync_operations (user_id, operation_id, coll, row_id, result)
  values (v_user, p_operation_id, 'portal_checkins', p_day::text || ':mode', v_result);
  return v_result;
end;
$$;

revoke execute on function public.portal_checkin_mode_write(uuid, date, text)
  from public, anon, authenticated;
grant execute on function public.portal_checkin_mode_write(uuid, date, text)
  to authenticated;

comment on function public.portal_checkin_sync_write(uuid, date, integer, integer, integer, boolean, text) is
  'Atomic idempotent server-ordered check-in content admission; the day mode is preserved.';
comment on function public.portal_checkin_mode_write(uuid, date, text) is
  'Atomic idempotent server-ordered day-mode admission; clearing a mode-only day removes its otherwise empty row.';

commit;
