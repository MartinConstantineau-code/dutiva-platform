-- 0060_charter_confirm_commit — atomic, state-checked stress-edit confirmation.
--
-- Confirmation is a lifecycle commit, not two independent row updates. The
-- state check and row lock make a withdraw that wins first end the operation;
-- a confirm that wins first makes withdraw's own predicate fail. Superseding
-- the version previously in force is committed with the confirmation.

begin;

create or replace function public.invest_charter_confirm_commit(
  p_user_id uuid,
  p_charter_id uuid,
  p_supersedes uuid
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_waiting record;
  v_active record;
  v_active_count integer;
  v_now timestamptz;
begin
  if p_user_id is null
     or not exists (select 1 from public.invest_access where user_id = p_user_id) then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_charter_id is null then
    raise exception 'bad_confirm_commit' using errcode = '22023';
  end if;

  -- The same Charter lifecycle lock as draft admission and signing. The row
  -- lock below is what arbitrates confirm/withdraw ordering; this broader
  -- lock keeps every lifecycle transition in one ordering domain.
  perform pg_advisory_xact_lock(hashtext(p_user_id::text || ':invest_charter_draft'));
  v_now := clock_timestamp();

  select id, status, stress_edit, effective_at, confirmed_at into v_waiting
    from public.invest_charters
   where user_id = p_user_id and id = p_charter_id
   for update;
  if not found
     or v_waiting.status <> 'signed'
     or not v_waiting.stress_edit
     or v_waiting.confirmed_at is not null then
    raise exception 'nothing_waiting';
  end if;
  if v_waiting.effective_at is not null and v_waiting.effective_at > v_now then
    raise exception 'still_waiting';
  end if;

  -- The edge names the active version it read, but the database owns the
  -- lifecycle invariant: exactly that one active row may be superseded. A
  -- missing, wrong or ambiguous answer fails closed rather than leaving two
  -- versions in force.
  select count(*) into v_active_count
    from public.invest_charters
   where user_id = p_user_id
     and id <> p_charter_id
     and status = 'signed'
     and (not stress_edit or confirmed_at is not null);
  if v_active_count > 1 then
    raise exception 'sync_conflict';
  end if;
  if v_active_count = 0 then
    if p_supersedes is not null then
      raise exception 'sync_conflict';
    end if;
  else
    select id into v_active
      from public.invest_charters
     where user_id = p_user_id
       and id <> p_charter_id
       and status = 'signed'
       and (not stress_edit or confirmed_at is not null);
    if p_supersedes is distinct from v_active.id then
      raise exception 'sync_conflict';
    end if;
    update public.invest_charters
       set status = 'superseded'
     where user_id = p_user_id
       and id = v_active.id
       and status = 'signed'
       and (not stress_edit or confirmed_at is not null);
    if not found then
      raise exception 'sync_conflict';
    end if;
  end if;

  update public.invest_charters
     set confirmed_at = v_now
   where user_id = p_user_id
     and id = p_charter_id
     and status = 'signed'
     and stress_edit
     and confirmed_at is null;
  if not found then
    raise exception 'sync_conflict';
  end if;

  return jsonb_build_object(
    'result', 'ok',
    'id', p_charter_id,
    'confirmed_at', v_now
  );
end;
$$;

-- As with signing, this is the service edge function's commit boundary after
-- it has authenticated the member, never a member write path.
revoke execute on function public.invest_charter_confirm_commit(uuid, uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.invest_charter_confirm_commit(uuid, uuid, uuid)
  to service_role;

comment on function public.invest_charter_confirm_commit(uuid, uuid, uuid) is
  'Atomic state-checked confirmation of a waiting Charter stress edit.';

commit;
