-- OpenRouter: the cloud provider that replaces Puter's personal-token
-- wire (AI-AUDIT-2026-11-02 §3.5: one person's token serving every
-- holder is a terms, reliability and retention question).
--
-- OpenRouter speaks the plain OpenAI /v1/chat/completions wire, and
-- every call to it carries provider.data_collection = "deny"
-- (routingPrefs in _shared/chat.ts), so a holder's book never reaches an
-- upstream that keeps or trains on prompts.
--
-- Lands DISABLED and on no route. The route rows live in the database,
-- not the migrations (TALLY.md "Model routing"), so the switch is an ops
-- step after OPENROUTER_API_KEY is set as an edge secret:
--   update ai_model_providers set enabled = true where id = 'openrouter';
--   update ai_model_routes set provider_id = 'openrouter'
--     where provider_id = 'puter_flash';
-- Keep requires_consent as it is on each swapped row. The key itself is
-- never in this file (AGENTS.md rule 22).
--
-- Model: anthropic/claude-haiku-5.5 — confirmed on OpenRouter's model
-- list 2026-11-08 with response_format, tools and image input; ~$0.10/1M
-- input, $0.50/1M output.

insert into public.ai_model_providers (id, kind, endpoint, model, api_key_env, enabled)
values
  ('openrouter', 'cloud', 'https://openrouter.ai/api', 'anthropic/claude-haiku-5.5', 'OPENROUTER_API_KEY', false)
on conflict (id) do nothing;
