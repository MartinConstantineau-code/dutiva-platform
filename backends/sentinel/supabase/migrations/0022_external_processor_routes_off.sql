-- External inference is never implied by an operations route edit. Vigil's
-- Dutiva-hosted rungs stay off while member/organization consent for an
-- external processor is undefined. `local` and `self_hosted` are the
-- first-party provider classifications; every other type, including
-- `custom`, is treated as external here because a first-party deployment
-- already has the explicit `self_hosted` classification.

begin;

update public.ai_model_routes r
   set status = 'inactive'
  from public.ai_model_providers p
 where p.id = r.provider_id
   and r.status = 'active'
   and p.status = 'active'
   and p.provider_type not in ('local', 'self_hosted');

create or replace function public.sentinel_guard_external_ai_routes()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  bad record;
begin
  -- Disabled rows may remain as inert rollout configuration. Enabling one
  -- fires this trigger again, so the inactive row itself is not a serving
  -- path. Provider activation cannot bypass this: the route/provider pair
  -- already has to be first-party here.
  select r.route_key, r.provider_id into bad
    from public.ai_model_routes r
    join public.ai_model_providers p on p.id = r.provider_id
   where r.status = 'active'
     and p.status = 'active'
     and p.provider_type not in ('local', 'self_hosted')
   limit 1;
  if found then
    raise exception 'external_processor_consent_required';
  end if;
  return null;
end;
$$;

revoke execute on function public.sentinel_guard_external_ai_routes() from public, anon, authenticated;

drop trigger if exists sentinel_ai_routes_external_guard on public.ai_model_routes;
create constraint trigger sentinel_ai_routes_external_guard
  after insert or update on public.ai_model_routes
  deferrable initially deferred
  for each row execute function public.sentinel_guard_external_ai_routes();

drop trigger if exists sentinel_ai_providers_external_guard on public.ai_model_providers;
create constraint trigger sentinel_ai_providers_external_guard
  after insert or update of provider_type, status on public.ai_model_providers
  deferrable initially deferred
  for each row execute function public.sentinel_guard_external_ai_routes();

comment on function public.sentinel_guard_external_ai_routes() is
  'Fail closed: active external-processor model routes are impossible while member/organization processor consent is undefined.';

commit;
