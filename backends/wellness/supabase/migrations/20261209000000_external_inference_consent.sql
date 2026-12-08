-- External inference consent boundary (ADR-0001/0005 review direction):
-- Canadian residency is not consent. Bedrock rows remain staged off, but
-- the route table must not let a future activation serve a member merely
-- because the provider region is Canadian.
--
-- Member-facing external chat rungs now require the member's explicit
-- consent flag. The exact consent copy/provider disclosure and privacy
-- review still gate any activation; this migration only removes the
-- residency exemption. External embeddings are not split into public
-- corpus and private retrieval routes yet, so they remain ineligible on
-- the mixed mira_embed route altogether.

begin;

update public.portal_ai_routes r
   set requires_consent = true
  from public.portal_ai_providers p
 where p.id = r.provider_id
   and p.kind in ('cloud', 'bedrock')
   and r.requires_consent = false;

-- The mixed embedding route cannot tell public corpus indexing from
-- private member retrieval. Until those routes are separated, no external
-- provider may sit on it, consent-gated or not.
delete from public.portal_ai_routes r
 using public.portal_ai_providers p
 where p.id = r.provider_id
   and p.kind in ('cloud', 'bedrock')
   and r.route in ('mira_ambient', 'mira_embed');

create or replace function public.guard_cloud_routes()
returns trigger
language plpgsql
as $$
declare
  bad record;
begin
  -- External providers are cloud and bedrock alike: residency or an
  -- in-region model profile is not consent. They may serve only explicit
  -- member-facing routes, and only behind requires_consent. Ambient and
  -- embedding routes are ineligible while they mix member-private text
  -- with work that has no per-member consent context.
  select r.route, r.provider_id, r.requires_consent into bad
    from public.portal_ai_routes r
    join public.portal_ai_providers p on p.id = r.provider_id
   where p.kind in ('cloud', 'bedrock')
     and (r.route in ('mira_ambient', 'mira_embed') or not r.requires_consent)
   limit 1;
  if found then
    raise exception 'external provider % on route % must be consent-gated and member-facing only', bad.provider_id, bad.route;
  end if;
  return null;
end;
$$;

commit;
