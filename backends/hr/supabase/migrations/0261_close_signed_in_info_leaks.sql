-- 0261: close what a signed-in (or signed-out) caller could learn about others.
--
-- user_is_dutiva_staff(p_user_id) and organization_effective_plan(p_org) were
-- callable by any signed-in user for any id: whether an account is staff,
-- and which plan any organization is on. Only security-definer functions
-- (claim_ai_usage, the capacity asserts, the advisor allowance) call them,
-- and those run as the owner, so the API roles lose EXECUTE.
--
-- resolve_user_billing_organization(p_user_id) is called by the web app's
-- PlanProvider for the signed-in user, so it stays callable, but a signed-in
-- caller now only gets an answer about themselves. Server callers (service
-- role, cron, other definer functions run for the same user) are unchanged.
--
-- 0256 revoked anon's own grant on four functions, but they were still
-- executable through PUBLIC; PUBLIC loses EXECUTE here, and the roles that
-- use them keep their explicit grants.

revoke execute on function public.user_is_dutiva_staff(uuid) from public, anon, authenticated;
revoke execute on function public.organization_effective_plan(uuid) from public, anon, authenticated;
grant execute on function public.user_is_dutiva_staff(uuid) to service_role;
grant execute on function public.organization_effective_plan(uuid) to service_role;

create or replace function public.resolve_user_billing_organization(p_user_id uuid)
returns uuid
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  v_org_id uuid;
begin
  if p_user_id is null then
    return null;
  end if;

  -- A signed-in caller may only resolve their own billing organization.
  if coalesce(auth.role(), '') = 'authenticated' and p_user_id is distinct from auth.uid() then
    return null;
  end if;

  select om.organization_id
  into v_org_id
  from public.organization_members om
  join public.organizations o on o.id = om.organization_id
  where om.user_id = p_user_id
    and om.status = 'active'
    and om.role = 'owner'
    and o.plan in ('starter', 'growth', 'pro')
    and o.subscription_status in ('active', 'trialing')
  order by o.updated_at desc nulls last, om.created_at asc
  limit 1;

  if v_org_id is not null then
    return v_org_id;
  end if;

  select om.organization_id
  into v_org_id
  from public.organization_members om
  where om.user_id = p_user_id
    and om.status = 'active'
  order by
    case om.role
      when 'owner' then 0
      when 'admin' then 1
      else 2
    end,
    om.created_at asc
  limit 1;

  return v_org_id;
end;
$function$;

revoke execute on function public.resolve_user_billing_organization(uuid) from public, anon;
grant execute on function public.resolve_user_billing_organization(uuid) to authenticated, service_role;

revoke execute on function public.active_org_member_role(uuid) from public, anon;
revoke execute on function public.apply_hr_document_signature(text, text, text, text, text) from public, anon;
revoke execute on function public.decline_hr_document_signature(text, text) from public, anon;
revoke execute on function public.record_hr_document_signature_view(text) from public, anon;
grant execute on function public.active_org_member_role(uuid) to authenticated, service_role;
grant execute on function public.apply_hr_document_signature(text, text, text, text, text) to authenticated, service_role;
grant execute on function public.decline_hr_document_signature(text, text) to authenticated, service_role;
grant execute on function public.record_hr_document_signature_view(text) to authenticated, service_role;
