-- 0018: the door carries each organization ceiling with its membership.
--
-- Press already reads the ceiling this way. Carrying it in the aggregated
-- memberships RPC keeps the door complete at any membership count; a separate
-- PostgREST `in` read of organization rows can be cut short by max-rows and
-- would otherwise leave stale or missing assistant ceilings on the device.

create or replace function ops_private.ops_memberships()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'organization_id', o.id,
           'member_id', m.id,
           'name', o.name,
           'legal_name', case when m.access_expires_at is not null and m.access_expires_at <= now()
                              then '' else o.legal_name end,
           'country', case when m.access_expires_at is not null and m.access_expires_at <= now()
                           then '' else o.country end,
           'default_locale', case when m.access_expires_at is not null and m.access_expires_at <= now()
                                  then '' else o.default_locale end,
           'role', m.role,
           'granted_modules', to_jsonb(m.granted_modules),
           'access_expires_at', m.access_expires_at,
           'expired', m.access_expires_at is not null and m.access_expires_at <= now(),
           'closing', o.closing_requested_at is not null,
           'purge_after', o.purge_after,
           'agent_ceiling', case when m.access_expires_at is not null and m.access_expires_at <= now()
                                  then '{}'::jsonb else coalesce(o.agent_ceiling, '{}'::jsonb) end)
         order by o.name, o.id), '[]'::jsonb)
    from public.organization_members m
    join public.organizations o on o.id = m.organization_id
   where m.user_id = auth.uid();
$$;
