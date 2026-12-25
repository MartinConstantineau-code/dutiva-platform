-- ADR-0037 migration 0039: append-only hash-chained dispatcher action audit.
-- These rows record accepted and refused dispatcher database actions. They are
-- evidence only; they do not authorize dispatch, prove network delivery, device
-- execution, device stop/rollback, data access or production connectivity.
-- No tenant or service read/export surface is added here.

create table public.sentinel_managed_audit_events (
  sequence bigint generated always as identity,
  id uuid not null default gen_random_uuid(),
  organization_id uuid not null,
  command_id uuid,
  action text not null,
  outcome text not null,
  actor_role text not null check (actor_role ~ '^[a-z0-9_]{1,64}$'),
  detail jsonb not null default '{}'::jsonb check (jsonb_typeof(detail)='object'),
  created_at timestamptz not null,
  previous_hash text check (previous_hash is null or previous_hash ~ '^[0-9a-f]{64}$'),
  row_hash text not null check (row_hash ~ '^[0-9a-f]{64}$'),
  primary key (sequence),
  unique (id),
  check (
    (action='begin_dispatch' and outcome in ('claimed','already_claimed','refused'))
    or (action='recheck_execution' and outcome in ('ready','refused'))
    or (action='dispatch_work' and outcome in ('returned','refused'))
  )
);
alter table public.sentinel_managed_audit_events enable row level security;
create index sentinel_managed_audit_events_org_idx
  on public.sentinel_managed_audit_events (organization_id, sequence);
create index sentinel_managed_audit_events_command_idx
  on public.sentinel_managed_audit_events (organization_id, command_id, sequence);

revoke all on public.sentinel_managed_audit_events
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier,
    sentinel_dispatcher;
revoke all on sequence public.sentinel_managed_audit_events_sequence_seq
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier,
    sentinel_dispatcher;

comment on table public.sentinel_managed_audit_events is
  'ADR-0037 append-only hash-chained managed dispatcher action evidence; not execution or connectivity proof.';

create function sentinel_private.sentinel_managed_audit_immutable()
returns trigger language plpgsql set search_path=''
as $$
begin
  raise exception 'managed audit events are immutable';
end;
$$;

create trigger sentinel_managed_audit_events_no_update
  before update or delete on public.sentinel_managed_audit_events
  for each row execute function sentinel_private.sentinel_managed_audit_immutable();
create trigger sentinel_managed_audit_events_no_truncate
  before truncate on public.sentinel_managed_audit_events
  for each statement execute function sentinel_private.sentinel_managed_audit_immutable();

-- A per-organization advisory lock serializes chain extension without making
-- unrelated organizations wait for one another. The canonical row bytes use
-- integer microseconds since the Unix epoch so timestamp rendering/timezone
-- cannot change the hash. Detail is currently always the empty object for
-- dispatcher actions; it is part of the canonical form so later evidence
-- cannot be added without changing the row hash.
create function sentinel_private.sentinel_managed_audit_append(
  p_org uuid,p_command uuid,p_action text,p_outcome text,p_actor_role text,p_detail jsonb
) returns void language plpgsql security definer set search_path=''
as $$
declare
  v_detail jsonb := coalesce(p_detail,'{}'::jsonb);
  v_previous text;
  v_at timestamptz;
  v_epoch_microseconds bigint;
  v_canonical text;
  v_hash text;
begin
  if p_org is null or p_action is null or p_outcome is null
     or p_actor_role is null or p_actor_role !~ '^[a-z0-9_]{1,64}$'
     or jsonb_typeof(v_detail) is distinct from 'object' then
    raise exception 'bad managed audit event';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_org::text,37));
  select row_hash into v_previous
    from public.sentinel_managed_audit_events
   where organization_id=p_org
   order by sequence desc
   limit 1;
  v_at := pg_catalog.clock_timestamp();
  v_epoch_microseconds := pg_catalog.floor(extract(epoch from v_at) * 1000000)::bigint;
  v_canonical := 'DUTIVA-SENTINEL-MANAGED-AUDIT-V1' || chr(10)
    || p_org::text || chr(10)
    || coalesce(p_command::text,'') || chr(10)
    || p_action || chr(10)
    || p_outcome || chr(10)
    || p_actor_role || chr(10)
    || v_detail::text || chr(10)
    || v_epoch_microseconds::text || chr(10)
    || coalesce(v_previous,'');
  v_hash := pg_catalog.encode(extensions.digest(pg_catalog.convert_to(v_canonical,'UTF8'),'sha256'),'hex');
  insert into public.sentinel_managed_audit_events
    (organization_id,command_id,action,outcome,actor_role,detail,created_at,previous_hash,row_hash)
    values (p_org,p_command,p_action,p_outcome,p_actor_role,v_detail,v_at,v_previous,v_hash);
end;
$$;

revoke all on function
  sentinel_private.sentinel_managed_audit_append(uuid,uuid,text,text,text,jsonb),
  sentinel_private.sentinel_managed_audit_immutable()
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier,
    sentinel_dispatcher;

comment on function sentinel_private.sentinel_managed_audit_append(uuid,uuid,text,text,text,jsonb) is
  'ADR-0037 internal append-only hash-chain writer for managed audit evidence.';

-- Instrument first-dispatch claiming. Audit failure is deliberately fatal:
-- without protected evidence the privileged action does not commit.
create or replace function sentinel_private.sentinel_managed_begin_dispatch(
  p_org uuid,p_command uuid
) returns text language plpgsql security definer set search_path=''
as $$
declare
  v_state text;
  v_outcome text;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or p_org is null or p_command is null then
    return 'refused';
  end if;

  v_state := sentinel_private.sentinel_managed_dispatch_authority_state(
    p_org,p_command,true);
  if v_state='already_claimed' then
    v_outcome := 'already_claimed';
  elsif v_state<>'unclaimed' then
    v_outcome := 'refused';
  else
    insert into public.sentinel_managed_dispatch_claims
      (organization_id,command_id,claimed_at)
      values (p_org,p_command,pg_catalog.clock_timestamp());
    v_outcome := 'claimed';
  end if;

  perform sentinel_private.sentinel_managed_audit_append(
    p_org,p_command,'begin_dispatch',v_outcome,'sentinel_dispatcher','{}'::jsonb);
  return v_outcome;
end $$;

create or replace function sentinel_private.sentinel_managed_recheck_execution(
  p_org uuid,p_command uuid
) returns text language plpgsql security definer set search_path=''
as $$
declare
  v_state text;
  v_outcome text;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or p_org is null or p_command is null then
    return 'refused';
  end if;

  v_state := sentinel_private.sentinel_managed_dispatch_authority_state(
    p_org,p_command,false);
  if v_state='current' then
    v_outcome := 'ready';
  else
    v_outcome := 'refused';
  end if;

  perform sentinel_private.sentinel_managed_audit_append(
    p_org,p_command,'recheck_execution',v_outcome,'sentinel_dispatcher','{}'::jsonb);
  return v_outcome;
end $$;

create or replace function sentinel_private.sentinel_managed_dispatch_work(
  p_org uuid,p_command uuid
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare
  v_state text;
  v_command public.sentinel_managed_commands%rowtype;
  v_plan public.sentinel_managed_plans%rowtype;
  v_enrollment public.sentinel_managed_enrollments%rowtype;
  v_signer_key public.sentinel_managed_signer_keys%rowtype;
  v_result jsonb;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or p_org is null or p_command is null then
    return null;
  end if;

  v_result := null;
  v_state := sentinel_private.sentinel_managed_dispatch_authority_state(
    p_org,p_command,false);
  if v_state='current' then
    select * into v_command from public.sentinel_managed_commands
      where organization_id=p_org and id=p_command;
    select * into v_plan from public.sentinel_managed_plans
      where organization_id=p_org and id=v_command.plan_id;
    select * into v_enrollment from public.sentinel_managed_enrollments
      where organization_id=p_org and asset_id=v_command.asset_id
        and id=v_command.enrollment_id;
    select * into v_signer_key from public.sentinel_managed_signer_keys
      where organization_id=p_org and key_id=v_command.signer_key_id;
    if v_command.id is not null and v_plan.id is not null
       and v_enrollment.id is not null and v_signer_key.key_id is not null
       and v_command.nonce=v_command.command_digest
       and v_command.issued_at=pg_catalog.date_trunc('second',v_command.issued_at)
       and v_command.expires_at=pg_catalog.date_trunc('second',v_command.expires_at)
       and v_plan.parameters_digest=pg_catalog.encode(extensions.digest(v_plan.parameters,'sha256'),'hex')
       and v_signer_key.key_fingerprint=v_command.signer_key_fingerprint then
      v_result := pg_catalog.jsonb_build_object(
        'envelope',pg_catalog.jsonb_build_object(
          'key_id',v_command.signer_key_id,
          'command_id',v_command.id::text,
          'tenant_id',v_command.organization_id::text,
          'asset_id',v_command.asset_id::text,
          'enrollment_id',v_command.enrollment_id::text,
          'actor_id',v_plan.actor_id::text,
          'grant_id',v_plan.grant_id::text,
          'approval_id',v_command.approval_id::text,
          'capability',v_plan.capability,
          'policy_version',v_plan.policy_version::text,
          'parameters_sha256',v_plan.parameters_digest,
          'issued_at',pg_catalog.floor(extract(epoch from v_command.issued_at))::bigint::text,
          'expires_at',pg_catalog.floor(extract(epoch from v_command.expires_at))::bigint::text
        ),
        'signature_hex',v_command.signature_hex,
        'parameters_hex',pg_catalog.encode(v_plan.parameters,'hex'),
        'device_public_key_hex',v_enrollment.public_key_hex,
        'device_key_fingerprint',v_enrollment.key_fingerprint,
        'signer_public_key_hex',v_signer_key.public_key_hex,
        'signer_key_fingerprint',v_signer_key.key_fingerprint
      );
    end if;
  end if;

  perform sentinel_private.sentinel_managed_audit_append(
    p_org,p_command,'dispatch_work',
    case when v_result is null then 'refused' else 'returned' end,
    'sentinel_dispatcher','{}'::jsonb);
  return v_result;
end $$;
