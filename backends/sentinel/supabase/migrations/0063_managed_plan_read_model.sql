-- ADR-0037 migration 0063: administrator-only managed-plan review read model.
-- It exposes the exact immutable plan, parameter and approval evidence a
-- tenant administrator needs to review an operation. This remains a database
-- snapshot only: it is not command admission, network delivery, device
-- execution, rollback or connectivity proof. Membership identifiers are
-- non-secret organizational row identifiers; auth user identifiers, secrets,
-- token digests and device key material are never exposed here.

create index sentinel_managed_plans_review_page
  on public.sentinel_managed_plans (organization_id,asset_id,created_at desc,id desc);

create function sentinel_private.sentinel_managed_plan_page(
  p_org uuid,
  p_asset uuid,
  p_before_created_at_epoch_microseconds bigint,
  p_before_id uuid,
  p_limit integer
) returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare
  v_actor uuid := auth.uid();
  v_limit integer := coalesce(p_limit,20);
  v_before timestamptz;
  v_before_roundtrip bigint;
  v_rows jsonb := '[]'::jsonb;
  v_seen integer := 0;
  v_has_more boolean;
  v_next_epoch bigint;
  v_next_id uuid;
  v_row record;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or v_actor is null or not public.is_sentinel_admin(p_org)
    or p_org is null or p_asset is null
    or v_limit < 1 or v_limit > 20
    or (p_before_created_at_epoch_microseconds is null)
       <> (p_before_id is null)
    or p_before_created_at_epoch_microseconds < 0 then
    return null;
  end if;

  if p_before_created_at_epoch_microseconds is not null then
    begin
      v_before := pg_catalog.to_timestamp(
        p_before_created_at_epoch_microseconds::numeric / 1000000);
      v_before_roundtrip := pg_catalog.floor(
        extract(epoch from v_before) * 1000000)::bigint;
      if v_before_roundtrip is distinct from p_before_created_at_epoch_microseconds then
        return null;
      end if;
    exception when others then
      return null;
    end;
  end if;

  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=p_asset and kind in ('host','device');
  if not found then return null; end if;

  -- The function is stable, so the administrator check, asset check and this
  -- page scan share one read-committed statement snapshot. The keyset cursor
  -- is the unique (created_at,id) ordering, newest first; limit+1 is the
  -- continuation signal and is never returned.
  for v_row in
    select
      p.id as plan_id,
      p.asset_id,
      p.enrollment_id,
      p.grant_id,
      actor_member.id as actor_membership_id,
      enrolled_member.id as enrolled_by_membership_id,
      granted_member.id as granted_by_membership_id,
      pg_catalog.floor(extract(epoch from enrollment.expires_at) * 1000000)::bigint
        as enrollment_expires_at_epoch_microseconds,
      pg_catalog.floor(extract(epoch from enrollment_revocation.created_at) * 1000000)::bigint
        as enrollment_revoked_at_epoch_microseconds,
      pg_catalog.floor(extract(epoch from grant_row.expires_at) * 1000000)::bigint
        as grant_expires_at_epoch_microseconds,
      pg_catalog.floor(extract(epoch from grant_revocation.created_at) * 1000000)::bigint
        as grant_revoked_at_epoch_microseconds,
      p.capability,
      p.policy_version,
      definition.parameter_format,
      pg_catalog.encode(p.parameters,'hex') as parameters_hex,
      p.parameters_digest,
      pg_catalog.floor(extract(epoch from p.created_at) * 1000000)::bigint
        as created_at_epoch_microseconds,
      pg_catalog.floor(extract(epoch from p.expires_at) * 1000000)::bigint
        as expires_at_epoch_microseconds,
      approval.id as approval_id,
      approver_member.id as approved_by_membership_id,
      pg_catalog.floor(extract(epoch from approval.created_at) * 1000000)::bigint
        as approval_created_at_epoch_microseconds,
      pg_catalog.floor(extract(epoch from approval.expires_at) * 1000000)::bigint
        as approval_expires_at_epoch_microseconds,
      pg_catalog.floor(extract(epoch from withdrawal.created_at) * 1000000)::bigint
        as approval_withdrawn_at_epoch_microseconds,
      pg_catalog.floor(extract(epoch from reservation.reserved_at) * 1000000)::bigint
        as review_reserved_at_epoch_microseconds,
      p.created_at,
      p.expires_at
    from public.sentinel_managed_plans p
    join public.sentinel_managed_enrollments enrollment
      on enrollment.organization_id=p.organization_id
     and enrollment.asset_id=p.asset_id
     and enrollment.id=p.enrollment_id
    join public.sentinel_managed_grants grant_row
      on grant_row.organization_id=p.organization_id
     and grant_row.asset_id=p.asset_id
     and grant_row.enrollment_id=p.enrollment_id
     and grant_row.id=p.grant_id
    left join public.sentinel_managed_enrollment_revocations enrollment_revocation
      on enrollment_revocation.organization_id=p.organization_id
     and enrollment_revocation.enrollment_id=p.enrollment_id
    left join public.sentinel_managed_grant_revocations grant_revocation
      on grant_revocation.organization_id=p.organization_id
     and grant_revocation.grant_id=p.grant_id
    left join public.sentinel_managed_policy_definitions definition
      on definition.capability=p.capability
     and definition.policy_version=p.policy_version
    left join public.organization_members actor_member
      on actor_member.organization_id=p.organization_id
     and actor_member.user_id=p.actor_id
    left join public.organization_members enrolled_member
      on enrolled_member.organization_id=p.organization_id
     and enrolled_member.user_id=enrollment.enrolled_by
    left join public.organization_members granted_member
      on granted_member.organization_id=p.organization_id
     and granted_member.user_id=grant_row.granted_by
    left join public.sentinel_managed_approvals approval
      on approval.organization_id=p.organization_id
     and approval.plan_id=p.id
    left join public.organization_members approver_member
      on approver_member.organization_id=p.organization_id
     and approver_member.user_id=approval.approved_by
    left join public.sentinel_managed_approval_withdrawals withdrawal
      on withdrawal.organization_id=p.organization_id
     and withdrawal.plan_id=p.id
    left join public.sentinel_managed_review_reservations reservation
      on reservation.organization_id=p.organization_id
     and reservation.plan_id=p.id
   where p.organization_id=p_org
     and p.asset_id=p_asset
     and (
       v_before is null
       or p.created_at < v_before
       or (p.created_at = v_before and p.id < p_before_id)
     )
   order by p.created_at desc,p.id desc
   limit v_limit + 1
  loop
    v_seen := v_seen + 1;
    if v_seen <= v_limit then
      v_rows := v_rows || pg_catalog.jsonb_build_object(
        'plan_id',v_row.plan_id,
        'asset_id',v_row.asset_id,
        'enrollment_id',v_row.enrollment_id,
        'grant_id',v_row.grant_id,
        'actor_membership_id',v_row.actor_membership_id,
        'enrolled_by_membership_id',v_row.enrolled_by_membership_id,
        'granted_by_membership_id',v_row.granted_by_membership_id,
        'enrollment_expires_at_epoch_microseconds',v_row.enrollment_expires_at_epoch_microseconds,
        'enrollment_revoked_at_epoch_microseconds',v_row.enrollment_revoked_at_epoch_microseconds,
        'grant_expires_at_epoch_microseconds',v_row.grant_expires_at_epoch_microseconds,
        'grant_revoked_at_epoch_microseconds',v_row.grant_revoked_at_epoch_microseconds,
        'capability',v_row.capability,
        'policy_version',v_row.policy_version,
        'parameter_format',v_row.parameter_format,
        'parameters_hex',v_row.parameters_hex,
        'parameters_digest',v_row.parameters_digest,
        'created_at_epoch_microseconds',v_row.created_at_epoch_microseconds,
        'expires_at_epoch_microseconds',v_row.expires_at_epoch_microseconds,
        'approval_id',v_row.approval_id,
        'approved_by_membership_id',v_row.approved_by_membership_id,
        'approval_created_at_epoch_microseconds',v_row.approval_created_at_epoch_microseconds,
        'approval_expires_at_epoch_microseconds',v_row.approval_expires_at_epoch_microseconds,
        'approval_withdrawn_at_epoch_microseconds',v_row.approval_withdrawn_at_epoch_microseconds,
        'review_reserved_at_epoch_microseconds',v_row.review_reserved_at_epoch_microseconds
      );
      v_next_epoch := v_row.created_at_epoch_microseconds;
      v_next_id := v_row.plan_id;
    end if;
  end loop;
  v_has_more := v_seen > v_limit;

  return pg_catalog.jsonb_build_object(
    'read_version',1,
    'organization_id',p_org,
    'asset_id',p_asset,
    'before_created_at_epoch_microseconds',p_before_created_at_epoch_microseconds,
    'before_id',p_before_id,
    'limit',v_limit,
    'next_before_created_at_epoch_microseconds',v_next_epoch,
    'next_before_id',v_next_id,
    'has_more',v_has_more,
    'rows',v_rows
  );
end $$;

revoke all on function sentinel_private.sentinel_managed_plan_page(uuid,uuid,bigint,uuid,integer)
  from public,anon,authenticated,service_role,
    sentinel_command_verifier,sentinel_receipt_verifier,sentinel_enrollment_verifier,
    sentinel_dispatcher,sentinel_audit_exporter;
grant execute on function sentinel_private.sentinel_managed_plan_page(uuid,uuid,bigint,uuid,integer)
  to authenticated;

create function public.sentinel_managed_plan_page(
  p_org uuid,
  p_asset uuid,
  p_before_created_at_epoch_microseconds bigint,
  p_before_id uuid,
  p_limit integer
) returns jsonb language plpgsql stable security invoker set search_path=''
as $$
begin
  return sentinel_private.sentinel_managed_plan_page(
    p_org,p_asset,p_before_created_at_epoch_microseconds,p_before_id,p_limit);
end;
$$;

revoke all on function public.sentinel_managed_plan_page(uuid,uuid,bigint,uuid,integer)
  from public,anon,authenticated,service_role,
    sentinel_command_verifier,sentinel_receipt_verifier,sentinel_enrollment_verifier,
    sentinel_dispatcher,sentinel_audit_exporter;
grant execute on function public.sentinel_managed_plan_page(uuid,uuid,bigint,uuid,integer)
  to authenticated;

comment on function public.sentinel_managed_plan_page(uuid,uuid,bigint,uuid,integer) is
  'ADR-0037 administrator-only bounded managed-plan review snapshot; database evidence only, never dispatch or execution proof.';
