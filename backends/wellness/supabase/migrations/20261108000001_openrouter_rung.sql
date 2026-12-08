-- OpenRouter replaces Puter as the consent-gated cloud rung for mira_chat.
--
-- Why: OpenRouter is a documented OpenAI-compatible API, so it rides the
-- plain /v1/chat/completions wire (tools + streaming) with no driver
-- special-casing; and it can be told never to route to an upstream that
-- keeps or trains on prompts (providers.ts sends data_collection: deny on
-- every OpenRouter call). Puter's server path used a personal token on
-- its /drivers/call surface — never enabled, kept here only as data.
--
-- Lands DISABLED: resolveProviders skips it until ops flips enabled,
-- after OPENROUTER_API_KEY is set via `supabase secrets set` (the row
-- names the env var, never the key) and the Wellness notice names
-- OpenRouter. Still requires_consent: only members who opted in under
-- You -> Your data reach it; everyone else stays on the self-hosted box,
-- which remains rung 2 and the fallback for any cloud failure.
-- guard_cloud_routes keeps it off mira_ambient and mira_embed.
--
-- Model: anthropic/claude-haiku-5.5 — confirmed on OpenRouter's model
-- list 2026-11-08 with tool calling, ~$0.10/1M input, $0.50/1M output.

insert into public.portal_ai_providers (id, kind, endpoint, model, api_key_env, cf_id_env, cf_secret_env, enabled)
values
  ('openrouter_chat', 'cloud', 'https://openrouter.ai/api', 'anthropic/claude-haiku-5.5', 'OPENROUTER_API_KEY', null, null, false)
on conflict (id) do nothing;

update public.portal_ai_routes
  set provider_id = 'openrouter_chat', requires_consent = true
  where route = 'mira_chat' and rung = 1 and provider_id = 'puter_flash';
