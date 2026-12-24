-- ADR-0037 migration 0062: add the terminal managed-offboarding fact to the
-- administrator's enrollment-status read model. An offboarding evidence row is
-- terminal authority state only: it is not uninstall, device, network or
-- execution evidence.

create or replace function sentinel_private.sentinel_managed_enrollment_status(
  p_org uuid,p_asset uuid
) returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare
  v_actor uuid := auth.uid();
  v_enrollable boolean;
  v_offboarded boolean;
  v_enrollment_id uuid;
  v_enrollment_expires_at timestamptz;
  v_enrollment_revoked boolean;
  v_invitation_id uuid;
  v_invitation_expires_at timestamptz;
  v_invitation_consumed_at timestamptz;
  v_invitation_withdrawn_at timestamptz;
  v_now timestamptz;
  v_enrollment_state text := 'none';
  v_invitation_state text := 'none';
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or v_actor is null or not public.is_sentinel_admin(p_org) then
    return null;
  end if;

  -- One statement reads the organization, asset, offboarding evidence, newest
  -- enrollment and newest invitation. The function is stable, so its checks and this statement share
  -- one read-committed snapshot rather than assembling different committed instants.
  select
    o.deletion_requested_at is null and a.kind in ('host','device') and a.archived_at is null,
    offboarding.asset_id is not null,
    enrollment.id,
    enrollment.expires_at,
    enrollment.revoked,
    invitation.id,
    invitation.expires_at,
    invitation.consumed_at,
    invitation.withdrawn_at,
    pg_catalog.statement_timestamp()
    into
      v_enrollable,
      v_offboarded,
      v_enrollment_id,
      v_enrollment_expires_at,
      v_enrollment_revoked,
      v_invitation_id,
      v_invitation_expires_at,
      v_invitation_consumed_at,
      v_invitation_withdrawn_at,
      v_now
    from public.sentinel_assets a
    join public.organizations o on o.id=a.organization_id
    left join public.sentinel_managed_asset_offboardings offboarding
      on offboarding.organization_id=a.organization_id and offboarding.asset_id=a.id
    left join lateral (
      select e.id,e.expires_at,
        exists (
          select 1 from public.sentinel_managed_enrollment_revocations r
           where r.organization_id=e.organization_id and r.enrollment_id=e.id
        ) as revoked
        from public.sentinel_managed_enrollments e
       where e.organization_id=a.organization_id and e.asset_id=a.id
       order by e.created_at desc,e.id desc
       limit 1
    ) enrollment on true
    left join lateral (
      select i.id,i.expires_at,i.consumed_at,i.withdrawn_at
        from public.sentinel_managed_invitations i
       where i.organization_id=a.organization_id and i.asset_id=a.id
       order by i.created_at desc,i.id desc
       limit 1
    ) invitation on true
   where a.organization_id=p_org and a.id=p_asset;
  if not found then return null; end if;

  if v_enrollment_id is not null then
    v_enrollment_state := case
      when v_enrollment_revoked then 'revoked'
      when v_enrollment_expires_at <= v_now then 'expired'
      else 'active' end;
  end if;
  if v_invitation_id is not null then
    v_invitation_state := case
      when v_invitation_consumed_at is not null then 'consumed'
      when v_invitation_withdrawn_at is not null then 'withdrawn'
      when v_invitation_expires_at <= v_now then 'expired'
      else 'outstanding' end;
  end if;

  return pg_catalog.jsonb_build_object(
    'enrollable',v_enrollable,
    'offboarded',v_offboarded,
    'enrollment_state',v_enrollment_state,
    'enrollment_id',case
      when v_enrollment_state='active' then v_enrollment_id::text end,
    'enrollment_expires_at',case
      when v_enrollment_state='active' then v_enrollment_expires_at end,
    'invitation_state',v_invitation_state,
    'invitation_id',case
      when v_invitation_state='outstanding' then v_invitation_id::text end,
    'invitation_expires_at',case
      when v_invitation_state='outstanding' then v_invitation_expires_at end
  );
end $$;

revoke all on function sentinel_private.sentinel_managed_enrollment_status(uuid,uuid)
  from public,anon,authenticated,service_role,
    sentinel_command_verifier,sentinel_receipt_verifier,sentinel_enrollment_verifier,
    sentinel_dispatcher,sentinel_audit_exporter;
grant execute on function sentinel_private.sentinel_managed_enrollment_status(uuid,uuid)
  to authenticated;
