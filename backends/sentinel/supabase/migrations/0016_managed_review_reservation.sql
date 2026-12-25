-- ADR-0037 migration: reserve an immutable approved plan for review once.
-- This is NOT command authorization, signature verification or dispatch.
-- Requires 0015. Review and test against the real PostgreSQL backend first.

create table public.sentinel_managed_approval_withdrawals (
  organization_id uuid not null,
  plan_id uuid not null,
  withdrawn_by uuid not null,
  created_at timestamptz not null default now(),
  primary key (organization_id, plan_id),
  foreign key (organization_id, plan_id)
    references public.sentinel_managed_approvals(organization_id, plan_id) on delete cascade
);

create table public.sentinel_managed_review_reservations (
  organization_id uuid not null,
  plan_id uuid not null,
  actor_id uuid not null,
  parameters_digest text not null check (parameters_digest ~ '^[0-9a-f]{64}$'),
  reserved_at timestamptz not null,
  primary key (organization_id, plan_id),
  foreign key (organization_id, plan_id)
    references public.sentinel_managed_approvals(organization_id, plan_id) on delete cascade
);

alter table public.sentinel_managed_approval_withdrawals enable row level security;
alter table public.sentinel_managed_review_reservations enable row level security;
revoke all on public.sentinel_managed_approval_withdrawals,
  public.sentinel_managed_review_reservations from public, anon, authenticated, service_role;
grant select, insert on public.sentinel_managed_approval_withdrawals to service_role;
grant select on public.sentinel_managed_review_reservations to service_role;

-- Only a future trusted service may call this. Actor identity and proof of
-- possession must be authenticated by that service before calling.
-- The return value is intentionally a review reservation, not permission
-- to execute. There is no command envelope, signer or agent in this path.
create function sentinel_private.sentinel_managed_reserve_review(
  p_org uuid, p_plan uuid, p_actor uuid, p_digest text
) returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_plan public.sentinel_managed_plans%rowtype;
  v_enrollment public.sentinel_managed_enrollments%rowtype;
  v_grant public.sentinel_managed_grants%rowtype;
  v_approval public.sentinel_managed_approvals%rowtype;
  v_now timestamptz;
  v_count integer;
  v_people uuid[];
begin
  -- A fresh statement snapshot after lock acquisition is needed to see
  -- committed revocations. Do not support other isolation modes yet.
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or p_org is null or p_plan is null or p_actor is null
     or p_digest is null or p_digest !~ '^[0-9a-f]{64}$' then
    return 'refused';
  end if;

  select * into v_plan from public.sentinel_managed_plans
    where organization_id=p_org and id=p_plan;
  if not found or v_plan.actor_id <> p_actor or v_plan.parameters_digest <> p_digest then
    return 'refused';
  end if;

  -- Lock in parent-to-child order. FOR UPDATE on the referenced keys
  -- also conflicts with foreign-key key-share locks for revocation inserts.
  -- Runtime writers must follow this order; deadlock/serialization errors
  -- are not successes. This behavior needs concurrent PostgreSQL tests.
  perform 1 from public.organizations
    where id=p_org and deletion_requested_at is null for update;
  if not found then return 'refused'; end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=v_plan.asset_id
      and archived_at is null and kind in ('host','device') for update;
  if not found then return 'refused'; end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=v_plan.asset_id
      and id=v_plan.enrollment_id for update;
  if not found then return 'refused'; end if;
  select * into v_grant from public.sentinel_managed_grants
    where organization_id=p_org and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and id=v_plan.grant_id for update;
  if not found then return 'refused'; end if;
  -- Re-read immutable plan under lock and verify the original binding.
  perform 1 from public.sentinel_managed_plans
    where organization_id=p_org and id=p_plan and actor_id=p_actor
      and parameters_digest=p_digest and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and grant_id=v_plan.grant_id
      and capability=v_plan.capability and policy_version=v_plan.policy_version
      and expires_at=v_plan.expires_at for update;
  if not found then return 'refused'; end if;
  select * into v_approval from public.sentinel_managed_approvals
    where organization_id=p_org and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and plan_id=p_plan for update;
  if not found then return 'refused'; end if;

  -- Conservative initial migration: every named actor must remain an
  -- owner/admin. Future delegated grant semantics are a separate change.
  v_people := array[p_actor,v_enrollment.enrolled_by,v_grant.granted_by,v_approval.approved_by];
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
  if v_now >= v_enrollment.expires_at or v_now >= v_grant.expires_at
     or v_now >= v_plan.expires_at or v_now >= v_approval.expires_at
     or exists (select 1 from public.sentinel_managed_enrollment_revocations
       where organization_id=p_org and enrollment_id=v_plan.enrollment_id)
     or exists (select 1 from public.sentinel_managed_grant_revocations
       where organization_id=p_org and grant_id=v_plan.grant_id)
     or exists (select 1 from public.sentinel_managed_approval_withdrawals
       where organization_id=p_org and plan_id=p_plan)
     or exists (select 1 from public.sentinel_managed_enrollments e
       where e.organization_id=p_org and e.asset_id=v_plan.asset_id
         and e.id<>v_plan.enrollment_id and e.expires_at>v_now
         and not exists (select 1 from public.sentinel_managed_enrollment_revocations r
           where r.organization_id=p_org and r.enrollment_id=e.id)) then
    return 'refused';
  end if;

  insert into public.sentinel_managed_review_reservations
    (organization_id,plan_id,actor_id,parameters_digest,reserved_at)
    values (p_org,p_plan,p_actor,p_digest,v_now)
    on conflict (organization_id,plan_id) do nothing;
  get diagnostics v_count = row_count;
  if v_count=1 then return 'reserved_for_review'; end if;
  return 'already_reserved';
end;
$$;

revoke all on function sentinel_private.sentinel_managed_reserve_review(uuid,uuid,uuid,text)
  from public, anon, authenticated, service_role;
grant execute on function sentinel_private.sentinel_managed_reserve_review(uuid,uuid,uuid,text)
  to service_role;

create function public.sentinel_managed_reserve_review(
  p_org uuid, p_plan uuid, p_actor uuid, p_digest text
) returns text
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_managed_reserve_review(p_org,p_plan,p_actor,p_digest);
end;
$$;

revoke all on function public.sentinel_managed_reserve_review(uuid,uuid,uuid,text)
  from public, anon, authenticated, service_role;
grant execute on function public.sentinel_managed_reserve_review(uuid,uuid,uuid,text)
  to service_role;

comment on function public.sentinel_managed_reserve_review(uuid,uuid,uuid,text) is
  'ADR-0037: one review reservation only, never permission to execute.';
