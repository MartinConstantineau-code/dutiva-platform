-- ADR-0034: serialize submission authorization and reserve a daily attempt
-- before any external send. A reservation is intentionally not retried:
-- the external ATS may have received a request even if the response was lost.
begin;

-- Record the exact board from discovery, never guess from ATS type.
alter table public.candidate_discovered_jobs
  add column board_slug text check (board_slug ~ '^[a-zA-Z0-9_-]{1,100}$');

create function public.guard_candidate_job_provenance() returns trigger
language plpgsql set search_path = pg_catalog, public as $$
begin
  if current_user in ('authenticated', 'anon') and
     (new.id, new.candidate_id, new.source, new.external_id, new.board_slug)
       is distinct from
     (old.id, old.candidate_id, old.source, old.external_id, old.board_slug)
  then raise exception 'job_provenance_server_only' using errcode = '42501'; end if;
  return new;
end $$;
create trigger candidate_job_provenance_guard before update on public.candidate_discovered_jobs
  for each row execute function public.guard_candidate_job_provenance();

-- A client may skip a package before dispatch, not forge delivery status
-- or change a prepared application's destination. Queued is in-flight.
create function public.guard_candidate_external_application_update() returns trigger
language plpgsql set search_path = pg_catalog, public as $$
begin
  if current_user in ('authenticated', 'anon') and (
     old.status <> 'needs_review' or new.status <> 'skipped'
     or (to_jsonb(new) - 'status' - 'updated_at')
       is distinct from (to_jsonb(old) - 'status' - 'updated_at')
  ) then raise exception 'application_update_server_only' using errcode = '42501'; end if;
  return new;
end $$;
create trigger candidate_application_update_guard before update on public.candidate_external_applications
  for each row execute function public.guard_candidate_external_application_update();

create table public.candidate_submission_reservations (
  application_id uuid primary key references public.candidate_external_applications(id) on delete cascade,
  candidate_id uuid not null references public.candidate_profiles(id) on delete cascade,
  reserved_at timestamptz not null default clock_timestamp(),
  automatic boolean not null
);
create index candidate_submission_reservations_day_idx
  on public.candidate_submission_reservations(candidate_id, reserved_at);
alter table public.candidate_submission_reservations enable row level security;
revoke all on public.candidate_submission_reservations from public, anon, authenticated;

-- Only the authenticated edge handler (service role) calls this RPC after
-- verifying the manual caller or the scheduler. Its transaction is the
-- authorization linearization point; withdrawal cannot undo an in-flight send.
create function public.reserve_candidate_submission(
  p_user_id uuid, p_candidate_id uuid, p_application_id uuid,
  p_automatic boolean, p_consent_at timestamptz, p_consent_version text,
  p_board_source text, p_board_slug text, p_external_id text
) returns text
language plpgsql security definer set search_path = pg_catalog, public
as $$
declare
  settings public.candidate_agent_settings%rowtype;
  application public.candidate_external_applications%rowtype;
  job public.candidate_discovered_jobs%rowtype;
  used bigint;
  day_start timestamptz;
begin
  -- A common lock for every automatic and manual claim for this candidate.
  perform 1 from public.candidate_profiles
    where id = p_candidate_id and user_id = p_user_id for update;
  if not found then return 'not_found'; end if;
  select * into application from public.candidate_external_applications
    where id = p_application_id and candidate_id = p_candidate_id for update;
  if not found then return 'not_found'; end if;
  if application.status not in ('needs_review', 'queued')
    or exists (select 1 from public.candidate_submission_reservations
      where application_id = p_application_id) then
    return 'already_claimed';
  end if;

  select * into job from public.candidate_discovered_jobs
    where id = application.discovered_job_id and candidate_id = p_candidate_id for update;
  if not found then return 'not_found'; end if;
  if job.board_slug is null or job.board_slug is distinct from p_board_slug
    or job.source is distinct from p_board_source
    or job.external_id is distinct from p_external_id
  then return 'board_unverified'; end if;
  if p_automatic is null then return 'consent_required'; end if;
  if p_automatic then
    -- Fresh settings, locked against concurrent consent withdrawal/changes.
    select * into settings from public.candidate_agent_settings
      where user_id = p_user_id for update;
    if not found then return 'consent_required'; end if;
    if not settings.enabled or settings.autonomy <> 'auto_submit'
      or settings.auto_submit_consented_at is null
      or settings.auto_submit_consented_at is distinct from p_consent_at
      or nullif(btrim(settings.auto_submit_consent_version), '') is null
      or settings.auto_submit_consent_version is distinct from p_consent_version
      or settings.auto_submit_consented_cap is null
      or settings.daily_apply_cap <= 0
      or settings.daily_apply_cap > settings.auto_submit_consented_cap
    then return 'consent_required'; end if;
    if not exists (
      select 1 from jsonb_array_elements(
        case when jsonb_typeof(settings.boards) = 'array' then settings.boards else '[]'::jsonb end
      ) as board(value)
      where value->>'ats' = p_board_source and value->>'slug' = p_board_slug
    ) then return 'board_changed'; end if;
    day_start := date_trunc('day', clock_timestamp() at time zone 'UTC') at time zone 'UTC';
    -- Count all claims today, plus previously submitted legacy rows and
    -- earlier claims still queued (ambiguous/in-flight). Conservative:
    -- failed/manual claims also consume today's capacity; no silent retries.
    select count(*) into used from public.candidate_external_applications a
      left join public.candidate_submission_reservations r on r.application_id = a.id
      where a.candidate_id = p_candidate_id and (
        r.reserved_at >= day_start
        or (a.status = 'submitted' and a.submitted_at >= day_start)
        or (r.application_id is not null and a.status = 'queued')
      );
    if used >= settings.daily_apply_cap then return 'cap_reached'; end if;
  end if;

  insert into public.candidate_submission_reservations(application_id, candidate_id, automatic)
    values (p_application_id, p_candidate_id, p_automatic);
  update public.candidate_external_applications set status = 'queued', updated_at = clock_timestamp()
    where id = p_application_id;
  return 'reserved';
end $$;

revoke all on function public.reserve_candidate_submission(uuid, uuid, uuid, boolean, timestamptz, text, text, text, text)
  from public, anon, authenticated;
grant execute on function public.reserve_candidate_submission(uuid, uuid, uuid, boolean, timestamptz, text, text, text, text)
  to service_role;
-- Persist both records or neither. Only a reserved, still-queued application
-- can be settled; a database failure must not reopen or repeat the send.
create function public.settle_candidate_submission(
  p_application_id uuid, p_job_id uuid, p_status text, p_channel text,
  p_response text, p_error text
) returns boolean
language plpgsql security definer set search_path = pg_catalog, public
as $$
declare
  app public.candidate_external_applications%rowtype;
  settled_at timestamptz := clock_timestamp();
begin
  if p_status is null or p_status not in ('submitted', 'manual_required', 'failed')
    or p_channel is null or p_channel not in ('greenhouse_api', 'manual')
    or (p_status = 'submitted' and p_channel <> 'greenhouse_api')
  then return false; end if;
  select * into app from public.candidate_external_applications
    where id = p_application_id and discovered_job_id = p_job_id for update;
  if not found or app.status <> 'queued' then return false; end if;
  if not exists (select 1 from public.candidate_submission_reservations
    where application_id = app.id and candidate_id = app.candidate_id)
  then return false; end if;
  update public.candidate_external_applications
    set status = p_status, channel = p_channel, response = p_response,
        error = p_error, submitted_at = case when p_status = 'submitted' then settled_at end,
        updated_at = settled_at where id = app.id;
  update public.candidate_discovered_jobs
    set status = p_status, error = p_error, updated_at = settled_at
    where id = p_job_id and candidate_id = app.candidate_id;
  if not found then raise exception 'submission_job_missing'; end if;
  return true;
end $$;
revoke all on function public.settle_candidate_submission(uuid, uuid, text, text, text, text)
  from public, anon, authenticated;
grant execute on function public.settle_candidate_submission(uuid, uuid, text, text, text, text)
  to service_role;
commit;
