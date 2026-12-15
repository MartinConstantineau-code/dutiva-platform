-- 0061_charter_lifecycle_receipts — durable exact retries for lifecycle actions.
--
-- A lifecycle action commits its database effect and its receipt in one
-- transaction. The receipt's request is the client-owned mutation input; the
-- server-computed verdict facts are commit data, not a new mutation identity.
-- Replaying the same operation returns the committed response even after the
-- draft/row can no longer pass the action's first-time precondition.

begin;

create table if not exists public.invest_charter_lifecycle_operations (
  user_id uuid not null references auth.users (id) on delete cascade,
  operation_id uuid not null,
  action text not null check (action in ('sign', 'confirm', 'withdraw', 'answer')),
  request jsonb not null,
  result jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, operation_id)
);

alter table public.invest_charter_lifecycle_operations enable row level security;
revoke all on public.invest_charter_lifecycle_operations
  from public, anon, authenticated, service_role;

-- Fast replay lookup used by the edge before first-time preconditions such as
-- "the draft exists". Those preconditions are false after a successful commit,
-- exactly when a retry most needs the durable receipt.
create or replace function public.invest_charter_lifecycle_replay(
  p_user_id uuid,
  p_operation_id uuid,
  p_action text,
  p_client jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old record;
begin
  if p_user_id is null
     or not exists (select 1 from public.invest_access where user_id = p_user_id) then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  select action, request, result into v_old
    from public.invest_charter_lifecycle_operations
   where user_id = p_user_id and operation_id = p_operation_id;
  if not found then
    return null;
  end if;
  if v_old.action <> p_action
     or v_old.request -> 'client' is distinct from p_client then
    raise exception 'key_conflict';
  end if;
  return v_old.result;
end;
$$;

create or replace function public.invest_charter_lifecycle_commit(
  p_user_id uuid,
  p_operation_id uuid,
  p_action text,
  p_request jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_client jsonb;
  v_commit jsonb;
  v_existing jsonb;
  v_draft record;
  v_waiting record;
  v_active record;
  v_active_count integer;
  v_decision record;
  v_revision bigint;
  v_now timestamptz;
  v_result jsonb;
  v_draft_id uuid;
  v_charter_id uuid;
  v_supersedes uuid;
  v_decision_id uuid;
  v_base_revision bigint;
  v_body jsonb;
  v_final_body jsonb;
  v_version integer;
  v_signed_at timestamptz;
  v_effective_at timestamptz;
  v_last_evaluated_at timestamptz;
begin
  if p_user_id is null
     or not exists (select 1 from public.invest_access where user_id = p_user_id) then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null
     or p_action not in ('sign', 'confirm', 'withdraw', 'answer')
     or jsonb_typeof(coalesce(p_request, 'null'::jsonb)) is distinct from 'object'
     or jsonb_typeof(p_request -> 'client') is distinct from 'object'
     or jsonb_typeof(p_request -> 'commit') is distinct from 'object' then
    raise exception 'bad_lifecycle_commit' using errcode = '22023';
  end if;

  -- One lifecycle ordering domain. Besides serializing the state transitions,
  -- this makes the receipt check and insert atomic with respect to a duplicate
  -- retry racing the first attempt.
  perform pg_advisory_xact_lock(hashtext(p_user_id::text || ':invest_charter_draft'));
  v_now := clock_timestamp();
  v_client := p_request -> 'client';
  v_commit := p_request -> 'commit';

  v_existing := public.invest_charter_lifecycle_replay(
    p_user_id, p_operation_id, p_action, v_client
  );
  if v_existing is not null then
    return v_existing;
  end if;

  if p_action = 'sign' then
    v_draft_id := nullif(v_client ->> 'draftId', '')::uuid;
    v_base_revision := nullif(v_client ->> 'baseRevision', '')::bigint;
    v_body := v_client -> 'body';
    v_final_body := v_commit -> 'finalBody';
    v_version := nullif(v_commit ->> 'version', '')::integer;
    v_signed_at := nullif(v_commit ->> 'signedAt', '')::timestamptz;
    v_effective_at := nullif(v_commit ->> 'effectiveAt', '')::timestamptz;
    v_last_evaluated_at := nullif(v_commit ->> 'lastEvaluatedAt', '')::timestamptz;
    v_supersedes := nullif(v_commit ->> 'supersedes', '')::uuid;
    if v_draft_id is null
       or v_base_revision is null
       or jsonb_typeof(coalesce(v_body, 'null'::jsonb)) is distinct from 'object'
       or jsonb_typeof(coalesce(v_final_body, 'null'::jsonb)) is distinct from 'object'
       or v_version is null or v_version < 1
       or nullif(v_commit ->> 'rulesPack', '') is null
       or v_signed_at is null
       or nullif(v_commit ->> 'signedName', '') is null
       or (v_commit ->> 'stressEdit') is null
       or ((v_commit ->> 'reviewWhat' is null) <> (v_commit ->> 'reviewWhy' is null))
       or ((v_commit ->> 'reviewWhat' is null)
           <> coalesce(v_commit -> 'reviewPayload' = 'null'::jsonb, v_commit -> 'reviewPayload' is null))
       or (v_commit -> 'reviewPayload' is not null
           and v_commit -> 'reviewPayload' <> 'null'::jsonb
           and jsonb_typeof(v_commit -> 'reviewPayload') is distinct from 'object') then
      raise exception 'bad_sign_commit' using errcode = '22023';
    end if;

    select id, body, sync_revision into v_draft
      from public.invest_charters
     where user_id = p_user_id and id = v_draft_id and status = 'draft'
     for update;
    if not found
       or v_draft.sync_revision is distinct from v_base_revision
       or v_draft.body is distinct from v_body then
      raise exception 'sync_conflict';
    end if;

    if v_supersedes is not null then
      update public.invest_charters
         set status = 'superseded'
       where user_id = p_user_id and id = v_supersedes and status = 'signed';
      if not found then
        raise exception 'sync_conflict';
      end if;
    end if;

    update public.invest_charters
       set body = v_final_body,
           status = 'signed',
           version = v_version,
           rules_pack = v_commit ->> 'rulesPack',
           change_reason = nullif(v_commit ->> 'changeReason', ''),
           signed_at = v_signed_at,
           signed_name = v_commit ->> 'signedName',
           stress_edit = (v_commit ->> 'stressEdit')::boolean,
           effective_at = v_effective_at,
           eval_state = nullif(v_commit ->> 'evalState', ''),
           eval_detail = v_commit -> 'evalDetail',
           last_evaluated_at = v_last_evaluated_at
     where user_id = p_user_id and id = v_draft_id and status = 'draft'
    returning sync_revision into v_revision;
    if not found then
      raise exception 'sync_conflict';
    end if;

    if v_commit ->> 'reviewWhat' is not null then
      insert into public.invest_decisions
        (user_id, kind, charter_id, what, why, payload)
      values (
        p_user_id,
        'review',
        v_draft_id,
        v_commit ->> 'reviewWhat',
        coalesce(v_commit ->> 'reviewWhy', ''),
        v_commit -> 'reviewPayload'
      );
    end if;

    v_result := jsonb_build_object(
      'ok', true,
      'version', v_version,
      'stressEdit', (v_commit ->> 'stressEdit')::boolean,
      'effectiveAt', v_effective_at
    );

  elsif p_action = 'confirm' then
    v_charter_id := nullif(v_client ->> 'id', '')::uuid;
    v_supersedes := nullif(v_commit ->> 'supersedes', '')::uuid;
    if v_charter_id is null then
      raise exception 'bad_confirm_commit' using errcode = '22023';
    end if;

    select id, status, stress_edit, effective_at, confirmed_at into v_waiting
      from public.invest_charters
     where user_id = p_user_id and id = v_charter_id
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

    select count(*) into v_active_count
      from public.invest_charters
     where user_id = p_user_id
       and id <> v_charter_id
       and status = 'signed'
       and (not stress_edit or confirmed_at is not null);
    if v_active_count > 1 then
      raise exception 'sync_conflict';
    end if;
    if v_active_count = 0 then
      if v_supersedes is not null then
        raise exception 'sync_conflict';
      end if;
    else
      select id into v_active
        from public.invest_charters
       where user_id = p_user_id
         and id <> v_charter_id
         and status = 'signed'
         and (not stress_edit or confirmed_at is not null);
      if v_supersedes is distinct from v_active.id then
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
       and id = v_charter_id
       and status = 'signed'
       and stress_edit
       and confirmed_at is null;
    if not found then
      raise exception 'sync_conflict';
    end if;
    v_result := jsonb_build_object('ok', true);

  elsif p_action = 'withdraw' then
    v_charter_id := nullif(v_client ->> 'id', '')::uuid;
    if v_charter_id is null then
      raise exception 'bad_withdraw_commit' using errcode = '22023';
    end if;
    update public.invest_charters
       set status = 'superseded'
     where user_id = p_user_id
       and id = v_charter_id
       and status = 'signed'
       and stress_edit
       and confirmed_at is null;
    if not found then
      raise exception 'nothing_waiting';
    end if;
    v_result := jsonb_build_object('ok', true);

  else
    v_decision_id := nullif(v_client ->> 'id', '')::uuid;
    if v_decision_id is null
       or coalesce(v_client ->> 'outcome', '') not in ('as_expected', 'partly', 'not_as_expected')
       or (v_client ? 'note') is not true then
      raise exception 'bad_answer_commit' using errcode = '22023';
    end if;

    select id, outcome, check_at into v_decision
      from public.invest_decisions
     where user_id = p_user_id and id = v_decision_id
     for update;
    if not found then
      raise exception 'decision_not_found';
    end if;
    if v_decision.outcome is not null then
      raise exception 'decision_answered';
    end if;
    if v_decision.check_at is null or v_decision.check_at > v_now::date then
      raise exception 'decision_not_due';
    end if;

    update public.invest_decisions
       set outcome = v_client ->> 'outcome',
           outcome_note = nullif(v_client ->> 'note', ''),
           checked_at = coalesce(nullif(v_commit ->> 'checkedAt', '')::timestamptz, v_now)
     where user_id = p_user_id
       and id = v_decision_id
       and outcome is null;
    if not found then
      raise exception 'decision_answered';
    end if;
    v_result := jsonb_build_object('ok', true);
  end if;

  insert into public.invest_charter_lifecycle_operations
    (user_id, operation_id, action, request, result)
  values (p_user_id, p_operation_id, p_action, p_request, v_result);
  return v_result;
end;
$$;

revoke execute on function public.invest_charter_lifecycle_replay(uuid, uuid, text, jsonb)
  from public, anon, authenticated;
grant execute on function public.invest_charter_lifecycle_replay(uuid, uuid, text, jsonb)
  to service_role;
revoke execute on function public.invest_charter_lifecycle_commit(uuid, uuid, text, jsonb)
  from public, anon, authenticated;
grant execute on function public.invest_charter_lifecycle_commit(uuid, uuid, text, jsonb)
  to service_role;

comment on table public.invest_charter_lifecycle_operations is
  'Durable exact operation receipts for Invest Charter lifecycle actions.';
comment on function public.invest_charter_lifecycle_replay(uuid, uuid, text, jsonb) is
  'Returns a committed Charter lifecycle receipt when its exact client input matches.';
comment on function public.invest_charter_lifecycle_commit(uuid, uuid, text, jsonb) is
  'Atomically commits a Charter lifecycle mutation and its exact retry receipt.';

commit;
