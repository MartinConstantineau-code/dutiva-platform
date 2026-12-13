/**
 * The usage ledger around every model call (HELM.md, model routing; Press's
 * `_shared/aiUsage.ts`): claimed before the call (`ops_claim_ai_usage`,
 * 0005 — atomic per person), finalized after on `ai_usage_claims`, and one
 * `ai_telemetry_events` row per call with route, model, latency and tokens.
 * Telemetry never carries a message body or anything a person typed
 * (AGENTS.md 12). Limits are env-tunable, so changing them is a secret, not
 * a deploy.
 */

import type { Deps } from './deps.ts'
import { fail } from './http.ts'
import {
  complete,
  type CompletionResult,
  routeBodyExtras,
  type UpstreamMessage,
} from './modelUpstream.ts'
import { type ResolvedRoute, resolveRoute } from './aiRoute.ts'

export const UPSTREAM_TIMEOUT_MS = 120_000

function envInt(deps: Deps, name: string, fallback: number): number {
  const n = Number(deps.env(name))
  return Number.isInteger(n) && n > 0 ? n : fallback
}

export interface Policy {
  burstWindowSeconds: number
  burstLimit: number
}

/** The default rails: 20 calls per operation per 5 minutes; per person 200
    calls and 400k tokens a day; 5,000 calls a day across the platform. */
export function defaultPolicy(deps: Deps): Policy {
  return {
    burstWindowSeconds: envInt(deps, 'OPS_AI_BURST_WINDOW_SECONDS', 300),
    burstLimit: envInt(deps, 'OPS_AI_BURST_LIMIT', 20),
  }
}

export type Claim =
  | { kind: 'allowed'; claimId: string }
  | { kind: 'denied'; scope: string; limit: number; used: number; retryAfterSeconds: number }
  | { kind: 'unavailable' }

export interface Who {
  userId: string
  orgId: string | null
}

export async function claimUsage(
  deps: Deps,
  who: Who,
  operation: string,
  routeKey: string,
  policy?: Policy,
  reserveTokens = 0,
): Promise<Claim> {
  const p = policy ?? defaultPolicy(deps)
  try {
    const { data, error } = await deps.admin.rpc('ops_claim_ai_usage', {
      p_user: who.userId,
      p_org: who.orgId,
      p_operation: operation,
      p_route: routeKey,
      p_burst_window_seconds: p.burstWindowSeconds,
      p_burst_limit: p.burstLimit,
      p_daily_limit: envInt(deps, 'OPS_AI_DAILY_REQUEST_LIMIT', 200),
      p_daily_token_limit: envInt(deps, 'OPS_AI_DAILY_TOKEN_LIMIT', 400_000),
      p_platform_daily_limit: envInt(deps, 'OPS_AI_PLATFORM_DAILY_LIMIT', 5_000),
      p_reserved_tokens: Math.max(0, Math.trunc(reserveTokens)),
    })
    if (error) return { kind: 'unavailable' }
    const v = (data ?? {}) as Record<string, unknown>
    if (v.allowed === true && typeof v.claim_id === 'string' && v.claim_id !== '') {
      return { kind: 'allowed', claimId: v.claim_id }
    }
    if (v.allowed === false) {
      return {
        kind: 'denied',
        scope: typeof v.scope === 'string' ? v.scope : 'daily',
        limit: Number(v.limit) || 0,
        used: Number(v.used) || 0,
        retryAfterSeconds: Math.max(1, Number(v.retry_after_seconds) || 60),
      }
    }
    // Anything unrecognised is not permission.
    return { kind: 'unavailable' }
  } catch {
    return { kind: 'unavailable' }
  }
}

interface ProviderPrice {
  inputCentsPerMtok: number
  outputCentsPerMtok: number
  ccy: string
}

function providerPrice(metadata: unknown): ProviderPrice | null {
  const m = metadata as Record<string, unknown> | null
  if (!m || typeof m !== 'object') return null
  const input = Number(m.input_cents_per_mtok)
  const output = Number(m.output_cents_per_mtok)
  if (!Number.isFinite(input) || !Number.isFinite(output) || input < 0 || output < 0) return null
  return {
    inputCentsPerMtok: input,
    outputCentsPerMtok: output,
    ccy: typeof m.cost_ccy === 'string' && m.cost_ccy ? m.cost_ccy : 'USD',
  }
}

export interface ModelCall {
  messages: UpstreamMessage[]
  maxTokens: number
  temperature?: number
  timeoutMs?: number
}

/** Several completions under one already-claimed slot, tokens summed. */
export class Metered {
  private tokens = { p: 0, c: 0, t: 0, any: false }
  private t0 = Date.now()
  constructor(
    private deps: Deps,
    readonly claimId: string,
    readonly route: ResolvedRoute,
    private who: Who,
    private operation: string,
  ) {}

  async call(c: ModelCall): Promise<CompletionResult> {
    const out = await complete(
      this.route.provider,
      this.route.apiKey,
      {
        model: this.route.modelName,
        messages: c.messages,
        temperature: c.temperature ?? 0.3,
        max_tokens: c.maxTokens,
        ...routeBodyExtras(this.route.config),
      },
      c.timeoutMs ?? UPSTREAM_TIMEOUT_MS,
      this.deps.fetch,
    )
    if (out.ok) {
      const u = out.completion
      if (u.totalTokens !== null) {
        this.tokens.any = true
        this.tokens.p += u.promptTokens ?? 0
        this.tokens.c += u.completionTokens ?? 0
        this.tokens.t += u.totalTokens
      }
    }
    return out
  }

  /** Best-effort: a ledger hiccup never costs the person an answer. */
  async settle(ok: boolean): Promise<void> {
    const t = this.tokens
    try {
      await this.deps.admin.from('ai_usage_claims').update({
        status: 'finalized',
        total_tokens: t.any ? t.t : null,
        finalized_at: new Date().toISOString(),
      }).eq('id', this.claimId)
      const price = providerPrice(this.route.providerMetadata)
      const costState = !price ? 'unpriced' : t.any ? 'ok' : 'unknown'
      const estimatedCostCents = price && t.any
        ? Math.round(
          ((t.p * price.inputCentsPerMtok + t.c * price.outputCentsPerMtok) / 1_000_000) * 10000,
        ) / 10000
        : null
      await this.deps.admin.from('ai_telemetry_events').insert({
        org_id: this.who.orgId,
        user_id: this.who.userId,
        provider: this.route.providerKey,
        model: this.route.modelName,
        operation: this.operation,
        prompt_tokens: t.any ? t.p : null,
        completion_tokens: t.any ? t.c : null,
        total_tokens: t.any ? t.t : null,
        latency_ms: Math.max(0, Math.trunc(Date.now() - this.t0)),
        status: ok ? 'completed' : 'failed',
        estimated_cost_cents: estimatedCostCents,
        cost_ccy: price?.ccy ?? null,
        cost_state: costState,
        day: this.deps.now().toISOString().slice(0, 10),
        metadata: { route: this.route.routeKey },
      })
    } catch (e) {
      console.error('ops usage settle failed', e instanceof Error ? e.name : 'unknown')
    }
  }
}

/** Resolve the route, claim the slot, run, settle. A Response is a refusal
    to send back as-is: 503 no_route / no_key / usage_unavailable, 500
    route_lookup, 429 ai_usage_limit, 502 upstream. */
export async function withModel<T>(
  deps: Deps,
  who: Who,
  routeKeys: readonly string[],
  operation: string,
  run: (mt: Metered) => Promise<T | Response>,
  options: { policy?: Policy; reserveTokens?: number } = {},
): Promise<T | Response> {
  const found = await resolveRoute(deps.admin, routeKeys, deps.env)
  if ('error' in found) return fail(found.error, found.error === 'route_lookup' ? 500 : 503)
  const claim = await claimUsage(
    deps,
    who,
    operation,
    found.route.routeKey,
    options.policy,
    options.reserveTokens ?? 0,
  )
  if (claim.kind === 'denied') {
    const code = claim.scope === 'org_daily_tokens' ? 'cap_reached' : 'ai_usage_limit'
    return fail(code, 429, {
      scope: claim.scope,
      limit: claim.limit,
      used: claim.used,
      retry_after_seconds: claim.retryAfterSeconds,
    })
  }
  if (claim.kind === 'unavailable') return fail('usage_unavailable', 503)
  const mt = new Metered(deps, claim.claimId, found.route, who, operation)
  let ok = false
  try {
    const out = await run(mt)
    ok = out instanceof Response ? out.status < 400 : true
    return out
  } catch (e) {
    console.error('ops model run failed', e instanceof Error ? e.name : 'unknown')
    return fail('upstream', 502)
  } finally {
    await mt.settle(ok)
  }
}

/** One completion → its text, or a 502 to send back. */
export async function oneShot(
  mt: Metered,
  messages: UpstreamMessage[],
  maxTokens: number,
  temperature = 0.3,
): Promise<string | Response> {
  const out = await mt.call({ messages, maxTokens, temperature })
  if (!out.ok) return fail(out.error, 502)
  return out.completion.text
}
