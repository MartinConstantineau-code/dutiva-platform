-- ADR-0037 migration 0035: atomic inert dispatch claims for admitted managed
-- commands. A claim is only the database reservation a future dispatcher must
-- hold before sending work. It is not proof of network dispatch, device
-- execution, device stop/rollback, data access or production connectivity.

-- The dispatcher is a separate no-login principal. It cannot admit commands,
-- record receipts, enroll devices, cancel commands or scan authority tables;
-- it may only use the guarded claim RPC below. Production credential
-- provisioning, deployment, transport and dispatcher implementation remain open.
do $$
begin
  create role sentinel_dispatcher nologin;
exception when duplicate_object then null;
end $$;
do $$
begin
  if exists (select 1 from pg_catalog.pg_roles where rolname='authenticator') then
    execute 'grant sentinel_dispatcher to authenticator';
  end if;
end $$;

grant usage on schema sentinel_private to sentinel_dispatcher;

create table public.sentinel_managed_dispatch_claims (
  organization_id uuid not null,
  command_id uuid not null,
  claimed_at timestamptz not null,
  primary key (organization_id, command_id),
  foreign key (organization_id, command_id)
    references public.sentinel_managed_commands(organization_id, id) on delete cascade
);
alter table public.sentinel_managed_dispatch_claims enable row level security;
revoke all on public.sentinel_managed_dispatch_claims
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier,
    sentinel_dispatcher;
comment on table public.sentinel_managed_dispatch_claims is
  'ADR-0037 atomic first-dispatch claim evidence. A claim is not proof of network dispatch or device execution.';

-- The first claim must atomically revalidate current authority. Returning
-- 'already_claimed' reconciles a lost response without adding a fact, even
-- after later revocation or expiry. A new claim is refused after cancellation,
-- any receipt outcome, terminal or nonterminal authority loss, pause, archival,
-- organization deletion, expiry or signer revocation. In particular, a
-- partial/unknown receipt blocks automatic redispatch until an explicit
-- reconciliation design exists; this function deliberately does not invent one.
create function sentinel_private.sentinel_managed_begin_dispatch(
  p_org uuid,p_command uuid
) returns text language plpgsql security definer set search_path=''
as $$
declare
  v_org public.organizations%rowtype;
  v_asset public.sentinel_assets%rowtype;
  v_enrollment public.sentinel_managed_enrollments%rowtype;
  v_grant public.sentinel_managed_grants%rowtype;
  v_plan public.sentinel_managed_plans%rowtype;
  v_approval public.sentinel_managed_approvals%rowtype;
  v_command public.sentinel_managed_commands%rowtype;
  v_signer_key public.sentinel_managed_signer_keys%rowtype;
  v_now timestamptz;
  v_people uuid[];
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or p_org is null or p_command is null then
    return 'refused';
  end if;

  -- Lock parent-to-child in the same organization serialization order as
  -- admission, cancellation, revocation and receipts. Read the immutable
  -- command/plan identities only after that parent lock exists.
  select * into v_org from public.organizations where id=p_org for update;
  if not found then return 'refused'; end if;

  select * into v_command from public.sentinel_managed_commands
    where organization_id=p_org and id=p_command;
  if not found then return 'refused'; end if;
  select * into v_plan from public.sentinel_managed_plans
    where organization_id=p_org and id=v_command.plan_id;
  if not found then return 'refused'; end if;

  select * into v_asset from public.sentinel_assets
    where organization_id=p_org and id=v_command.asset_id for update;
  if not found then return 'refused'; end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=v_command.asset_id
      and id=v_command.enrollment_id for update;
  if not found then return 'refused'; end if;
  select * into v_grant from public.sentinel_managed_grants
    where organization_id=p_org and asset_id=v_command.asset_id
      and enrollment_id=v_command.enrollment_id and id=v_plan.grant_id for update;
  if not found then return 'refused'; end if;
  perform 1 from public.sentinel_managed_plans
    where organization_id=p_org and id=v_plan.id and asset_id=v_command.asset_id
      and enrollment_id=v_command.enrollment_id and grant_id=v_grant.id
      and actor_id=v_plan.actor_id and capability=v_plan.capability
      and policy_version=v_plan.policy_version
      and parameters_digest=v_plan.parameters_digest and expires_at=v_plan.expires_at
    for update;
  if not found then return 'refused'; end if;
  select * into v_approval from public.sentinel_managed_approvals
    where organization_id=p_org and asset_id=v_command.asset_id
      and enrollment_id=v_command.enrollment_id and plan_id=v_plan.id
      and id=v_command.approval_id for update;
  if not found then return 'refused'; end if;
  perform 1 from public.sentinel_managed_commands
    where organization_id=p_org and id=p_command for update;
  if not found then return 'refused'; end if;

  -- The claim identity is the command identity. A repeated call after a lost
  -- response adds no fact, so it reconciles even if authority later changed.
  if exists (select 1 from public.sentinel_managed_dispatch_claims
    where organization_id=p_org and command_id=p_command) then
    return 'already_claimed';
  end if;

  select * into v_signer_key from public.sentinel_managed_signer_keys
    where organization_id=p_org and key_id=v_command.signer_key_id for share;
  if not found or v_signer_key.revoked_at is not null
     or v_signer_key.key_fingerprint<>v_command.signer_key_fingerprint then
    return 'refused';
  end if;

  v_people := array[v_plan.actor_id,v_enrollment.enrolled_by,v_grant.granted_by,v_approval.approved_by];
  perform 1 from public.organization_members
    where organization_id=p_org and user_id=any(v_people)
    order by user_id for share;
  if exists (select 1 from pg_catalog.unnest(v_people) as person(user_id)
    where not exists (select 1 from public.organization_members m
      where m.organization_id=p_org and m.user_id=person.user_id
        and m.role in ('owner','admin'))) then
    return 'refused';
  end if;

  v_now := pg_catalog.clock_timestamp();
  if v_org.deletion_requested_at is not null
     or v_org.managed_execution_paused_at is not null
     or v_asset.archived_at is not null
     or v_asset.kind not in ('host','device')
     or v_now >= v_command.expires_at
     or v_now >= v_enrollment.expires_at or v_now >= v_grant.expires_at
     or v_now >= v_plan.expires_at or v_now >= v_approval.expires_at
     or exists (select 1 from public.sentinel_managed_enrollment_revocations
       where organization_id=p_org and enrollment_id=v_enrollment.id)
     or exists (select 1 from public.sentinel_managed_grant_revocations
       where organization_id=p_org and grant_id=v_grant.id)
     or exists (select 1 from public.sentinel_managed_approval_withdrawals
       where organization_id=p_org and plan_id=v_plan.id)
     or exists (select 1 from public.sentinel_managed_enrollments e
       where e.organization_id=p_org and e.asset_id=v_asset.id
         and e.id<>v_enrollment.id and e.expires_at>v_now
         and not exists (select 1 from public.sentinel_managed_enrollment_revocations r
           where r.organization_id=p_org and r.enrollment_id=e.id))
     or exists (select 1 from public.sentinel_managed_command_cancellations
       where organization_id=p_org and command_id=p_command)
     or exists (select 1 from public.sentinel_managed_command_receipts
       where organization_id=p_org and command_id=p_command) then
    return 'refused';
  end if;

  insert into public.sentinel_managed_dispatch_claims
    (organization_id,command_id,claimed_at)
    values (p_org,p_command,v_now);
  return 'claimed';
end $$;

create function public.sentinel_managed_begin_dispatch(
  p_org uuid,p_command uuid
) returns text language plpgsql security invoker set search_path=''
as $$
begin
  return sentinel_private.sentinel_managed_begin_dispatch(p_org,p_command);
end;
$$;

revoke all on function
  sentinel_private.sentinel_managed_begin_dispatch(uuid,uuid),
  public.sentinel_managed_begin_dispatch(uuid,uuid)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier,
    sentinel_dispatcher;
grant execute on function
  sentinel_private.sentinel_managed_begin_dispatch(uuid,uuid),
  public.sentinel_managed_begin_dispatch(uuid,uuid)
  to sentinel_dispatcher;

comment on function public.sentinel_managed_begin_dispatch(uuid,uuid) is
  'ADR-0037 atomic first-dispatch claim for the dedicated dispatcher principal; not network dispatch or device execution proof.';
