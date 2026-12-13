/* 0011_ops_audit_hardening — concurrency-safe AI metering, server-enforced
   approval subjects, plan lifecycles and document versions, and atomic
   Helm/server writes.

   The audit found integrity gaps this migration closes:

   - An in-flight model call carried `total_tokens = null`, so concurrent
     calls did not count against user or organization token caps until the
     provider answered. Claims now carry a conservative token reservation and
     serialize across the usage ledger; finalization replaces the reserve
     with measured tokens.
   - `approvals.subject_type/subject_id` is polymorphic, so no foreign key
     can enforce it. A trigger now proves that the subject exists in the
     same organization and that the caller reaches its module.
   - Plan lifecycle rules lived in the core alone. The database now enforces
     the same transitions, and activation derives the steps' tasks in the
     same transaction as the transition.
   - Helm's drafted comms/plan/document and the sweep's workflow firing were
     multi-request writes. RPCs make each one transaction, behind one-use
     service-filed capabilities so a member cannot mint Helm provenance.
   - A document version's number came from the client, so two devices could
     collide permanently at the immutable row's unique constraint, and its
     document's current-version pointer was a client write. The server now
     serializes numbering and derives the pointer in the insert transaction.
   - Member-written attribution, assistant and task provenance, a recurring task's
     lineage and a plan's activation time were client-writable facts. They are server-derived or
     immutable to members now.
   - Long text and document/knowledge tags carried their bounds in the core
     alone. The database now carries the same ceilings. */

begin;

-- ── AI usage reservations ─────────────────────────────────────────────────

alter table public.ai_usage_claims
  add column if not exists reserved_tokens integer not null default 0;
alter table public.ai_usage_claims
  drop constraint if exists ai_usage_claims_reserved_tokens_check;
alter table public.ai_usage_claims
  add constraint ai_usage_claims_reserved_tokens_check check (reserved_tokens >= 0);

create or replace function public.ops_claim_ai_usage(
  p_user uuid,
  p_org uuid,
  p_operation text,
  p_route text,
  p_burst_window_seconds integer,
  p_burst_limit integer,
  p_daily_limit integer,
  p_daily_token_limit integer,
  p_platform_daily_limit integer,
  p_reserved_tokens integer
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_used bigint;
  v_id uuid;
  v_org_cap integer;
  v_reserve integer := greatest(coalesce(p_reserved_tokens, 0), 0);
  v_today date := (timezone('utc', now()))::date;
begin
  if p_user is null then
    return jsonb_build_object('allowed', false, 'scope', 'unauthenticated', 'limit', 0, 'used', 0,
      'retry_after_seconds', 60);
  end if;
  perform pg_advisory_xact_lock(hashtextextended('ops_ai_usage', 0));

  select count(*) into v_used from public.ai_usage_claims
   where user_id = p_user and operation = p_operation and status <> 'released'
     and claimed_at > now() - make_interval(secs => p_burst_window_seconds);
  if v_used >= p_burst_limit then
    return jsonb_build_object('allowed', false, 'scope', 'burst', 'limit', p_burst_limit,
      'used', v_used, 'retry_after_seconds', p_burst_window_seconds);
  end if;

  select count(*) into v_used from public.ai_usage_claims
   where user_id = p_user and status <> 'released' and claimed_at > now() - interval '24 hours';
  if v_used >= p_daily_limit then
    return jsonb_build_object('allowed', false, 'scope', 'daily', 'limit', p_daily_limit,
      'used', v_used, 'retry_after_seconds', 3600);
  end if;

  select coalesce(sum(case
           when status = 'claimed' then reserved_tokens
           else coalesce(total_tokens, reserved_tokens)
         end), 0) into v_used
    from public.ai_usage_claims
   where user_id = p_user and status <> 'released' and claimed_at > now() - interval '24 hours';
  if v_used + v_reserve > p_daily_token_limit then
    return jsonb_build_object('allowed', false, 'scope', 'daily_tokens', 'limit', p_daily_token_limit,
      'used', v_used, 'retry_after_seconds', 3600);
  end if;

  if p_org is not null then
    select ai_daily_token_cap into v_org_cap
      from public.organizations
     where id = p_org;
    if v_org_cap is not null then
      select coalesce(sum(case
               when status = 'claimed' then reserved_tokens
               else coalesce(total_tokens, reserved_tokens)
             end), 0) into v_used
        from public.ai_usage_claims
       where org_id = p_org
         and day = v_today
         and status <> 'released';
      if v_used + v_reserve > v_org_cap then
        return jsonb_build_object('allowed', false, 'scope', 'org_daily_tokens', 'limit', v_org_cap,
          'used', v_used, 'retry_after_seconds', 3600);
      end if;
    end if;
  end if;

  select count(*) into v_used from public.ai_usage_claims
   where status <> 'released' and claimed_at > now() - interval '24 hours';
  if v_used >= p_platform_daily_limit then
    return jsonb_build_object('allowed', false, 'scope', 'platform_daily', 'limit', p_platform_daily_limit,
      'used', v_used, 'retry_after_seconds', 3600);
  end if;

  insert into public.ai_usage_claims (org_id, user_id, operation, route_key, day, reserved_tokens)
  values (p_org, p_user, p_operation, p_route, v_today, v_reserve)
  returning id into v_id;
  return jsonb_build_object('allowed', true, 'claim_id', v_id);
end;
$$;

-- Deploys can briefly run the previous edge against the migrated database:
-- the old signature still claims, but without a useful token reservation.
create or replace function public.ops_claim_ai_usage(
  p_user uuid,
  p_org uuid,
  p_operation text,
  p_route text,
  p_burst_window_seconds integer,
  p_burst_limit integer,
  p_daily_limit integer,
  p_daily_token_limit integer,
  p_platform_daily_limit integer
)
returns jsonb
language sql
security definer
set search_path = ''
as $$
  select public.ops_claim_ai_usage(
    p_user, p_org, p_operation, p_route, p_burst_window_seconds, p_burst_limit,
    p_daily_limit, p_daily_token_limit, p_platform_daily_limit, 0);
$$;

revoke all on function public.ops_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer, integer)
  from public, anon, authenticated;
grant execute on function public.ops_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer, integer)
  to service_role;
revoke all on function public.ops_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer)
  from public, anon, authenticated;
grant execute on function public.ops_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer)
  to service_role;

-- ── Approval subjects ─────────────────────────────────────────────────────

create or replace function ops_private.ops_approval_subject_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_exists boolean;
  v_reach boolean;
begin
  if new.subject_type not in (
    'crm_opportunities','comms_drafts','tasks','plans','workflows','documents','knowledge_entries',
    'finance_movements','finance_deals','finance_commitments','finance_capital_calls',
    'finance_decisions','gov_records','gov_decisions','gov_filings') then
    raise exception 'bad_subject' using errcode = 'P0001';
  end if;
  v_reach := case
    when new.subject_type in ('crm_opportunities', 'comms_drafts') then
      public.can_reach_module(new.organization_id, 'relationships')
    when new.subject_type in ('tasks', 'plans', 'workflows') then
      public.can_reach_module(new.organization_id, 'work')
    when new.subject_type in ('documents', 'knowledge_entries') then
      public.can_reach_module(new.organization_id, 'records')
    when new.subject_type like 'finance\_%' then
      public.can_reach_module(new.organization_id, 'finance')
    else
      public.can_reach_module(new.organization_id, 'governance')
  end;
  -- The table name is one of the constants above, never the caller's text.
  execute format('select exists (select 1 from public.%I where organization_id = $1 and id = $2)',
                 new.subject_type)
    into v_exists using new.organization_id, new.subject_id;
  if not v_reach or not v_exists then
    raise exception 'bad_subject' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

revoke all on function ops_private.ops_approval_subject_guard() from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_approval_subject_guard() to authenticated, service_role;

drop trigger if exists approvals_subject_guard on public.approvals;
create trigger approvals_subject_guard before insert or update of subject_type, subject_id, organization_id on public.approvals
  for each row execute function ops_private.ops_approval_subject_guard();

-- ── Plan lifecycle and atomic activation ─────────────────────────────────

alter table public.plans
  add column if not exists activation_start date;

create or replace function ops_private.ops_plan_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if new.status not in ('draft', 'proposed') then
      raise exception 'bad_status' using errcode = 'P0001';
    end if;
    new.activated_at := null;
    new.activation_start := null;
    return new;
  end if;

  if new.status <> old.status then
    if not ((old.status = 'draft' and new.status in ('proposed', 'active', 'archived'))
            or (old.status = 'proposed' and new.status in ('draft', 'active', 'archived'))
            or (old.status = 'active' and new.status in ('completed', 'archived'))
            or (old.status = 'completed' and new.status = 'archived')) then
      raise exception 'bad_status' using errcode = 'P0001';
    end if;
  end if;

  if new.status = 'active' and old.status in ('draft', 'proposed') then
    if not exists (select 1 from public.plan_steps where organization_id = new.organization_id and plan_id = new.id) then
      raise exception 'no_steps' using errcode = 'P0001';
    end if;
    -- The act's time is the server's fact; only its start day is chosen.
    new.activated_at := now();
    new.activation_start := coalesce(new.activation_start, (timezone('utc', now()))::date);

    -- The trigger fills every missing step's task. The transition and the
    -- derivation commit or roll back together.
    insert into public.tasks (
      organization_id, title, status, due_at, assignee_member_id,
      source_type, source_id, links
    )
    select st.organization_id,
           st.title,
           'open',
           ((new.activation_start + st.offset_days)::timestamp + time '12:00') at time zone 'UTC',
           st.default_assignee_member_id,
           'plan_step',
           st.id,
           jsonb_build_array(jsonb_build_object('entity_type', 'plans', 'entity_id', new.id))
      from public.plan_steps st
     where st.organization_id = new.organization_id
       and st.plan_id = new.id
       and not exists (
         select 1 from public.tasks t
          where t.organization_id = st.organization_id
            and t.source_type = 'plan_step'
            and t.source_id = st.id
       );
  elsif new.status <> 'active' and old.status <> 'active' then
    new.activation_start := null;
  else
    new.activation_start := old.activation_start;
  end if;
  if tg_op = 'UPDATE'
     and not (new.status = 'active' and old.status in ('draft', 'proposed'))
     and new.activated_at is distinct from old.activated_at then
    new.activated_at := old.activated_at;
  end if;
  return new;
end;
$$;

revoke all on function ops_private.ops_plan_guard() from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_plan_guard() to authenticated, service_role;

drop trigger if exists plans_lifecycle_activation on public.plans;
create trigger plans_lifecycle_activation before insert or update on public.plans
  for each row execute function ops_private.ops_plan_guard();

-- ── Helm draft capabilities ─────────────────────────────────────────────

-- A model draft is still written with the member's own JWT, so the database
-- proves the member may write the module. `helm` provenance, though, is not
-- the member's to mint: ops-ai first files this one-use capability with the
-- service role, and the draft RPC consumes it in the same transaction. The
-- row expires unused; a used one is deleted, so the table does not become a
-- log of the organization's writing.
create table if not exists public.helm_write_tokens (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('comms', 'plan', 'document')),
  expires_at timestamptz not null default (now() + interval '2 minutes'),
  created_at timestamptz not null default now()
);
alter table public.helm_write_tokens enable row level security;
revoke all on public.helm_write_tokens from anon, authenticated;
grant select, insert on public.helm_write_tokens to service_role;
create policy "The service reads write capabilities" on public.helm_write_tokens
  for select to service_role using (true);

-- ── Helm's atomic draft writes ───────────────────────────────────────────

create or replace function ops_private.ops_helm_draft_comms(
  p_org uuid,
  p_channel text,
  p_subject text,
  p_body_en text,
  p_body_fr text,
  p_to_address text,
  p_token uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_draft uuid;
  v_token uuid;
  v_channel text := coalesce(nullif(btrim(p_channel), ''), 'email');
  v_to text := lower(btrim(coalesce(p_to_address, '')));
begin
  if not public.can_write_module(p_org, 'relationships') then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  delete from public.helm_write_tokens
   where id = p_token
     and organization_id = p_org
     and user_id = auth.uid()
     and kind = 'comms'
     and expires_at > now()
  returning id into v_token;
  if v_token is null then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if length(btrim(coalesce(p_subject, ''))) not between 1 and 300 then
    return jsonb_build_object('error', 'bad_params');
  end if;
  if length(coalesce(p_body_en, '')) > 8000 or length(coalesce(p_body_fr, '')) > 8000
     or (btrim(coalesce(p_body_en, '')) = '' and btrim(coalesce(p_body_fr, '')) = '') then
    return jsonb_build_object('error', 'bad_params');
  end if;
  if v_channel not in ('email','letter','message','call','other')
     or (v_to <> '' and (length(v_to) > 254 or v_to !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$')) then
    return jsonb_build_object('error', 'bad_params');
  end if;

  insert into public.comms_drafts (
    organization_id, channel, subject, body_en, body_fr, to_address, status, origin, author_member_id
  ) values (
    p_org, v_channel, btrim(p_subject), coalesce(p_body_en, ''), coalesce(p_body_fr, ''),
    v_to, 'draft', 'helm', public.ops_member_id(p_org)
  ) returning id into v_draft;

  return jsonb_build_object('id', v_draft);
end;
$$;

create or replace function public.ops_helm_draft_comms(
  p_org uuid,
  p_channel text,
  p_subject text,
  p_body_en text,
  p_body_fr text,
  p_to_address text,
  p_token uuid
)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return ops_private.ops_helm_draft_comms(p_org, p_channel, p_subject, p_body_en, p_body_fr, p_to_address, p_token);
end;
$$;

revoke all on function ops_private.ops_helm_draft_comms(uuid, text, text, text, text, text, uuid) from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_helm_draft_comms(uuid, text, text, text, text, text, uuid) to authenticated, service_role;
revoke all on function public.ops_helm_draft_comms(uuid, text, text, text, text, text, uuid) from public, anon;
grant execute on function public.ops_helm_draft_comms(uuid, text, text, text, text, text, uuid) to authenticated, service_role;

create or replace function ops_private.ops_helm_draft_plan(
  p_org uuid,
  p_title text,
  p_steps jsonb,
  p_token uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_plan uuid;
  v_step jsonb;
  v_token uuid;
begin
  if not public.can_write_module(p_org, 'work') then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  delete from public.helm_write_tokens
   where id = p_token
     and organization_id = p_org
     and user_id = auth.uid()
     and kind = 'plan'
     and expires_at > now()
  returning id into v_token;
  if v_token is null then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if length(btrim(coalesce(p_title, ''))) not between 1 and 300 then
    return jsonb_build_object('error', 'blank_title');
  end if;
  if jsonb_typeof(p_steps) <> 'array'
     or jsonb_array_length(p_steps) < 1
     or jsonb_array_length(p_steps) > 30 then
    return jsonb_build_object('error', 'bad_steps');
  end if;
  for v_step in select value from jsonb_array_elements(p_steps) loop
    if jsonb_typeof(v_step) <> 'object'
       or jsonb_typeof(v_step -> 'title') <> 'string'
       or length(btrim(v_step ->> 'title')) not between 1 and 300
       or jsonb_typeof(v_step -> 'offset_days') <> 'number'
       or (v_step ->> 'offset_days') !~ '^[0-9]+$'
       or (v_step ->> 'offset_days')::integer > 3650 then
      return jsonb_build_object('error', 'bad_steps');
    end if;
  end loop;

  insert into public.plans (organization_id, title, status, origin)
  values (p_org, btrim(p_title), 'proposed', 'helm')
  returning id into v_plan;

  insert into public.plan_steps (organization_id, plan_id, position, title, offset_days)
  select p_org, v_plan, row_number() over ()::integer, btrim(x.value ->> 'title'),
         (x.value ->> 'offset_days')::integer
    from jsonb_array_elements(p_steps) as x(value);

  return jsonb_build_object('plan_id', v_plan);
end;
$$;

create or replace function public.ops_helm_draft_plan(p_org uuid, p_title text, p_steps jsonb, p_token uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return ops_private.ops_helm_draft_plan(p_org, p_title, p_steps, p_token);
end;
$$;

revoke all on function ops_private.ops_helm_draft_plan(uuid, text, jsonb, uuid) from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_helm_draft_plan(uuid, text, jsonb, uuid) to authenticated, service_role;
revoke all on function public.ops_helm_draft_plan(uuid, text, jsonb, uuid) from public, anon;
grant execute on function public.ops_helm_draft_plan(uuid, text, jsonb, uuid) to authenticated, service_role;

create or replace function ops_private.ops_helm_draft_document(
  p_org uuid,
  p_title text,
  p_text text,
  p_kind text,
  p_folder_path text,
  p_token uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_document uuid;
  v_version uuid;
  v_hash text;
  v_token uuid;
  v_folder text := coalesce(nullif(btrim(p_folder_path), ''), '/');
  v_kind text := coalesce(nullif(btrim(p_kind), ''), 'other');
begin
  if not public.can_write_module(p_org, 'records') then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  delete from public.helm_write_tokens
   where id = p_token
     and organization_id = p_org
     and user_id = auth.uid()
     and kind = 'document'
     and expires_at > now()
  returning id into v_token;
  if v_token is null then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if length(btrim(coalesce(p_title, ''))) not between 1 and 300 then
    return jsonb_build_object('error', 'blank_title');
  end if;
  if v_folder !~ '^/' or length(v_folder) > 500 then
    return jsonb_build_object('error', 'bad_folder');
  end if;
  if length(v_kind) > 60 then
    return jsonb_build_object('error', 'too_long');
  end if;
  if coalesce(p_text, '') = '' or octet_length(p_text) > 1048576 then
    return jsonb_build_object('error', 'too_long');
  end if;
  v_hash := encode(sha256(convert_to(p_text, 'UTF8')), 'hex');

  insert into public.documents (organization_id, title, folder_path, kind, status)
  values (p_org, btrim(p_title), v_folder, v_kind, 'draft')
  returning id into v_document;

  insert into public.document_versions (
    organization_id, document_id, version_no, storage_path, content, content_hash, author_member_id
  ) values (
    p_org, v_document, 1, p_org::text || '/' || v_document::text || '/v1',
    p_text, v_hash, public.ops_member_id(p_org)
  ) returning id into v_version;

  return jsonb_build_object('document_id', v_document, 'version_id', v_version);
end;
$$;

create or replace function public.ops_helm_draft_document(
  p_org uuid,
  p_title text,
  p_text text,
  p_kind text,
  p_folder_path text,
  p_token uuid
)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return ops_private.ops_helm_draft_document(p_org, p_title, p_text, p_kind, p_folder_path, p_token);
end;
$$;

revoke all on function ops_private.ops_helm_draft_document(uuid, text, text, text, text, uuid) from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_helm_draft_document(uuid, text, text, text, text, uuid) to authenticated, service_role;
revoke all on function public.ops_helm_draft_document(uuid, text, text, text, text, uuid) from public, anon;
grant execute on function public.ops_helm_draft_document(uuid, text, text, text, text, uuid) to authenticated, service_role;

-- ── Long text carries the core's length bounds ───────────────────────────

-- A member may write these rows directly through PostgREST. The database
-- carries the same ceilings as the core so one browser cannot fill the
-- organization's sync and export with unbounded text.
alter table public.crm_companies drop constraint if exists crm_companies_notes_length;
alter table public.crm_companies
  add constraint crm_companies_notes_length check (length(notes_en) <= 20000 and length(notes_fr) <= 20000);
alter table public.crm_activities drop constraint if exists crm_activities_body_length;
alter table public.crm_activities
  add constraint crm_activities_body_length check (length(body_en) <= 20000 and length(body_fr) <= 20000);
alter table public.comms_drafts drop constraint if exists comms_drafts_body_length;
alter table public.comms_drafts
  add constraint comms_drafts_body_length check (length(body_en) <= 50000 and length(body_fr) <= 50000);
alter table public.comms_log drop constraint if exists comms_log_summary_length;
alter table public.comms_log
  add constraint comms_log_summary_length check (length(summary_en) <= 20000 and length(summary_fr) <= 20000);
alter table public.finance_deals drop constraint if exists finance_deals_notes_length;
alter table public.finance_deals
  add constraint finance_deals_notes_length check (length(notes_en) <= 20000 and length(notes_fr) <= 20000);
alter table public.finance_decisions drop constraint if exists finance_decisions_body_length;
alter table public.finance_decisions
  add constraint finance_decisions_body_length check (length(body_en) <= 20000 and length(body_fr) <= 20000);
alter table public.gov_decisions drop constraint if exists gov_decisions_resolution_length;
alter table public.gov_decisions
  add constraint gov_decisions_resolution_length check (length(resolution_en) <= 50000 and length(resolution_fr) <= 50000);
alter table public.knowledge_entries drop constraint if exists knowledge_entries_body_length;
alter table public.knowledge_entries
  add constraint knowledge_entries_body_length check (length(body_en) <= 100000 and length(body_fr) <= 100000);
alter table public.crm_opportunities drop constraint if exists crm_opportunities_lost_reason_length;
alter table public.crm_opportunities
  add constraint crm_opportunities_lost_reason_length check (lost_reason is null or length(lost_reason) <= 1000);
alter table public.approvals drop constraint if exists approvals_note_length;
alter table public.approvals
  add constraint approvals_note_length check (length(note) <= 2000);
create or replace function ops_private.ops_tags_ok(p_tags text[])
returns boolean
language sql
immutable
set search_path = ''
as $$
  select cardinality(p_tags) <= 50
     and not exists (select 1 from unnest(p_tags) as tag where length(tag) > 60);
$$;

revoke all on function ops_private.ops_tags_ok(text[]) from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_tags_ok(text[]) to authenticated, service_role;

alter table public.documents drop constraint if exists documents_tags_shape;
alter table public.documents
  add constraint documents_tags_shape check (ops_private.ops_tags_ok(tags));
alter table public.knowledge_entries drop constraint if exists knowledge_entries_tags_shape;
alter table public.knowledge_entries
  add constraint knowledge_entries_tags_shape check (ops_private.ops_tags_ok(tags));

-- ── Recurrence lineage is server-derived ─────────────────────────────────

-- The sweep writes `tasks.recurrence_of` when it creates a recurring task's
-- next instance. Members may read and carry the value in an unchanged row,
-- but no client may create or rewrite the lineage.
create or replace function ops_private.ops_task_recurrence_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_role = 'authenticated'
     and ((tg_op = 'INSERT' and new.recurrence_of is not null)
          or (tg_op = 'UPDATE' and new.recurrence_of is distinct from old.recurrence_of)) then
    raise exception 'recurrence_by_server' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

drop trigger if exists tasks_recurrence_guard on public.tasks;
create trigger tasks_recurrence_guard before insert or update of recurrence_of on public.tasks
  for each row execute function ops_private.ops_task_recurrence_guard();

revoke all on function ops_private.ops_task_recurrence_guard() from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_task_recurrence_guard() to authenticated, service_role;

-- A task's source (`plan_step`, `workflow_run`, `filing`) is likewise the
-- server's provenance. The activation and workflow RPCs write it inside
-- their transactions; a member may carry it unchanged, never forge it.
create or replace function ops_private.ops_task_source_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_role = 'authenticated'
     and ((tg_op = 'INSERT' and (new.source_type is not null or new.source_id is not null))
          or (tg_op = 'UPDATE' and (new.source_type is distinct from old.source_type
                                    or new.source_id is distinct from old.source_id))) then
    raise exception 'source_by_server' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

drop trigger if exists tasks_source_guard on public.tasks;
create trigger tasks_source_guard before insert or update of source_type, source_id on public.tasks
  for each row execute function ops_private.ops_task_source_guard();

revoke all on function ops_private.ops_task_source_guard() from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_task_source_guard() to authenticated, service_role;

-- ── Assistant provenance is server-derived ───────────────────────────────

-- `helm` means the server's assistant wrote the draft. A member may edit
-- that draft, but may not mint or remove the provenance itself.
create or replace function ops_private.ops_origin_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_role = 'authenticated'
     and ((tg_op = 'INSERT' and new.origin = 'helm')
          or (tg_op = 'UPDATE' and new.origin is distinct from old.origin)) then
    raise exception 'origin_by_server' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

drop trigger if exists plans_origin_guard on public.plans;
create trigger plans_origin_guard before insert or update of origin on public.plans
  for each row execute function ops_private.ops_origin_guard();
drop trigger if exists comms_drafts_origin_guard on public.comms_drafts;
create trigger comms_drafts_origin_guard before insert or update of origin on public.comms_drafts
  for each row execute function ops_private.ops_origin_guard();

revoke all on function ops_private.ops_origin_guard() from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_origin_guard() to authenticated, service_role;

-- ── Member attribution is server-derived ─────────────────────────────────

-- `created_by` was already stamped by migration 0002. These attribution
-- fields carry the same trust boundary: the writer is derived from the
-- caller's membership, never a value a client supplies. A referential
-- action may still clear one when the member goes.
create or replace function ops_private.ops_author_member_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if auth.uid() is not null then
      new.author_member_id := public.ops_member_id(new.organization_id);
    end if;
  else
    new.author_member_id := case when new.author_member_id is null and pg_trigger_depth() > 1 then null
                                 else old.author_member_id end;
  end if;
  return new;
end;
$$;

create or replace function ops_private.ops_logged_member_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if auth.uid() is not null then
      new.logged_by_member_id := public.ops_member_id(new.organization_id);
    end if;
  else
    new.logged_by_member_id := case when new.logged_by_member_id is null and pg_trigger_depth() > 1 then null
                                    else old.logged_by_member_id end;
  end if;
  return new;
end;
$$;

drop trigger if exists crm_activities_author_guard on public.crm_activities;
create trigger crm_activities_author_guard before insert or update on public.crm_activities
  for each row execute function ops_private.ops_author_member_guard();
drop trigger if exists comms_drafts_author_guard on public.comms_drafts;
create trigger comms_drafts_author_guard before insert or update on public.comms_drafts
  for each row execute function ops_private.ops_author_member_guard();
drop trigger if exists document_versions_author_guard on public.document_versions;
create trigger document_versions_author_guard before insert or update on public.document_versions
  for each row execute function ops_private.ops_author_member_guard();
drop trigger if exists finance_decisions_author_guard on public.finance_decisions;
create trigger finance_decisions_author_guard before insert or update on public.finance_decisions
  for each row execute function ops_private.ops_author_member_guard();
drop trigger if exists comms_log_logged_guard on public.comms_log;
create trigger comms_log_logged_guard before insert or update on public.comms_log
  for each row execute function ops_private.ops_logged_member_guard();

revoke all on function ops_private.ops_author_member_guard() from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_author_member_guard() to authenticated, service_role;
revoke all on function ops_private.ops_logged_member_guard() from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_logged_member_guard() to authenticated, service_role;

-- ── The sweep's atomic workflow firing ───────────────────────────────────

create or replace function ops_private.ops_fire_workflow(
  p_workflow uuid,
  p_sweep_run uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_wf record;
  v_run uuid;
  v_step jsonb;
begin
  select id, organization_id, steps into v_wf from public.workflows where id = p_workflow;
  if v_wf.id is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  if jsonb_typeof(v_wf.steps) <> 'array' or jsonb_array_length(v_wf.steps) = 0 then
    insert into public.workflow_runs (
      organization_id, workflow_id, status, ops_sweep_run_id, error
    ) values (
      v_wf.organization_id, v_wf.id, 'failed', p_sweep_run, 'no_steps'
    ) returning id into v_run;
    return jsonb_build_object('error', 'no_steps', 'id', v_run);
  end if;

  insert into public.workflow_runs (organization_id, workflow_id, status, ops_sweep_run_id)
  values (v_wf.organization_id, v_wf.id, 'running', p_sweep_run)
  returning id into v_run;

  for v_step in select value from jsonb_array_elements(v_wf.steps) loop
    insert into public.tasks (organization_id, title, status, source_type, source_id)
    values (v_wf.organization_id, left(btrim(v_step ->> 'title'), 300), 'open', 'workflow_run', v_run);
  end loop;

  update public.workflow_runs set status = 'done' where id = v_run;
  return jsonb_build_object('id', v_run);
end;
$$;

create or replace function public.ops_fire_workflow(p_workflow uuid, p_sweep_run uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return ops_private.ops_fire_workflow(p_workflow, p_sweep_run);
end;
$$;

revoke all on function ops_private.ops_fire_workflow(uuid, uuid) from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_fire_workflow(uuid, uuid) to service_role;
revoke all on function public.ops_fire_workflow(uuid, uuid) from public, anon, authenticated;
grant execute on function public.ops_fire_workflow(uuid, uuid) to service_role;

-- ── Document versions the server numbers and files ───────────────────────
-- A version is immutable, so a client cannot renumber it after a collision.
-- The server serializes inserts for the document, gives the version the next
-- number itself, and files it as the document's current version in the same
-- transaction; the document pointer is never a value a client writes.
create or replace function ops_private.ops_document_version_number()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_next integer;
  v_given integer;
begin
  perform pg_advisory_xact_lock(hashtextextended(new.document_id::text, 0));
  select coalesce(max(v.version_no), 0) + 1 into v_next
    from public.document_versions v
   where v.organization_id = new.organization_id
     and v.document_id = new.document_id;
  v_given := new.version_no;
  new.version_no := v_next;
  if new.storage_path = format('%s/%s/v%s', new.organization_id, new.document_id, v_given) then
    new.storage_path := format('%s/%s/v%s', new.organization_id, new.document_id, v_next);
  end if;
  return new;
end;
$$;

create or replace function ops_private.ops_document_version_current()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.documents d
     set current_version_id = new.id,
         content_hash = new.content_hash
   where d.organization_id = new.organization_id
     and d.id = new.document_id;
  return null;
end;
$$;

create or replace function ops_private.ops_document_version_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  -- The nested update from document_versions' own trigger is the server
  -- writing. Any direct write keeps the derived pointer and hash as they were.
  if pg_trigger_depth() > 1 then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.current_version_id := null;
    new.content_hash := null;
  else
    new.current_version_id := old.current_version_id;
    new.content_hash := old.content_hash;
  end if;
  return new;
end;
$$;

drop trigger if exists document_versions_number on public.document_versions;
create trigger document_versions_number before insert on public.document_versions
  for each row execute function ops_private.ops_document_version_number();
drop trigger if exists document_versions_current on public.document_versions;
create trigger document_versions_current after insert on public.document_versions
  for each row execute function ops_private.ops_document_version_current();
drop trigger if exists documents_version_guard on public.documents;
create trigger documents_version_guard before insert or update on public.documents
  for each row execute function ops_private.ops_document_version_guard();

revoke all on function ops_private.ops_document_version_number() from public, anon, authenticated, service_role;
revoke all on function ops_private.ops_document_version_current() from public, anon, authenticated, service_role;
revoke all on function ops_private.ops_document_version_guard() from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_document_version_number() to authenticated, service_role;
grant execute on function ops_private.ops_document_version_current() to authenticated, service_role;
grant execute on function ops_private.ops_document_version_guard() to authenticated, service_role;


commit;
