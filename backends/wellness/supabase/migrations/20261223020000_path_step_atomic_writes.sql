-- Atomic growth-path step writes.
--
-- A step toggle is a transition of the enrolment's current server state, not
-- a replacement array calculated from whatever the device happened to read
-- first. The RPC locks the member's enrolment row, validates that it is the
-- active enrolment and that the position belongs to its path, computes the
-- transition from the locked state, and writes it in the same transaction.
-- Concurrent toggles therefore serialize instead of silently overwriting one
-- another.

create or replace function public.portal_path_step_write(
  p_enrollment_id uuid,
  p_position integer,
  p_done boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := auth.uid();
  v_enrollment public.portal_path_enrollments%rowtype;
  v_next integer[];
  v_total integer;
  v_finished boolean;
  v_result jsonb;
begin
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_enrollment_id is null or p_position is null or p_position < 1 or p_done is null then
    raise exception 'bad_path_step_write' using errcode = '22023';
  end if;

  select * into v_enrollment
    from public.portal_path_enrollments
   where id = p_enrollment_id
     and user_id = v_user
   for update;
  if not found or v_enrollment.status <> 'active' then
    raise exception 'invalid_practice' using errcode = '22023';
  end if;

  if not exists (
    select 1
      from public.portal_path_steps
     where path_id = v_enrollment.path_id
       and position = p_position
  ) then
    raise exception 'invalid_practice' using errcode = '22023';
  end if;

  if p_done then
    if not p_position = any(v_enrollment.done_positions) then
      v_next := array_append(v_enrollment.done_positions, p_position);
    else
      v_next := v_enrollment.done_positions;
    end if;
  else
    v_next := array_remove(v_enrollment.done_positions, p_position);
  end if;

  select coalesce(array_agg(distinct position order by position), '{}'::integer[])
    into v_next
    from unnest(v_next) as positions(position);

  select count(*) into v_total
    from public.portal_path_steps
   where path_id = v_enrollment.path_id;

  v_finished := v_total > 0 and not exists (
    select 1
      from generate_series(1, v_total) as needed(position)
     where not (needed.position = any(v_next))
  );

  update public.portal_path_enrollments
     set done_positions = v_next,
         status = case when v_finished then 'finished' else 'active' end,
         finished_at = case when v_finished then now() else null end,
         updated_at = now()
   where id = v_enrollment.id
   returning jsonb_build_object(
     'id', id,
     'status', status,
     'done_positions', done_positions,
     'finished_at', finished_at,
     'updated_at', updated_at
   ) into v_result;

  if v_result is null then
    raise exception 'path_step_write_failed' using errcode = '22023';
  end if;
  return v_result;
end;
$$;

revoke all on function public.portal_path_step_write(uuid, integer, boolean)
  from public, anon;
grant execute on function public.portal_path_step_write(uuid, integer, boolean)
  to authenticated;

comment on function public.portal_path_step_write(uuid, integer, boolean) is
  'Atomic server transition for one active growth-path step: lock the member enrolment, validate the step, merge the toggle into current server state and finish the path when every required position is done.';
