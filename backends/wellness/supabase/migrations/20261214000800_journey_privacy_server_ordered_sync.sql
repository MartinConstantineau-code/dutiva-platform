-- Journey-consent switches admit once and carry server ordering. Consent is
-- safety-critical state: a retry after a lost response must not reverse a
-- newer choice made on another device.

alter table public.portal_members
  add column if not exists journey_updated_at timestamptz,
  add column if not exists journey_sync_revision bigint;

update public.portal_members
   set journey_updated_at = coalesce(journey_updated_at, now()),
       journey_sync_revision = nextval('public.portal_sync_revision_seq')
 where journey_sync_revision is null;

alter table public.portal_members
  alter column journey_updated_at set not null,
  alter column journey_sync_revision set not null;

alter table public.portal_member_sync_operations
  drop constraint if exists portal_member_sync_operations_coll_check;
alter table public.portal_member_sync_operations
  add constraint portal_member_sync_operations_coll_check
  check (coll in (
    'portal_journal_entries', 'portal_health_items', 'portal_habits',
    'portal_habit_logs', 'portal_checkins', 'portal_guide_lines',
    'portal_guide_sections', 'portal_members'
  ));

create or replace function public.portal_members_journey_order_stamp()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'INSERT' then
    new.journey_updated_at := now();
    new.journey_sync_revision := nextval('public.portal_sync_revision_seq');
  elsif new.journey_mood_chart is distinct from old.journey_mood_chart
     or new.journey_milestones is distinct from old.journey_milestones
     or new.journey_journal is distinct from old.journey_journal
     or new.journey_patterns is distinct from old.journey_patterns then
    -- Caller-supplied stamps and revisions are never ordering authority.
    -- This also covers legacy direct column writes during client cutover.
    new.journey_updated_at := now();
    new.journey_sync_revision := nextval('public.portal_sync_revision_seq');
  end if;
  return new;
end;
$$;

drop trigger if exists portal_members_journey_order_stamp on public.portal_members;
create trigger portal_members_journey_order_stamp
before insert or update on public.portal_members
for each row execute function public.portal_members_journey_order_stamp();

create or replace function public.portal_journey_privacy_write(
  p_operation_id uuid,
  p_part text,
  p_allowed boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := auth.uid();
  v_receipt jsonb;
  v_revision bigint;
  v_result jsonb;
begin
  if v_user is null then
    raise exception 'unauthenticated' using errcode = '28000';
  end if;
  if p_operation_id is null or p_allowed is null
     or p_part not in ('mood_chart', 'milestones', 'journal', 'patterns') then
    raise exception 'invalid_journey_privacy' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));

  select result into v_receipt
    from public.portal_member_sync_operations
   where user_id = v_user
     and operation_id = p_operation_id
     and coll = 'portal_members'
     and row_id = 'journey:' || p_part;
  if found then
    return v_receipt;
  end if;

  -- Four static updates keep the write surface column-exact; the member
  -- cannot use this consent RPC to alter profile fields.
  if p_part = 'mood_chart' then
    update public.portal_members
       set journey_mood_chart = p_allowed
     where user_id = v_user
    returning journey_sync_revision into v_revision;
  elsif p_part = 'milestones' then
    update public.portal_members
       set journey_milestones = p_allowed
     where user_id = v_user
    returning journey_sync_revision into v_revision;
  elsif p_part = 'journal' then
    update public.portal_members
       set journey_journal = p_allowed
     where user_id = v_user
    returning journey_sync_revision into v_revision;
  else
    update public.portal_members
       set journey_patterns = p_allowed
     where user_id = v_user
    returning journey_sync_revision into v_revision;
  end if;

  if v_revision is null then
    raise exception 'member_not_found' using errcode = '42501';
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'part', p_part,
    'allowed', p_allowed,
    'revision', v_revision
  );
  insert into public.portal_member_sync_operations
    (user_id, operation_id, coll, row_id, result)
  values (
    v_user, p_operation_id, 'portal_members', 'journey:' || p_part, v_result
  );
  return v_result;
end;
$$;

revoke execute on function public.portal_journey_privacy_write(uuid, text, boolean)
  from public, anon, authenticated;
grant execute on function public.portal_journey_privacy_write(uuid, text, boolean)
  to authenticated;

comment on function public.portal_journey_privacy_write(uuid, text, boolean) is
  'Atomic idempotent server-ordered admission for one journey-consent switch.';
