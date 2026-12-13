/**
 * The usage ledger around every model call (ASSISTANT.md, model routing):
 * claimed before the call (`sentinel_claim_ai_usage`, migration 0004 — atomic
 * per person), finalized after on `ai_usage_claims`, and one
 * `ai_telemetry_events` row per call with route, model, latency and tokens.
 * Telemetry never carries a message body or anything a person typed.
 *
 * Ported in shape from the portal's `_shared/aiUsage.ts` (claim → call →
 * finalize, fail closed when the guardrail can't be read), onto Sentinel's own
 * tables. Limits are env-tunable so changing them is a secret, not a deploy.
 */

import type { Deps } from './deps.ts'
import {
  complete,
  type CompletionResult,
  routeBodyExtras,
  type UpstreamMessage,
} from './modelUpstream.ts'
import type { ResolvedRoute } from './aiRoute.ts'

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
    burstWindowSeconds: envInt(deps, 'SENTINEL_AI_BURST_WINDOW_SECONDS', 300),
    burstLimit: envInt(deps, 'SENTINEL_AI_BURST_LIMIT', 20),
  }
}

export type Claim =
  | { kind: 'allowed'; claimId: string }
  | { kind: 'denied'; scope: string; limit: number; used: number; retryAfterSeconds: number }
  | { kind: 'unavailable' }

export interface ClaimInput {
  userId: string
  orgId: string | null
  operation: string
  routeKey: string
  policy?: Policy
  reserveTokens?: number
}

/** A conservative reservation for the prompt and completion before the
    provider reports usage. Images cost a fixed vision allowance here rather
    than treating their base64 bytes as text. */
export function estimateReservedTokens(messages: UpstreamMessage[], maxTokens: number): number {
  let chars = 0
  let images = 0
  for (const message of messages) {
    if (typeof message.content === 'string') {
      chars += message.content.length
      continue
    }
    for (const part of message.content) {
      if (part.type === 'text') chars += part.text.length
      if (part.type === 'image_url') images += 1
    }
  }
  return Math.ceil(chars / 4) + images * 1024 + Math.max(0, Math.trunc(maxTokens)) + 256
}

export async function claimUsage(deps: Deps, input: ClaimInput): Promise<Claim> {
  const policy = input.policy ?? defaultPolicy(deps)
  try {
    const { data, error } = await deps.admin.rpc('sentinel_claim_ai_usage', {
      p_user: input.userId,
      p_org: input.orgId,
      p_operation: input.operation,
      p_route: input.routeKey,
      p_burst_window_seconds: policy.burstWindowSeconds,
      p_burst_limit: policy.burstLimit,
      p_daily_limit: envInt(deps, 'SENTINEL_AI_DAILY_REQUEST_LIMIT', 200),
      p_daily_token_limit: envInt(deps, 'SENTINEL_AI_DAILY_TOKEN_LIMIT', 400_000),
      p_platform_daily_limit: envInt(deps, 'SENTINEL_AI_PLATFORM_DAILY_LIMIT', 5_000),
      p_reserved_tokens: Math.max(0, Math.trunc(input.reserveTokens ?? 0)),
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

export interface Settle {
  ok: boolean
  latencyMs: number
  route: ResolvedRoute
  operation: string
  userId: string
  orgId: string | null
  promptTokens?: number | null
  completionTokens?: number | null
  totalTokens?: number | null
}

/** Best-effort: a ledger hiccup never costs the person an answer. */
export async function settleUsage(deps: Deps, claimId: string, s: Settle): Promise<void> {
  try {
    await deps.admin
      .from('ai_usage_claims')
      .update({
        status: 'finalized',
        total_tokens: s.totalTokens ?? null,
        finalized_at: new Date().toISOString(),
      })
      .eq('id', claimId)
    const price = providerPrice(s.route.providerMetadata)
    const hasTokens = typeof s.totalTokens === 'number'
    const estimatedCostCents = price && hasTokens
      ? Math.round(
        (((s.promptTokens ?? 0) * price.inputCentsPerMtok +
          (s.completionTokens ?? 0) * price.outputCentsPerMtok) / 1_000_000) * 10000,
      ) / 10000
      : null
    await deps.admin.from('ai_telemetry_events').insert({
      org_id: s.orgId,
      user_id: s.userId,
      provider: s.route.providerKey,
      model: s.route.modelName,
      operation: s.operation,
      prompt_tokens: s.promptTokens ?? null,
      completion_tokens: s.completionTokens ?? null,
      total_tokens: s.totalTokens ?? null,
      latency_ms: Math.max(0, Math.trunc(s.latencyMs)),
      status: s.ok ? 'completed' : 'failed',
      estimated_cost_cents: estimatedCostCents,
      cost_ccy: price?.ccy ?? null,
      cost_state: !price ? 'unpriced' : hasTokens ? 'ok' : 'unknown',
      day: new Date().toISOString().slice(0, 10),
      metadata: { route: s.route.routeKey },
    })
  } catch (e) {
    console.error('sentinel usage settle failed', e instanceof Error ? e.message : 'unknown')
  }
}

/** The refusal body for a denied claim — the client maps code/scope. */
export function limitBody(c: Extract<Claim, { kind: 'denied' }>) {
  if (c.scope === 'org_daily_tokens') {
    return {
      error: 'cap_reached',
      scope: c.scope,
      limit: c.limit,
      used: c.used,
      retry_after_seconds: c.retryAfterSeconds,
    }
  }
  return { error: 'ai_usage_limit', scope: c.scope, retry_after_seconds: c.retryAfterSeconds }
}

export interface ModelCall {
  messages: UpstreamMessage[]
  maxTokens: number
  temperature?: number
  timeoutMs?: number
}

/** Run several completions under one already-claimed slot, summing tokens. */
export class Metered {
  private tokens = { p: 0, c: 0, t: 0, any: false }
  private t0 = Date.now()
  constructor(
    private deps: Deps,
    readonly claimId: string,
    readonly route: ResolvedRoute,
    private who: { userId: string; orgId: string | null; operation: string },
  ) {}

  async call(c: ModelCall): Promise<CompletionResult> {
    const out = await complete(
      this.route.provider,
      this.route.apiKey,
      {
        model: this.route.modelName,
        messages: c.messages,
        temperature: c.temperature ?? 0.4,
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

  async settle(ok: boolean): Promise<void> {
    await settleUsage(this.deps, this.claimId, {
      ok,
      latencyMs: Date.now() - this.t0,
      route: this.route,
      operation: this.who.operation,
      userId: this.who.userId,
      orgId: this.who.orgId,
      promptTokens: this.tokens.any ? this.tokens.p : null,
      completionTokens: this.tokens.any ? this.tokens.c : null,
      totalTokens: this.tokens.any ? this.tokens.t : null,
    })
  }
}
