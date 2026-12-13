/**
 * The usage ledger around every model call (ASSISTANT.md, model routing):
 * claimed before the call (`press_claim_ai_usage`, migration 0011 — one
 * serialized ledger with an in-flight token reservation), finalized after on
 * `ai_usage_claims`, and one
 * `ai_telemetry_events` row per call with route, model, latency and tokens.
 * Telemetry never carries a message body or anything a person typed.
 *
 * Ported in shape from the portal's `_shared/aiUsage.ts` (claim → call →
 * finalize, fail closed when the guardrail can't be read), onto Press's own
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
    burstWindowSeconds: envInt(deps, 'PRESS_AI_BURST_WINDOW_SECONDS', 300),
    burstLimit: envInt(deps, 'PRESS_AI_BURST_LIMIT', 20),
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
  /** Tokens held against the caps while the claim is open. */
  reservedTokens?: number
}

/* A pessimistic hold for each operation, large enough for its clipped input
   and completion budget. The finalized count replaces it, so the hold costs
   nothing once the answer lands; while it is open a second claim cannot
   spend the same allowance. Chat can take a search and repair round. */
const RESERVED_TOKENS: Record<string, number> = {
  chat: 24_000,
  draft: 9_000,
  recommend: 6_000,
  summarize: 2_500,
  classify: 12_000,
  tone: 1_500,
  react: 2_000,
}

export function reservedTokensFor(operation: string): number {
  return RESERVED_TOKENS[operation] ?? 8_000
}

export async function claimUsage(deps: Deps, input: ClaimInput): Promise<Claim> {
  const policy = input.policy ?? defaultPolicy(deps)
  try {
    const { data, error } = await deps.admin.rpc('press_claim_ai_usage', {
      p_user: input.userId,
      p_org: input.orgId,
      p_operation: input.operation,
      p_route: input.routeKey,
      p_burst_window_seconds: policy.burstWindowSeconds,
      p_burst_limit: policy.burstLimit,
      p_daily_limit: envInt(deps, 'PRESS_AI_DAILY_REQUEST_LIMIT', 200),
      p_daily_token_limit: envInt(deps, 'PRESS_AI_DAILY_TOKEN_LIMIT', 400_000),
      p_platform_daily_limit: envInt(deps, 'PRESS_AI_PLATFORM_DAILY_LIMIT', 5_000),
      p_reserved_tokens: input.reservedTokens ?? reservedTokensFor(input.operation),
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
    const prompt = s.promptTokens
    const completion = s.completionTokens
    const pricedTokens = typeof prompt === 'number' && typeof completion === 'number'
    const estimatedCostCents = price && hasTokens && pricedTokens
      ? Math.round(
        ((prompt * price.inputCentsPerMtok + completion * price.outputCentsPerMtok) / 1_000_000) *
          10000,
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
      cost_state: !price ? 'unpriced' : hasTokens && pricedTokens ? 'ok' : 'unknown',
      day: new Date().toISOString().slice(0, 10),
      metadata: { route: s.route.routeKey },
    })
  } catch (e) {
    console.error('press usage settle failed', e instanceof Error ? e.message : 'unknown')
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

/** A per-call claim refused before that completion reached the provider. */
export class UsageRefusal extends Error {
  constructor(readonly claim: Extract<Claim, { kind: 'denied' }> | { kind: 'unavailable' }) {
    super('usage_refusal')
  }
}

/** Meter model completions. A meter made without a claim id claims every
    completion itself before the provider call and finalizes each claim after
    that call; the legacy pre-claimed form is kept for the sweep's explicit
    per-call claim sites. */
export class Metered {
  private tokens = { p: 0, c: 0, t: 0, any: false }
  private usageGap = false
  private t0 = Date.now()
  private pending: { claimId: string; settle: Settle }[] = []
  constructor(
    private deps: Deps,
    readonly claimId: string | null,
    readonly route: ResolvedRoute,
    private who: { userId: string; orgId: string | null; operation: string },
    private policy?: Policy,
  ) {}

  async call(c: ModelCall): Promise<CompletionResult> {
    if (this.claimId === null) {
      const claim = await claimUsage(this.deps, {
        userId: this.who.userId,
        orgId: this.who.orgId,
        operation: this.who.operation,
        routeKey: this.route.routeKey,
        policy: this.policy,
      })
      if (claim.kind !== 'allowed') throw new UsageRefusal(claim)
      const started = Date.now()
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
      const completion = out.ok ? out.completion : null
      const missingUsage = completion !== null && completion.totalTokens === null
      this.pending.push({
        claimId: claim.claimId,
        settle: {
          ok: out.ok,
          latencyMs: Date.now() - started,
          route: this.route,
          operation: this.who.operation,
          userId: this.who.userId,
          orgId: this.who.orgId,
          promptTokens: completion?.promptTokens ?? null,
          completionTokens: completion?.completionTokens ?? null,
          totalTokens: !out.ok
            ? 0
            : missingUsage
            ? Math.max(completion?.totalTokens ?? 0, reservedTokensFor(this.who.operation))
            : completion?.totalTokens ?? null,
        },
      })
      return out
    }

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
      } else {
        this.usageGap = true
      }
    }
    return out
  }

  async settle(ok: boolean): Promise<void> {
    if (this.claimId === null) {
      for (const p of this.pending) await settleUsage(this.deps, p.claimId, p.settle)
      this.pending = []
      return
    }
    // A successful answer whose provider omits usage does not get the hold
    // back: keep at least the reservation against the caps. A call that never
    // produced an answer finalizes at zero rather than costing the hold.
    const totalTokens = this.usageGap
      ? Math.max(this.tokens.t, reservedTokensFor(this.who.operation))
      : this.tokens.t
    await settleUsage(this.deps, this.claimId, {
      ok,
      latencyMs: Date.now() - this.t0,
      route: this.route,
      operation: this.who.operation,
      userId: this.who.userId,
      orgId: this.who.orgId,
      promptTokens: this.tokens.any ? this.tokens.p : null,
      completionTokens: this.tokens.any ? this.tokens.c : null,
      totalTokens,
    })
  }
}
