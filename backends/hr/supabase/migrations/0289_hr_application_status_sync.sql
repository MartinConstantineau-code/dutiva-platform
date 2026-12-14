-- Server-authoritative admission for employer-side application status writes.
-- HR members share these rows, so a status decision carries the server revision
-- it was based on. A stale base is a conflict, never a silent last-arrival
-- overwrite; operation receipts make a retry after a lost response exact.
begin;

create schema if not exists hr_private;
grant usage on schema hr_private to authenticated, service_role;

-- Employer-side status mutation now enters through admission too. The RPC is
-- security definer and performs the same owner/admin boundary explicitly;
-- service-role server writers are not members and are unaffected.
drop policy if exists "Org admins can update application status"
  on public.candidate_applications;
revoke update on public.candidate_applications from authenticated;

create table if not exists hr_private.hr_row_sync_operations (
  user_id uuid not null references auth.users(id) on delete cascade,
  operation_id uuid not null,
  table_name text not null,
  row_id uuid not null,
  request_fingerprint text not null,
  result jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, operation_id)
);

alter table hr_private.hr_row_sync_operations enable row level security;
revoke all on hr_private.hr_row_sync_operations from public, anon, authenticated, service_role;

create or replace function hr_private.hr_application_status_write(
  p_operation_id uuid,
  p_application_id uuid,
  p_base_revision bigint,
  p_status text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  statuses constant text[] := array[
    'submitted','under_review','shortlisted','interview','offered','hired','rejected'
  ];
  v_user uuid;
  v_existing jsonb;
  v_receipt_fingerprint text;
  v_request_fingerprint text;
  v_revision bigint;
  v_current_status text;
  v_org uuid;
  v_result jsonb;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_application_id is null
     or not (p_status = any(statuses)) then
    raise exception 'bad_sync_write' using errcode = '22023';
  end if;

  -- Same-operation concurrent retries serialize before either reads receipts.
  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  v_request_fingerprint := pg_catalog.encode(extensions.digest(
    jsonb_build_object(
      'table', 'candidate_applications',
      'row_id', p_application_id,
      'base_revision', p_base_revision,
      'status', p_status
    )::text,
    'sha256'
  ), 'hex');
  select result, request_fingerprint into v_existing, v_receipt_fingerprint
    from hr_private.hr_row_sync_operations
   where user_id = v_user and operation_id = p_operation_id;
  if found then
    if v_receipt_fingerprint is distinct from v_request_fingerprint then
      raise exception 'key_conflict';
    end if;
    return v_existing;
  end if;

  -- Employer writes to the same application serialize across users.
  perform pg_advisory_xact_lock(hashtext('candidate_applications:' || p_application_id::text));
  select ca.status, ca.sync_revision, jp.organization_id
    into v_current_status, v_revision, v_org
    from public.candidate_applications ca
    join public.hr_job_postings jp on jp.id = ca.job_posting_id
   where ca.id = p_application_id
   for update of ca;
  if v_current_status is null then
    raise exception 'not_found';
  end if;
  if not public.is_org_admin(v_org, v_user) then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if v_current_status = 'withdrawn' then
    raise exception 'application_closed';
  end if;
  if p_base_revision is null or v_revision <> p_base_revision then
    raise exception 'sync_conflict';
  end if;

  update public.candidate_applications
     set status = p_status
   where id = p_application_id
  returning sync_revision into v_revision;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'table', 'candidate_applications',
    'row_id', p_application_id,
    'status', p_status
  );
  insert into hr_private.hr_row_sync_operations
    (user_id, operation_id, table_name, row_id, request_fingerprint, result)
  values
    (v_user, p_operation_id, 'candidate_applications', p_application_id, v_request_fingerprint, v_result);
  return v_result;
end;
$$;

create or replace function public.hr_application_status_write(
  p_operation_id uuid,
  p_application_id uuid,
  p_base_revision bigint,
  p_status text
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return hr_private.hr_application_status_write(
    p_operation_id, p_application_id, p_base_revision, p_status);
end;
$$;

revoke execute on function public.hr_application_status_write(uuid, uuid, bigint, text)
  from public, anon;
grant execute on function public.hr_application_status_write(uuid, uuid, bigint, text)
  to authenticated;
revoke all on function hr_private.hr_application_status_write(uuid, uuid, bigint, text)
  from public, anon;
grant execute on function hr_private.hr_application_status_write(uuid, uuid, bigint, text)
  to authenticated;

comment on function public.hr_application_status_write(uuid, uuid, bigint, text) is
  'Admits one employer-side application status decision by exact server revision and durable operation receipt.';

commit;
