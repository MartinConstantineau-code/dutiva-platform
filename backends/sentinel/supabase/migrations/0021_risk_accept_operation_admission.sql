-- Idempotent server admission for formal risk accepts. A risk accept is an
-- immutable organization verdict input, not a last-write-wins document: the
-- locally minted row id is its exact operation identity. A retry after a lost
-- response replays that admission; the same id with different facts conflicts.
-- The mutation, finding dismissal and receipt are one database transaction.

create table public.sentinel_risk_accept_operations (
  operation_id uuid primary key,
  organization_id uuid not null references public.organizations(id) on delete cascade,
  finding_id uuid not null,
  reason text not null,
  expires_at timestamptz not null,
  risk_accept_id uuid not null references public.sentinel_risk_accepts(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

alter table public.sentinel_risk_accept_operations enable row level security;
revoke all on public.sentinel_risk_accept_operations from public, anon, authenticated, service_role;
comment on table public.sentinel_risk_accept_operations is
  'Exact server admission receipts for risk accepts; not a readable member table.';

create function sentinel_private.sentinel_admit_risk_accept(
  p_org uuid,
  p_operation_id uuid,
  p_finding_id uuid,
  p_reason text,
  p_expires_at timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_caller uuid := auth.uid();
  v_now timestamptz := pg_catalog.clock_timestamp();
  v_receipt public.sentinel_risk_accept_operations%rowtype;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or v_caller is null or p_org is null or p_operation_id is null
     or p_finding_id is null or p_expires_at is null then
    return jsonb_build_object('error', 'invalid');
  end if;
  if nullif(btrim(p_reason), '') is null or pg_catalog.length(p_reason) > 4000 then
    return jsonb_build_object('error', 'blank_reason');
  end if;
  perform 1 from public.organizations
   where id = p_org and deletion_requested_at is null
   for update;
  if not found then
    return jsonb_build_object('error', 'no_organization');
  end if;
  -- Authority is locked inside the organization serialization point: a
  -- concurrent demotion or removal cannot be spent after it commits.
  perform 1 from public.organization_members
   where organization_id = p_org and user_id = v_caller and role in ('owner','admin')
   for share;
  if not found then
    return jsonb_build_object('error', 'admin_only');
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext(p_operation_id::text));
  select * into v_receipt from public.sentinel_risk_accept_operations
   where operation_id = p_operation_id;
  if found then
    if v_receipt.organization_id = p_org
       and v_receipt.finding_id = p_finding_id
       and v_receipt.reason = p_reason
       and v_receipt.expires_at = p_expires_at then
      return jsonb_build_object(
        'ok', true,
        'replayed', true,
        'risk_accept_id', v_receipt.risk_accept_id
      );
    end if;
    return jsonb_build_object('error', 'key_conflict');
  end if;

  -- First admission is validated against the state at that moment. The
  -- receipt check above stays first so a later resolution or expiry cannot
  -- erase the evidence that this exact operation already succeeded.
  if p_expires_at <= v_now or p_expires_at > v_now + interval '365 days' then
    return jsonb_build_object('error', 'bad_expiry');
  end if;
  perform 1 from public.sentinel_findings
   where organization_id = p_org and id = p_finding_id
   for update;
  if not found then
    return jsonb_build_object('error', 'not_found');
  end if;
  if exists (select 1 from public.sentinel_findings
    where organization_id = p_org and id = p_finding_id and status = 'resolved') then
    return jsonb_build_object('error', 'resolved');
  end if;

  insert into public.sentinel_risk_accepts
    (id, organization_id, finding_id, reason, expires_at)
  values
    (p_operation_id, p_org, p_finding_id, p_reason, p_expires_at);
  return jsonb_build_object(
    'ok', true,
    'replayed', false,
    'risk_accept_id', p_operation_id
  );
end;
$$;

revoke all on function sentinel_private.sentinel_admit_risk_accept(uuid,uuid,uuid,text,timestamptz)
  from public, anon, authenticated, service_role;
grant execute on function sentinel_private.sentinel_admit_risk_accept(uuid,uuid,uuid,text,timestamptz)
  to authenticated;

create function public.sentinel_admit_risk_accept(
  p_org uuid,
  p_operation_id uuid,
  p_finding_id uuid,
  p_reason text,
  p_expires_at timestamptz
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_admit_risk_accept(
    p_org, p_operation_id, p_finding_id, p_reason, p_expires_at);
end;
$$;

revoke all on function public.sentinel_admit_risk_accept(uuid,uuid,uuid,text,timestamptz)
  from public, anon, authenticated, service_role;
grant execute on function public.sentinel_admit_risk_accept(uuid,uuid,uuid,text,timestamptz)
  to authenticated;

-- A legacy direct insert is still admitted by the existing row security and is
-- receipted here with its immutable facts. Updated clients use the RPC, whose
-- exact retry can therefore reconcile either path after a lost response.
create function public.sentinel_risk_accept_receipt()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.sentinel_risk_accept_operations
    (operation_id, organization_id, finding_id, reason, expires_at, risk_accept_id, created_by)
  values
    (new.id, new.organization_id, new.finding_id, new.reason, new.expires_at, new.id, auth.uid())
  on conflict (operation_id) do nothing;
  return null;
end;
$$;

revoke all on function public.sentinel_risk_accept_receipt()
  from public, anon, authenticated, service_role;

create trigger sentinel_risk_accepts_receipt
  after insert on public.sentinel_risk_accepts
  for each row execute function public.sentinel_risk_accept_receipt();

comment on function public.sentinel_admit_risk_accept(uuid,uuid,uuid,text,timestamptz) is
  'Atomically admit a risk accept exactly once by operation id; exact replay returns the receipt and altered reuse conflicts.';
