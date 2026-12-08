-- Cloud providers only ever behind member consent — enforced by the
-- database, not by whoever edits the routes next.
--
-- resolveProviders skips requires_consent rungs without the member's
-- opt-in, but nothing stopped a future row from putting a kind='cloud'
-- provider on a route WITHOUT that flag — or on mira_ambient (moderation,
-- digests, bots: every community post) or mira_embed (journals, notes),
-- which always resolve with consent=false and have no member to ask.
--
-- Rule: a cloud rung must be requires_consent, and may only sit on
-- member-facing routes (mira_chat). Checked on route writes and on
-- provider kind changes.

create or replace function public.guard_cloud_routes()
returns trigger
language plpgsql
as $$
declare
  bad record;
begin
  select r.route, r.provider_id, r.requires_consent into bad
    from public.portal_ai_routes r
    join public.portal_ai_providers p on p.id = r.provider_id
   where p.kind = 'cloud'
     and (r.route in ('mira_ambient', 'mira_embed') or not r.requires_consent)
   limit 1;
  if found then
    raise exception 'cloud provider % on route % must be consent-gated and member-facing only', bad.provider_id, bad.route;
  end if;
  return null;
end;
$$;

drop trigger if exists portal_ai_routes_cloud_guard on public.portal_ai_routes;
create constraint trigger portal_ai_routes_cloud_guard
  after insert or update on public.portal_ai_routes
  deferrable initially deferred
  for each row execute function public.guard_cloud_routes();

drop trigger if exists portal_ai_providers_cloud_guard on public.portal_ai_providers;
create constraint trigger portal_ai_providers_cloud_guard
  after insert or update of kind on public.portal_ai_providers
  deferrable initially deferred
  for each row execute function public.guard_cloud_routes();
