-- REVIEW CANDIDATE ONLY. Not in supabase/migrations; do not apply to production.
-- Wellness existing-row consent v2 subset. No public/authenticated RPC grant.
-- Requires coordinated create/mirror cutover, client changes, policy review,
-- and actual PostgreSQL verification. Legacy writers are NOT disabled here.
begin;

alter table public.portal_memory_items
  add column consent_revision bigint not null default 0 check (consent_revision >= 0);

create table public.portal_memory_consent_epoch (
  user_id uuid primary key references auth.users(id) on delete cascade,
  epoch bigint not null default 0 check (epoch >= 0)
);
create table public.portal_memory_consent_receipts (
  user_id uuid not null references auth.users(id) on delete cascade,
  operation_id uuid not null,
  request jsonb not null, -- only action, memory id, versions and explicit allow; no text
  result text not null check (result in ('ok','already_confirmed','stale','denied','not_found')),
  recorded_at timestamptz not null default clock_timestamp(),
  primary key(user_id, operation_id)
);
alter table public.portal_memory_consent_epoch enable row level security;
alter table public.portal_memory_consent_receipts enable row level security;
revoke all on public.portal_memory_consent_epoch, public.portal_memory_consent_receipts
  from public, anon, authenticated, service_role;

-- The future client calls the state endpoint to obtain server versions.
-- A lock yields a consistent snapshot of epoch and one owned row. The
-- absent row is represented as null, not a fabricated authorized state.
create function public.portal_memory_v2_state(p_memory_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public
as $$
declare
  v_owner uuid := auth.uid();
  v_epoch bigint;
  v_row public.portal_memory_items%rowtype;
begin
  if v_owner is null or auth.role() is distinct from 'authenticated' then
    raise exception 'authentication_required' using errcode = '42501';
  end if;
  insert into public.portal_memory_consent_epoch(user_id) values (v_owner)
    on conflict (user_id) do nothing;
  select epoch into strict v_epoch from public.portal_memory_consent_epoch
    where user_id = v_owner for update;
  if p_memory_id is not null then
    select * into v_row from public.portal_memory_items
      where user_id = v_owner and id = p_memory_id for update;
  end if;
  return jsonb_build_object('epoch', v_epoch::text,
    'state', case when v_row.id is not null then jsonb_build_object(
      'epoch', v_epoch::text, 'revision', v_row.consent_revision::text,
      'confirmed', v_row.confirmed_at is not null,
      'consent', v_row.assistant_consent_at is not null,
      'deleted', v_row.deleted_at is not null) else null end);
end $$;

create function public.portal_memory_v2_apply(
  p_operation_id uuid, p_action text, p_memory_id uuid,
  p_expected_epoch bigint, p_expected_revision bigint, p_allow boolean
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public
as $$
declare
  v_owner uuid := auth.uid();
  v_epoch bigint;
  v_row public.portal_memory_items%rowtype;
  v_old public.portal_memory_consent_receipts%rowtype;
  v_request jsonb;
  v_result text;
  v_snapshot jsonb;
begin
  if v_owner is null or auth.role() is distinct from 'authenticated' then
    raise exception 'authentication_required' using errcode = '42501';
  end if;
  if p_operation_id is null or p_action is null
    or p_action not in ('confirm','grant','withdraw','revoke_all')
    or ((p_memory_id is null) <> (p_action = 'revoke_all'))
    or ((p_allow is not null) <> (p_action = 'confirm'))
    or (p_action in ('confirm','grant') and
        (p_expected_epoch is null or p_expected_epoch < 0
         or p_expected_revision is null or p_expected_revision < 0))
    or (p_action in ('withdraw','revoke_all') and
        (p_expected_epoch is not null or p_expected_revision is not null))
  then raise exception 'invalid_consent_operation' using errcode = '22023'; end if;

  v_request := jsonb_build_array(p_action, p_memory_id, p_expected_epoch,
    p_expected_revision, p_allow);
  -- All v2 writers acquire account first, then row. No device timestamps
  -- determine permission. The receipt and mutation commit together.
  insert into public.portal_memory_consent_epoch(user_id) values (v_owner)
    on conflict (user_id) do nothing;
  select epoch into strict v_epoch from public.portal_memory_consent_epoch
    where user_id = v_owner for update;

  select * into v_old from public.portal_memory_consent_receipts
    where user_id = v_owner and operation_id = p_operation_id;
  if found then
    v_result := case when v_old.request = v_request then v_old.result else 'key_conflict' end;
  elsif p_action = 'revoke_all' then
    update public.portal_memory_consent_epoch set epoch = epoch + 1
      where user_id = v_owner;
    update public.portal_memory_items
      set assistant_consent_at = null, consent_revision = consent_revision + 1
      where user_id = v_owner and deleted_at is null;
    v_result := 'ok';
  else
    select * into v_row from public.portal_memory_items
      where user_id = v_owner and id = p_memory_id for update;
    if not found or v_row.deleted_at is not null then
      v_result := 'not_found';
    elsif p_action = 'withdraw' then
      -- Distinct withdrawal invalidates previously observed row versions
      -- even if consent was already absent.
      update public.portal_memory_items
        set assistant_consent_at = null, consent_revision = consent_revision + 1
        where user_id = v_owner and id = p_memory_id;
      v_result := 'ok';
    elsif false then
      v_result := 'denied';
    elsif p_action = 'confirm' and v_row.confirmed_at is not null then
      v_result := 'already_confirmed';
    elsif p_expected_epoch <> v_epoch or p_expected_revision <> v_row.consent_revision then
      v_result := 'stale';
    elsif (v_row.kind = 'pattern' and (p_action = 'grant' or p_allow is true)) then
      -- Wellness pattern re-enable/consent policy still needs review.
      -- Do not grant pattern context through this unreviewed candidate.
      v_result := 'denied';
    elsif p_action = 'confirm' then
      update public.portal_memory_items set
        confirmed_at = now(),
        assistant_consent_at = case when p_allow then now() else null end,
        review_at = coalesce(review_at, case when kind in ('plan','goal')
          then now() + interval '90 days' end),
        consent_revision = consent_revision + 1
        where user_id = v_owner and id = p_memory_id;
      v_result := 'ok';
    elsif p_action = 'grant' and v_row.confirmed_at is not null then
      update public.portal_memory_items set
        assistant_consent_at = coalesce(assistant_consent_at, now()),
        consent_revision = consent_revision + 1
        where user_id = v_owner and id = p_memory_id;
      v_result := 'ok';
    else
      v_result := 'denied';
    end if;
  end if;
  -- An identical retry must return historical outcome without mutating
  -- authorization; altered operation IDs must not overwrite a receipt.
  if v_old.operation_id is null then
    insert into public.portal_memory_consent_receipts(user_id, operation_id, request, result)
      values (v_owner, p_operation_id, v_request, v_result);
  end if;
  v_snapshot := public.portal_memory_v2_state(p_memory_id);
  return jsonb_build_object('operation_id', p_operation_id, 'memory_id', p_memory_id,
    'result', v_result, 'epoch', v_snapshot->'epoch', 'state', v_snapshot->'state');
end $$;

-- Deliberately keep the stage unavailable to application callers. Even
-- service_role is not given execution; the disposable test runs as owner.
revoke all on function public.portal_memory_v2_state(uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.portal_memory_v2_apply(uuid,text,uuid,bigint,bigint,boolean)
  from public, anon, authenticated, service_role;
commit;
