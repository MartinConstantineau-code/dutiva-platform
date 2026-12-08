-- ADR-0005 (proposed): pay-per-use rungs hosted in Canada, staged off.
--
-- The chain spoke only OpenAI-compatible HTTP; Bedrock doesn't, so it
-- becomes a third provider kind: `bedrock`. A bedrock row carries no
-- URL — `endpoint` names the AWS region (must be ca-central-1 or
-- ca-west-1 to serve unconsented), `model` the model or inference-
-- profile id, and `api_key_env`/`secret_key_env` the edge-secret NAMES
-- the IAM key pair lives under. Secrets never sit in a row and never
-- come from a client.
--
-- Everything lands enabled = false. The founder flips rows on only
-- after ADR-0005 is accepted, the provider privacy review is done, and
-- a live eval passes with real credentials.
--
-- Guard change: kind='cloud' keeps its old rule; a 'bedrock' row that
-- is NOT Canada-only (non-Canadian region, or a foreign geo profile id
-- like us.*/global.*) is treated exactly like cloud — consent-gated,
-- member-facing routes only. A Canada-only bedrock row may serve
-- requires_consent=false on any route, because hosted-in-Canada is the
-- same posture as the founder's box.
--
-- Model ids — each verified on the AWS model card named (2026-11-14):
--   ca.anthropic.claude-haiku-5-5   — Canada geo profile id as printed
--     on model-card-anthropic-claude-haiku-5-5.html (the 5.x ids carry
--     no date suffix — 'ca.anthropic.claude-haiku-5-5' is verbatim).
--   ca.amazon.nova-lite-v1:0        — model-card-amazon-nova-lite.html;
--     ca-central-1 is Geo-only for Nova Lite (no in-region), so the
--     ca. profile is REQUIRED — the bare id would fail to invoke.
--   cohere.embed-multilingual-v3    — model-card-cohere-embed-
--     multilingual.html + knowledge-base-supported.html list it
--     in-region in ca-central-1, 1024 dimensions.
-- Note: AWS flags the ca-central-1/ca-west-1 profiles as "inference
-- profiles with limited model selection" — check the docs before
-- assuming a newer model reaches the Canada profile.
--
-- The Canada rule is an allowlist in both places: a model id is
-- Canada-valid only when it starts with 'ca.' or with a documented
-- provider namespace (kept in sync with BEDROCK_PROVIDERS in
-- mira-chat/bedrockConverse.ts). Unknown prefixes refuse — a foreign
-- geo prefix AWS adds later must fail closed.

alter table public.portal_ai_providers
  add column if not exists secret_key_env text;

comment on column public.portal_ai_providers.secret_key_env is
  'kind=bedrock: edge-secret env var naming the AWS secret key paired with api_key_env''s access key id. Values live in function secrets, never in the row.';

create or replace function public.guard_cloud_routes()
returns trigger
language plpgsql
as $$
declare
  bad record;
begin
  -- A rung is "outside Canada" when it is kind='cloud', or kind='bedrock'
  -- whose region is not Canadian or whose model/profile id fails the
  -- allowlist: 'ca.<anything>' is a Canada geo profile, and a bare id
  -- whose first segment is a documented provider namespace is an
  -- in-region model. EVERYTHING else refuses — unknown prefixes must
  -- fail closed, or the next foreign geo prefix AWS ships would slip
  -- through as "Canada" and drop the consent gate. Mirrors
  -- BEDROCK_PROVIDERS in mira-chat/bedrockConverse.ts.
  select r.route, r.provider_id, r.requires_consent into bad
    from public.portal_ai_routes r
    join public.portal_ai_providers p on p.id = r.provider_id
   where (p.kind = 'cloud'
          or (p.kind = 'bedrock'
              and not (p.endpoint in ('ca-central-1', 'ca-west-1')
                       and (p.model ~ '^ca\.'
                            or p.model ~ '^(ai21|amazon|anthropic|cohere|deepseek|google|luma|meta|minimax|mistral|moonshotai|nvidia|openai|qwen|stability|twelvelabs|writer|xai|zai)\.'))))
     and (r.route in ('mira_ambient', 'mira_embed') or not r.requires_consent)
   limit 1;
  if found then
    raise exception 'cloud or non-Canadian provider % on route % must be consent-gated and member-facing only', bad.provider_id, bad.route;
  end if;
  return null;
end;
$$;

-- The three bedrock rows, all disabled. One IAM identity serves all of
-- them; the env names point at function secrets, never at the keys.
insert into public.portal_ai_providers (id, kind, endpoint, model, api_key_env, secret_key_env, enabled)
values
  ('bedrock_haiku', 'bedrock', 'ca-central-1', 'ca.anthropic.claude-haiku-5-5', 'BEDROCK_AWS_ACCESS_KEY_ID', 'BEDROCK_AWS_SECRET_ACCESS_KEY', false),
  ('bedrock_nova', 'bedrock', 'ca-central-1', 'ca.amazon.nova-lite-v1:0', 'BEDROCK_AWS_ACCESS_KEY_ID', 'BEDROCK_AWS_SECRET_ACCESS_KEY', false),
  ('bedrock_embed', 'bedrock', 'ca-central-1', 'cohere.embed-multilingual-v3', 'BEDROCK_AWS_ACCESS_KEY_ID', 'BEDROCK_AWS_SECRET_ACCESS_KEY', false)
on conflict (id) do nothing;

-- mira_chat: Canada Haiku at rung 1 (off), the founder's box next,
-- consent-gated OpenRouter last — it left rung 1 for a Canadian rung.
update public.portal_ai_routes
  set rung = 3
  where route = 'mira_chat' and rung = 1 and provider_id = 'openrouter_chat';

insert into public.portal_ai_routes (route, rung, provider_id, requires_consent, enabled)
values ('mira_chat', 1, 'bedrock_haiku', false, true)
on conflict (route, rung) do nothing;

-- mira_chat_light — light turns try the cheap Canadian rung first and
-- fall back to mira_chat's chain (index.ts merges the two lists).
insert into public.portal_ai_routes (route, rung, provider_id, requires_consent, enabled)
values
  ('mira_chat_light', 1, 'bedrock_nova', false, true),
  ('mira_chat_light', 2, 'self_hosted_chat', false, true)
on conflict (route, rung) do nothing;

-- mira_embed: Cohere Embed Multilingual in ca-central-1 (off) at rung 1,
-- nomic-embed-text stays the next rung. The 1024 columns and the switch
-- land in the next migration — enabling this rung before then writes
-- vectors nothing reads (see docs/wiki/Knowledge.md for the order).
update public.portal_ai_routes
  set rung = 2
  where route = 'mira_embed' and rung = 1 and provider_id = 'self_hosted_embed';

insert into public.portal_ai_routes (route, rung, provider_id, requires_consent, enabled)
values ('mira_embed', 1, 'bedrock_embed', false, true)
on conflict (route, rung) do nothing;
