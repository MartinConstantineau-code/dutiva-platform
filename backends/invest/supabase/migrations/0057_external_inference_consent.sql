-- External inference is never implied by provider residency or by an ops
-- route edit. Cloud and Canadian Bedrock rows remain staged off, but the
-- route table must make an unconsented external rung impossible to enable.
--
-- Member-initiated chat and attachment reading may use an external rung only
-- behind requires_consent. Ambient and any future/system route are not
-- member-facing consent surfaces here; existing external rows on those
-- routes are disabled by this migration rather than left one config flip
-- away from serving.

begin;

update public.ai_model_routes r
   set enabled = false
  from public.ai_model_providers p
 where p.id = r.provider_id
   and p.kind in ('cloud', 'bedrock')
   and r.route not in ('invest_ai', 'invest_ai_vision');

update public.ai_model_routes r
   set requires_consent = true
  from public.ai_model_providers p
 where p.id = r.provider_id
   and p.kind in ('cloud', 'bedrock')
   and r.requires_consent = false;

create or replace function public.invest_guard_external_ai_routes()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  bad record;
begin
  -- Disabled rows may remain as inert rollout configuration. Enabling one
  -- fires this trigger again, so the inactive row itself is not a serving
  -- path. Provider activation cannot bypass this: the route's consent and
  -- member-facing shape already have to be valid here.
  select r.route, r.provider_id into bad
    from public.ai_model_routes r
    join public.ai_model_providers p on p.id = r.provider_id
   where r.enabled
     and p.kind in ('cloud', 'bedrock')
     and (not r.requires_consent or r.route not in ('invest_ai', 'invest_ai_vision'))
   limit 1;
  if found then
    raise exception 'external provider % on route % must be consent-gated and member-facing only', bad.provider_id, bad.route;
  end if;
  return null;
end;
$$;

revoke execute on function public.invest_guard_external_ai_routes() from public, anon, authenticated;

drop trigger if exists invest_ai_routes_external_guard on public.ai_model_routes;
create constraint trigger invest_ai_routes_external_guard
  after insert or update on public.ai_model_routes
  deferrable initially deferred
  for each row execute function public.invest_guard_external_ai_routes();

drop trigger if exists invest_ai_providers_external_guard on public.ai_model_providers;
create constraint trigger invest_ai_providers_external_guard
  after insert or update of kind on public.ai_model_providers
  deferrable initially deferred
  for each row execute function public.invest_guard_external_ai_routes();

comment on function public.invest_guard_external_ai_routes() is
  'Fail closed: enabled external cloud/Bedrock model routes must be member-facing and explicitly consent-gated.';

commit;
