-- Puter cloud rung for mira_chat — the same dual-tier chain the invest
-- app runs: a cheap cloud model at rung 1, self-hosted as the free
-- fallback. The provider lands DISABLED: resolveProviders skips it
-- outright, so nothing changes until Puter credit exists and an ops
-- update flips enabled. requires_consent marks it consent-gated — today
-- 'consent' means an internal @dutiva.ca account (index.ts), so members
-- stay on the box until a member-facing opt-in flag exists.
--
-- qwen3.7-flash: ~$0.03/1M input, $0.13/1M output — cents per month at
-- personal scale. PUTER_AUTH_TOKEN names the edge env var; the token
-- itself is set via `supabase secrets set`, never in the row.

insert into public.portal_ai_providers (id, kind, endpoint, model, api_key_env, cf_id_env, cf_secret_env, enabled)
values
  ('puter_flash', 'cloud', 'https://api.puter.com', 'alibaba:qwen/qwen3.7-flash', 'PUTER_AUTH_TOKEN', null, null, false),
  ('puter_deepseek', 'cloud', 'https://api.puter.com', 'alibaba:deepseek/deepseek-v4-pro-0813', 'PUTER_AUTH_TOKEN', null, null, false);

-- Self-hosted drops to rung 2: when the cloud rung is enabled it serves
-- first, and any failure (http, timeout, contract) falls to the box.
update public.portal_ai_routes
  set rung = 2
  where route = 'mira_chat' and rung = 1 and provider_id = 'self_hosted_chat';

insert into public.portal_ai_routes (route, rung, provider_id, requires_consent, enabled)
values ('mira_chat', 1, 'puter_flash', true, true);

-- Ambient route — moderation verdicts, queue digests, bot prose. Judge
-- and bot calls used to read MOD_MODEL_*/BOT_MODEL_* envs; the chain
-- replaces them. It resolves with consent=false forever: member content
-- never rides a consent-gated rung under today's consent model, so no
-- cloud rung is seeded here — adding one is a privacy decision, not a
-- config flip.
insert into public.portal_ai_routes (route, rung, provider_id)
values ('mira_ambient', 1, 'self_hosted_chat');
