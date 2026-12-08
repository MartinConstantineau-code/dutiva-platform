-- A real, member-given consent for processing outside Canada.
--
-- Before: mira-chat treated "consented" as "email ends in @dutiva.ca" —
-- a domain test, not consent. Consent-gated provider rungs (the Puter
-- cloud rung, US-hosted) and the web tools (Ollama's web API, US-hosted)
-- would have received staff members' context — journal shares, health
-- items, photos — without anyone being asked.
--
-- Now: one timestamp on the member's own row, null by default, set and
-- cleared only by the member from You → Your data, read server-side by
-- mira-chat on every turn. A request body can never assert it.

alter table public.portal_members
  add column if not exists cloud_ai_consent_at timestamptz;

comment on column public.portal_members.cloud_ai_consent_at is
  'When the member allowed Mira to use providers outside Canada (cloud model rungs, web search/fetch). Null = not allowed.';

grant update (cloud_ai_consent_at) on public.portal_members to authenticated;
