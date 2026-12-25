-- Check-in content clears through the conditional upsert.
--
-- 20261221050000 validated an empty content group against the mode already
-- on the row, but its INSERT list omitted day_mode. PostgreSQL checks the
-- proposed INSERT row before applying the ON CONFLICT update, so a valid
-- content clear over a mode-only row violated portal_checkins_something_logged
-- before the conflict update could preserve that mode. Carry the already-read
-- v_mode only in the proposed INSERT row. The update column list is unchanged:
-- content writes never write the independent mode group.

create or replace function public.portal_checkin_sync_write_impl(
  p_operation_id uuid,
  p_day date,
  p_mood integer,
  p_energy integer,
  p_sensory_load integer,
  p_mira_reads boolean,
  p_note text,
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
  v_checkin_id uuid;
  v_result jsonb;
  v_mode text;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_day is null or p_mira_reads is null
     or p_enforce_base is null then
    raise exception 'bad_checkin_sync_write' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  -- Keep the legacy fingerprint byte-for-byte compatible with receipts
  -- written before conditional writes existed.
  v_legacy_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_checkin_sync_write',
    'day', p_day,
    'mood', p_mood,
    'energy', p_energy,
    'sensory_load', p_sensory_load,
    'mira_reads', p_mira_reads,
    'note', p_note
  ));
  if p_enforce_base then
    v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
      'function', 'portal_checkin_sync_write',
      'day', p_day,
      'mood', p_mood,
      'energy', p_energy,
      'sensory_load', p_sensory_load,
      'mira_reads', p_mira_reads,
      'note', p_note,
      'base_revision', p_base_revision
    ));
  else
    v_request_fingerprint := v_legacy_fingerprint;
  end if;
  v_existing := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_checkins', p_day::text,
    case when p_enforce_base then v_legacy_fingerprint end
  );
  if v_existing is not null then
    return v_existing;
  end if;

  if (p_mood is not null and p_mood not between 1 and 5)
     or (p_energy is not null and p_energy not between 1 and 5)
     or (p_sensory_load is not null and p_sensory_load not between 1 and 5) then
    raise exception 'bad_checkin' using errcode = '22023';
  end if;

  -- Content and mode compare independently, but share one physical row and
  -- therefore serialize their admission transactions for that row.
  perform pg_advisory_xact_lock(hashtext(v_user::text || ':member-row:portal_checkins:' || p_day::text));
  if p_enforce_base then
    select content_revision into v_current
      from public.portal_checkin_sync_states
     where user_id = v_user and day = p_day
     for update;
    if found then
      if p_base_revision is distinct from v_current then
        raise exception 'sync_conflict' using errcode = '22023';
      end if;
    elsif p_base_revision is not null then
      raise exception 'sync_conflict' using errcode = '22023';
    end if;
  end if;

  select day_mode into v_mode
    from public.portal_checkins
   where user_id = v_user and day = p_day;
  if p_mood is null and p_energy is null and p_sensory_load is null
     and nullif(btrim(p_note), '') is null and v_mode is null then
    raise exception 'bad_checkin' using errcode = '22023';
  end if;

  perform set_config('portal.skip_checkin_state_trigger', 'on', true);
  insert into public.portal_checkins (
    user_id, day, mood, energy, sensory_load, mira_reads, note, day_mode
  ) values (
    v_user, p_day, p_mood, p_energy, p_sensory_load, p_mira_reads,
    nullif(btrim(p_note), ''), v_mode
  )
  on conflict (user_id, day) do update set
    mood = excluded.mood,
    energy = excluded.energy,
    sensory_load = excluded.sensory_load,
    mira_reads = excluded.mira_reads,
    note = excluded.note
  returning id into v_checkin_id;
  v_revision := public.portal_checkin_content_state_write(v_user, p_day);

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'checkin_id', v_checkin_id,
    'day', p_day
  );
  insert into public.portal_member_sync_operations
    (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values (v_user, p_operation_id, 'portal_checkins', p_day::text, v_request_fingerprint, v_result);
  return v_result;
end;
$$;
