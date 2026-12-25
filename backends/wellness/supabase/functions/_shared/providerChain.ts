/**
 * Provider chain core — the model layer as deployable data, not env
 * pairs. portal_ai_routes orders the rungs; portal_ai_providers names an
 * OpenAI-compatible endpoint plus the env-var NAMES its bearer key and
 * Cloudflare Access token live under. resolveProviders is server-side —
 * a request can never assert consent for a gated rung.
 *
 * Routes: 'mira_chat' (agent loop), 'mira_embed' (retrieval),
 * 'mira_ambient' (moderation, digests, bot prose — consent always
 * false: member content never rides a gated rung under today's
 * consent model). Mira's tool-call/stream wire lives in
 * mira-chat/providers.ts on top of this core.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { cfAccessHeaders } from './cfAccess.ts'
import { providerBaseUrl } from './providerEndpointUrl.ts'

export interface Provider {
  id: string
  kind: string
  endpoint: string
  model: string
  apiKeyEnv: string | null
  /** kind='bedrock': the edge-secret env var naming the AWS secret key
      that pairs with api_key_env's access key id. Unused otherwise. */
  secretKeyEnv: string | null
  cfIdEnv: string | null
  cfSecretEnv: string | null
  requiresConsent: boolean
  rung: number
  /** The route this rung was resolved under — merged light/chat lists
      keep per-rung telemetry honest instead of logging the caller's. */
  route?: string
}

/** The validated OpenAI-compatible HTTP endpoint for a provider, or null
    when the row is not an HTTPS/loopback-validation endpoint. Bedrock rows
    deliberately return null here because their `endpoint` is an AWS region,
    not a URL; their callers branch before the HTTP wire. */
export function providerHttpEndpoint(p: Pick<Provider, 'kind' | 'endpoint'>): string | null {
  if (p.kind === 'bedrock') return null
  return providerBaseUrl(p.endpoint)
}

export async function resolveProviders(
  db: SupabaseClient<any, any, any>,
  route: string,
  hasConsent: boolean,
): Promise<Provider[]> {
  const { data: routes } = await db
    .from('portal_ai_routes')
    .select('rung, provider_id, requires_consent')
    .eq('route', route)
    .eq('enabled', true)
    .order('rung', { ascending: true })
  if (!routes?.length) return []
  const ids = routes.map((r) => r.provider_id)
  const { data: providers } = await db
    .from('portal_ai_providers')
    .select('id, kind, endpoint, model, api_key_env, secret_key_env, cf_id_env, cf_secret_env')
    .in('id', ids)
    .eq('enabled', true)
  const byId = new Map((providers ?? []).map((p) => [p.id, p]))
  const out: Provider[] = []
  for (const r of routes) {
    const p = byId.get(r.provider_id)
    if (!p) continue
    if (r.requires_consent && !hasConsent) continue // consent-gated rung skipped
    const endpoint = p.kind === 'bedrock' ? p.endpoint : providerBaseUrl(p.endpoint)
    if (!endpoint) continue
    out.push({
      id: p.id,
      kind: p.kind,
      endpoint,
      model: p.model,
      apiKeyEnv: p.api_key_env,
      secretKeyEnv: p.secret_key_env ?? null,
      cfIdEnv: p.cf_id_env,
      cfSecretEnv: p.cf_secret_env,
      requiresConsent: r.requires_consent,
      rung: r.rung,
      route,
    })
  }
  return out
}

/* Route, rung, latency, tokens, outcome — never message bodies or PII.
   userId null on system-side calls (ambient route, sweeps). */
export async function recordTelemetry(
  db: SupabaseClient<any, any, any>,
  userId: string | null,
  e: {
    route: string
    provider_id?: string
    rung?: number
    latency_ms?: number
    prompt_tokens?: number | null
    completion_tokens?: number | null
    outcome: string
    detail?: Record<string, unknown>
  },
): Promise<void> {
  await db.from('portal_ai_telemetry').insert({ user_id: userId, detail: {}, ...e })
}

/** Telemetry's route label for a served rung — a provider resolved off
    mira_chat_light logs that route, not the caller's. */
export const providerRoute = (p: Provider, fallback: string): string => p.route ?? fallback

export function providerHeaders(p: Provider): Record<string, string> {
  const key = p.apiKeyEnv ? Deno.env.get(p.apiKeyEnv) : undefined
  return {
    'content-type': 'application/json',
    ...(key ? { authorization: `Bearer ${key}` } : {}),
    ...(p.cfIdEnv && p.cfSecretEnv ? cfAccessHeaders(p.cfIdEnv, p.cfSecretEnv) : {}),
  }
}

// Bound every model call — a hung endpoint must degrade to a logged
// failed rung, not a wall-clock-killed function that writes no telemetry.
// 90s: the self-hosted rung shares its GPU with other models; bursts of
// contention drop generation to ~4 tok/s and a 60s cap kills real replies.
export const MODEL_TIMEOUT_MS = 90_000
export const EMBED_TIMEOUT_MS = 20_000

/* Puter's driver wire — its OpenAI-compatible surface is plan-gated, but
   /drivers/call serves the same catalog to a personal token. Detection is
   by host so provider rows keep the plain endpoint+model+key shape. */
const PUTER_HOST = /(^|\.)api\.puter\.com$/
export const isPuter = (endpoint: string): boolean => {
  try {
    return PUTER_HOST.test(new URL(endpoint).hostname)
  } catch {
    return false
  }
}

/* OpenRouter — plain OpenAI wire, plus a routing preference on every
   call: never send member context to an upstream that keeps or trains
   on prompts. Spread into the request body; empty for other hosts. */
const OPENROUTER_HOST = /(^|\.)openrouter\.ai$/
export const routingPrefs = (endpoint: string): Record<string, unknown> => {
  try {
    return OPENROUTER_HOST.test(new URL(endpoint).hostname)
      ? { provider: { data_collection: 'deny' } }
      : {}
  } catch {
    return {}
  }
}

/* Usage keys drift between Puter upstreams (prompt_tokens | prompt |
   inputTokens) — normalize to the OpenAI pair telemetry expects. */
export const puterUsage = (u: Record<string, unknown> | undefined) => ({
  prompt_tokens:
    (u?.prompt_tokens as number) ?? (u?.prompt as number) ?? (u?.inputTokens as number) ?? undefined,
  completion_tokens:
    (u?.completion_tokens as number) ?? (u?.completion as number) ??
    (u?.outputTokens as number) ?? undefined,
})
