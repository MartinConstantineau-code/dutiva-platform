-- ADR-0034 recovery: an external application send whose answer was lost is
-- durably `unconfirmed`. The reservation remains final replay protection, but
-- the candidate can see the uncertainty and close the package instead of the
-- product leaving it in `queued` forever. Uncertainty is never a success and
-- never permission to send again.

begin;

alter table public.candidate_external_applications
  drop constraint if exists candidate_external_applications_status_check;
alter table public.candidate_external_applications
  add constraint candidate_external_applications_status_check
  check (status in ('needs_review', 'queued', 'submitted', 'manual_required', 'unconfirmed', 'skipped', 'closed', 'failed'));

alter table public.candidate_discovered_jobs
  drop constraint if exists candidate_discovered_jobs_status_check;
alter table public.candidate_discovered_jobs
  add constraint candidate_discovered_jobs_status_check
  check (status in ('discovered', 'needs_review', 'queued', 'submitted', 'manual_required', 'unconfirmed', 'skipped', 'closed', 'failed'));

-- The candidate may close either a package not yet sent or one whose external
-- outcome is uncertain. They still cannot alter delivery facts or reopen it.
create or replace function public.guard_candidate_external_application_update() returns trigger
language plpgsql set search_path = pg_catalog, public as $$
begin
  if current_user in ('authenticated', 'anon') and (
     old.status not in ('needs_review', 'unconfirmed')
     or (old.status = 'needs_review' and new.status <> 'skipped')
     or (old.status = 'unconfirmed' and new.status <> 'closed')
     or (to_jsonb(new) - 'status' - 'updated_at' - 'sync_revision')
       is distinct from (to_jsonb(old) - 'status' - 'updated_at' - 'sync_revision')
  ) then raise exception 'application_update_server_only' using errcode = '42501'; end if;
  return new;
end $$;

create or replace function candidate_private.candidate_row_sync_write(
  p_operation_id uuid,
  p_table text,
  p_row_id uuid,
  p_base_revision bigint,
  p_body jsonb,
  p_deleted boolean
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  tables constant text[] := array[
    'candidate_profiles',
    'candidate_applications',
    'candidate_agent_settings',
    'candidate_external_applications'
  ];
  v_user uuid;
  v_existing jsonb;
  v_revision bigint;
  v_found boolean;
  v_body jsonb;
  v_write jsonb;
  v_table_sql text;
  v_key text;
  v_columns text;
  v_values text;
  v_assignments text;
  v_result jsonb;
  v_request_fingerprint text;
  v_receipt_fingerprint text;
  v_status text;
  v_candidate uuid;
  v_allowed text[];
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_row_id is null or p_deleted is null
     or not (p_table = any(tables)) then
    raise exception 'bad_sync_write' using errcode = '22023';
  end if;
  if p_deleted and p_table <> 'candidate_profiles' then
    raise exception 'bad_sync_write' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  v_request_fingerprint := pg_catalog.encode(extensions.digest(
    jsonb_build_object(
      'table', p_table,
      'row_id', p_row_id,
      'base_revision', p_base_revision,
      'body', p_body,
      'deleted', p_deleted
    )::text,
    'sha256'
  ), 'hex');
  select result, request_fingerprint into v_existing, v_receipt_fingerprint
    from public.candidate_row_sync_operations
   where user_id = v_user and operation_id = p_operation_id;
  if found then
    if v_receipt_fingerprint is distinct from v_request_fingerprint then
      raise exception 'key_conflict';
    end if;
    return v_existing;
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_table || ':' || p_row_id::text));
  v_table_sql := format('public.%I', p_table);

  if p_deleted then
    execute 'select true, sync_revision from public.candidate_profiles where id = $1 and user_id = $2 for update'
      into v_found, v_revision
      using p_row_id, v_user;
    if coalesce(v_found, false) then
      if p_base_revision is null or v_revision <> p_base_revision then
        raise exception 'sync_conflict';
      end if;
      delete from public.candidate_profiles where id = p_row_id and user_id = v_user;
    end if;
    v_revision := coalesce(v_revision, 0);
  else
    if p_body is null or jsonb_typeof(p_body) <> 'object' then
      raise exception 'bad_sync_write' using errcode = '22023';
    end if;

    if p_table = 'candidate_profiles' then
      v_allowed := array[
        'name','email','phone','location','headline','summary','resume_text','cover_letter',
        'linkedin','website','current_role','years_experience','work_authorization'
      ];
      v_body := p_body - 'sync_revision' - 'updated_at' - 'created_at' - '_op_id';
      v_body := jsonb_set(v_body, '{id}', to_jsonb(p_row_id), true);
      v_body := jsonb_set(v_body, '{user_id}', to_jsonb(v_user), true);
      execute 'select true, sync_revision from public.candidate_profiles where id = $1 and user_id = $2 for update'
        into v_found, v_revision using p_row_id, v_user;

    elsif p_table = 'candidate_applications' then
      select cp.id into v_candidate
        from public.candidate_profiles cp
       where cp.id = nullif(p_body->>'candidate_id', '')::uuid
         and cp.user_id = v_user;
      execute 'select true, ca.sync_revision from public.candidate_applications ca
               join public.candidate_profiles cp on cp.id = ca.candidate_id
               where ca.id = $1 and cp.user_id = $2 for update of ca'
        into v_found, v_revision using p_row_id, v_user;
      if coalesce(v_found, false) then
        -- The candidate's only mutable fact is withdrawal. Employer-side
        -- pipeline movement advances the same server revision first.
        v_status := p_body->>'status';
        if v_status <> 'withdrawn' then
          raise exception 'application_update_server_only' using errcode = '42501';
        end if;
        v_body := jsonb_build_object('status', 'withdrawn');
      else
        if v_candidate is null then
          raise exception 'access_denied' using errcode = '42501';
        end if;
        v_status := coalesce(p_body->>'status', 'submitted');
        if v_status not in ('submitted', 'withdrawn') then
          raise exception 'application_update_server_only' using errcode = '42501';
        end if;
        v_body := jsonb_build_object(
          'id', p_row_id,
          'candidate_id', v_candidate,
          'job_posting_id', nullif(p_body->>'job_posting_id', '')::uuid,
          'cover_letter', p_body->'cover_letter',
          'submitted_resume', coalesce(p_body->'submitted_resume', '""'::jsonb),
          'status', v_status
        );
      end if;
      v_allowed := array['id','candidate_id','job_posting_id','cover_letter','submitted_resume','status'];

    elsif p_table = 'candidate_agent_settings' then
      if p_row_id <> v_user then
        raise exception 'access_denied' using errcode = '42501';
      end if;
      v_allowed := array[
        'enabled','autonomy','keywords','locations','remote_ok','min_match_score','boards',
        'daily_apply_cap','auto_submit_consented_at','auto_submit_consent_version','auto_submit_consented_cap'
      ];
      v_body := p_body - 'id' - 'sync_revision' - 'updated_at' - 'created_at' - '_op_id';
      v_body := jsonb_set(v_body, '{user_id}', to_jsonb(v_user), true);
      execute 'select true, sync_revision from public.candidate_agent_settings where user_id = $1 for update'
        into v_found, v_revision using v_user;

    else -- candidate_external_applications
      execute 'select true, ea.sync_revision from public.candidate_external_applications ea
               join public.candidate_profiles cp on cp.id = ea.candidate_id
               where ea.id = $1 and cp.user_id = $2 for update of ea'
        into v_found, v_revision using p_row_id, v_user;
      if p_body->>'status' not in ('skipped', 'closed') then
        raise exception 'application_update_server_only' using errcode = '42501';
      end if;
      v_body := jsonb_build_object('status', p_body->>'status');
      v_allowed := array['status'];
    end if;

    -- Only real, table-appropriate columns may enter the generated statement.
    for v_key in select jsonb_object_keys(v_body) loop
      if not (v_key = any(v_allowed) or v_key in ('id', 'user_id')) then
        raise exception 'bad_sync_write' using errcode = '22023';
      end if;
      perform 1
        from information_schema.columns c
       where c.table_schema = 'public'
         and c.table_name = p_table
         and c.column_name = v_key;
      if not found then
        raise exception 'bad_sync_write' using errcode = '22023';
      end if;
    end loop;

    if coalesce(v_found, false) then
      if p_base_revision is null or v_revision <> p_base_revision then
        raise exception 'sync_conflict';
      end if;
      if p_table = 'candidate_applications' then
        select ca.status into v_status from public.candidate_applications ca where ca.id = p_row_id;
        if v_status in ('hired', 'rejected', 'withdrawn') then
          raise exception 'application_closed';
        end if;
      elsif p_table = 'candidate_external_applications' then
        select ea.status into v_status from public.candidate_external_applications ea where ea.id = p_row_id;
        if v_status not in ('needs_review', 'unconfirmed')
           or (v_status = 'needs_review' and p_body->>'status' <> 'skipped')
           or (v_status = 'unconfirmed' and p_body->>'status' <> 'closed') then
          raise exception 'application_closed';
        end if;
      end if;
      select string_agg(quote_ident(k) || ' = x.' || quote_ident(k), ', ' order by k)
        into v_assignments
        from jsonb_object_keys(v_body) k
       where not (k = any(array['id', 'user_id', 'candidate_id', 'job_posting_id', 'created_at', 'updated_at', 'sync_revision']));
      if v_assignments is null then
        raise exception 'bad_sync_write' using errcode = '22023';
      end if;
      if p_table = 'candidate_agent_settings' then
        execute format(
          'update %s t set %s from jsonb_populate_record(null::%s, $1) x where t.user_id = $2 returning t.sync_revision',
          v_table_sql, v_assignments, v_table_sql
        ) into v_revision using v_body, p_row_id;
      else
        execute format(
          'update %s t set %s from jsonb_populate_record(null::%s, $1) x where t.id = $2 returning t.sync_revision',
          v_table_sql, v_assignments, v_table_sql
        ) into v_revision using v_body, p_row_id;
      end if;
    else
      if p_base_revision is not null or p_table = 'candidate_external_applications' then
        raise exception 'sync_conflict';
      end if;
      select string_agg(quote_ident(k), ', ' order by k),
             string_agg('x.' || quote_ident(k), ', ' order by k)
        into v_columns, v_values
        from jsonb_object_keys(v_body) k;
      execute format(
        'insert into %s (%s) select %s from jsonb_populate_record(null::%s, $1) x returning sync_revision',
        v_table_sql, v_columns, v_values, v_table_sql
      ) into v_revision using v_body;
    end if;
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'table', p_table,
    'row_id', p_row_id,
    'deleted', p_deleted
  );
  insert into public.candidate_row_sync_operations (user_id, operation_id, table_name, row_id, request_fingerprint, result)
  values (v_user, p_operation_id, p_table, p_row_id, v_request_fingerprint, v_result);
  return v_result;
end;
$$;

create or replace function public.settle_candidate_submission(
  p_application_id uuid, p_job_id uuid, p_status text, p_channel text,
  p_response text, p_error text
) returns boolean
language plpgsql security definer set search_path = pg_catalog, public
as $$
declare
  app public.candidate_external_applications%rowtype;
  settled_at timestamptz := clock_timestamp();
begin
  if p_status is null or p_status not in ('submitted', 'manual_required', 'failed', 'unconfirmed')
    or p_channel is null or p_channel not in ('greenhouse_api', 'manual')
    or (p_status = 'submitted' and p_channel <> 'greenhouse_api')
    or (p_status = 'unconfirmed' and p_channel <> 'greenhouse_api')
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

comment on function public.settle_candidate_submission(uuid, uuid, text, text, text, text) is
  'Atomically settles one reserved external application send. Unconfirmed is a durable uncertain outcome, never success or retry permission.';

-- Rows already reserved before this recovery state existed cannot still be
-- in flight after five minutes: the edge sender's own timeout is fifteen
-- seconds and it never retries. Marking only those stale rows is factual
-- recovery, not a second send and not a claim that the employer rejected or
-- received the package.
with stale as (
  update public.candidate_external_applications a
     set status = 'unconfirmed',
         channel = coalesce(a.channel, 'greenhouse_api'),
         error = coalesce(a.error, 'submission_outcome_unconfirmed'),
         updated_at = clock_timestamp()
    from public.candidate_submission_reservations r
   where r.application_id = a.id
     and a.status = 'queued'
     and r.reserved_at < clock_timestamp() - interval '5 minutes'
  returning a.id, a.discovered_job_id
)
update public.candidate_discovered_jobs j
   set status = 'unconfirmed',
       error = coalesce(j.error, 'submission_outcome_unconfirmed'),
       updated_at = clock_timestamp()
  from stale
 where j.id = stale.discovered_job_id;

commit;
