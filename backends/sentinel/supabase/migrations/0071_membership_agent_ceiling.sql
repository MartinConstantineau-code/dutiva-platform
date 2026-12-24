-- 0071: the door carries each organization ceiling with its membership.
--
-- Press already reads the ceiling this way. Carrying it in the aggregated
-- memberships RPC keeps the door complete at any membership count; a separate
-- PostgREST `in` read of organization rows can be cut short by max-rows and
-- would otherwise leave stale or missing assistant ceilings on the device.

create or replace function sentinel_private.sentinel_memberships()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'organization_id', o.id,
           'name', o.name,
           'role', m.role,
           'scan_max_tier', o.scan_max_tier,
           'deletion_requested_at', o.deletion_requested_at,
           'agent_ceiling', coalesce(o.agent_ceiling, '{}'::jsonb))
         order by o.name, o.id), '[]'::jsonb)
    from public.organization_members m
    join public.organizations o on o.id = m.organization_id
   where m.user_id = auth.uid();
$$;
