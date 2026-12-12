import { describe, expect, it, vi } from 'vitest'
import {
  AI_USAGE_LIMIT_CODE,
  COMMERCIAL_OPERATIONS,
  METERED_OPERATIONS,
  advisorChatPolicy,
  claimAiUsage,
  decisionFromRpc,
  finalizeAiUsage,
  prAiPolicy,
  supportFirstLinePolicy,
  usageLimitBody,
} from './aiUsage'
import type { UsageDbClient } from './aiUsage'

/**
 * The guardrail's TS half. The ceilings themselves are enforced in SQL
 * (0027_ai_usage_guardrails.sql), so what these tests pin is the part that
 * could fail *open*: verdict parsing, the parameters handed to the RPC, and
 * the fail-closed behaviour when the guardrail cannot be evaluated at all.
 */

function rpcClient(result: { data: unknown; error: { message: string } | null }) {
  const calls: { fn: string; params: Record<string, unknown> }[] = []
  const client: UsageDbClient = {
    rpc(fn, params) {
      calls.push({ fn, params })
      return Promise.resolve(result)
    },
    from() {
      throw new Error('not used')
    },
  }
  return { client, calls }
}

describe('decisionFromRpc', () => {
  it('allows a verdict carrying a claim id', () => {
    expect(decisionFromRpc({ allowed: true, claim_id: 'claim-1' })).toEqual({
      kind: 'allowed',
      claimId: 'claim-1',
    })
  })

  it('carries the commercial source when the RPC names one', () => {
    expect(decisionFromRpc({ allowed: true, claim_id: 'claim-2', commercial: 'pack' })).toEqual({
      kind: 'allowed',
      claimId: 'claim-2',
      commercialSource: 'pack',
    })
    expect(decisionFromRpc({ allowed: true, claim_id: 'claim-3', commercial: 'rollover' })).toEqual(
      {
        kind: 'allowed',
        claimId: 'claim-3',
        commercialSource: 'rollover',
      },
    )
  })

  it('maps a denial to its scope, counts and retry delay', () => {
    expect(
      decisionFromRpc({
        allowed: false,
        scope: 'burst',
        limit: 10,
        used: 10,
        retry_after_seconds: 42,
      }),
    ).toEqual({ kind: 'denied', scope: 'burst', limit: 10, used: 10, retryAfterSeconds: 42 })
  })

  it('coerces a bigint sum that arrives as a string', () => {
    /* sum(total_tokens) is bigint; PostgREST serialises it as a JSON string. */
    const decision = decisionFromRpc({
      allowed: false,
      scope: 'daily_tokens',
      limit: '250000',
      used: '250311',
      retry_after_seconds: '3600',
    })
    expect(decision).toEqual({
      kind: 'denied',
      scope: 'daily_tokens',
      limit: 250000,
      used: 250311,
      retryAfterSeconds: 3600,
    })
  })

  it('never returns a zero retry delay', () => {
    const decision = decisionFromRpc({ allowed: false, scope: 'burst', retry_after_seconds: 0 })
    expect(decision).toMatchObject({ kind: 'denied', retryAfterSeconds: 1 })
  })

  it.each([
    ['null', null],
    ['a string', 'nope'],
    ['a verdict with no allowed flag', { scope: 'burst' }],
    ['an allowed verdict with no claim id', { allowed: true }],
  ])('fails closed on %s rather than allowing the call', (_label, payload) => {
    expect(decisionFromRpc(payload)).toMatchObject({ kind: 'unavailable' })
  })
})

describe('claimAiUsage', () => {
  it('hands the policy and the metered operation set to the RPC', async () => {
    const { client, calls } = rpcClient({
      data: { allowed: true, claim_id: 'claim-9' },
      error: null,
    })
    const policy = advisorChatPolicy()
    const decision = await claimAiUsage(client, policy, {
      userId: 'user-1',
      organizationId: null,
      provider: 'digitalocean',
      model: 'deepseek-3.2',
    })

    expect(decision).toEqual({ kind: 'allowed', claimId: 'claim-9' })
    expect(calls).toHaveLength(1)
    expect(calls[0]?.fn).toBe('claim_ai_usage')
    expect(calls[0]?.params).toMatchObject({
      p_user_id: 'user-1',
      p_operation: 'chat',
      p_organization_id: null,
      p_provider: 'digitalocean',
      p_model: 'deepseek-3.2',
      p_burst_limit: policy.burstLimit,
      p_burst_window_seconds: policy.burstWindowSeconds,
      p_daily_request_limit: policy.dailyRequestLimit,
      p_daily_token_limit: policy.dailyTokenLimit,
      p_platform_daily_limit: policy.platformDailyLimit,
      p_metered_operations: METERED_OPERATIONS,
      p_monthly_chat_limit: 80,
      p_commercial_operations: ['chat'],
      p_overage_monthly_cap: 0,
    })
  })

  it('fails closed when the RPC errors', async () => {
    const { client } = rpcClient({ data: null, error: { message: 'permission denied' } })
    const decision = await claimAiUsage(client, advisorChatPolicy(), {
      userId: 'user-1',
      organizationId: null,
      provider: 'p',
      model: 'm',
    })
    expect(decision).toEqual({ kind: 'unavailable', reason: 'permission denied' })
  })

  it('fails closed when the call throws', async () => {
    const client: UsageDbClient = {
      rpc() {
        throw new Error('network down')
      },
      from() {
        throw new Error('not used')
      },
    }
    const decision = await claimAiUsage(client, advisorChatPolicy(), {
      userId: 'user-1',
      organizationId: null,
      provider: 'p',
      model: 'm',
    })
    expect(decision).toEqual({ kind: 'unavailable', reason: 'network down' })
  })
})

describe('the beta policies', () => {
  it('gives every AI surface one shared daily budget', () => {
    /* Per-surface daily budgets would just add up to their sum — the point of
       the shared ceiling is that moving between surfaces cannot double it. */
    const chat = advisorChatPolicy()
    const support = supportFirstLinePolicy()
    const pr = prAiPolicy()
    for (const surface of [support, pr]) {
      expect(surface.dailyRequestLimit).toBe(chat.dailyRequestLimit)
      expect(surface.dailyTokenLimit).toBe(chat.dailyTokenLimit)
      expect(surface.platformDailyLimit).toBe(chat.platformDailyLimit)
    }
  })

  it('meters only the operations that actually call a model', () => {
    expect(METERED_OPERATIONS).toEqual(['chat', 'support_firstline', 'pr_ai'])
    /* safety_backstop records that a deterministic gate fired — being kept
       safe must never spend a user's AI budget. */
    expect(METERED_OPERATIONS).not.toContain('safety_backstop')
  })

  it('does not sell the support helper or the invite-only PR desk as a pack SKU', () => {
    expect(COMMERCIAL_OPERATIONS).toEqual(['chat'])
    expect(COMMERCIAL_OPERATIONS).not.toContain('support_firstline')
    expect(COMMERCIAL_OPERATIONS).not.toContain('pr_ai')
  })

  it("lets the PR desk's batch sweeps burst wider than a chat box", () => {
    /* A feed sync claims once per feed and a GEO sweep once per user — both
       legitimately cluster several claims into a minute, unlike a person
       typing. */
    expect(prAiPolicy().burstLimit).toBeGreaterThan(advisorChatPolicy().burstLimit)
  })
})

describe('finalizeAiUsage', () => {
  function updateClient(error: { message: string } | null = null) {
    const updates: { values: Record<string, unknown>; id: string }[] = []
    const client: UsageDbClient = {
      rpc() {
        throw new Error('not used')
      },
      from(table: string) {
        expect(table).toBe('ai_telemetry_events')
        return {
          update(values: Record<string, unknown>) {
            return {
              eq(column: string, value: string) {
                expect(column).toBe('id')
                updates.push({ values, id: value })
                return Promise.resolve({ error })
              },
            }
          },
        }
      },
    }
    return { client, updates }
  }

  it('stamps the claimed row with the outcome', async () => {
    const { client, updates } = updateClient()
    await finalizeAiUsage(client, 'claim-3', {
      status: 'completed',
      latencyMs: 1234,
      promptTokens: 800,
      completionTokens: 120,
      totalTokens: 920,
      metadata: { retrieved_chunks: 2 },
    })
    expect(updates).toEqual([
      {
        id: 'claim-3',
        values: {
          status: 'completed',
          latency_ms: 1234,
          prompt_tokens: 800,
          completion_tokens: 120,
          total_tokens: 920,
          estimated_cost_cents: null,
          cost_ccy: null,
          cost_state: 'unpriced',
          metadata: { retrieved_chunks: 2 },
        },
      },
    ])
  })

  it('derives a missing total from prompt and completion tokens', async () => {
    const { client, updates } = updateClient()
    await finalizeAiUsage(client, 'claim-total', {
      status: 'completed',
      latencyMs: 20,
      promptTokens: 10,
      completionTokens: 5,
    })
    expect(updates[0]?.values).toMatchObject({ total_tokens: 15 })
  })

  it('nulls absent token counts instead of dropping the columns', async () => {
    const { client, updates } = updateClient()
    await finalizeAiUsage(client, 'claim-4', { status: 'failed', latencyMs: 10 })
    expect(updates[0]?.values).toMatchObject({
      status: 'failed',
      prompt_tokens: null,
      completion_tokens: null,
      total_tokens: null,
    })
  })

  it('stamps estimated cost from provider price metadata when the stub reports tokens', async () => {
    const { client, updates } = updateClient()
    await finalizeAiUsage(client, 'claim-priced', {
      status: 'completed',
      latencyMs: 20,
      promptTokens: 10,
      completionTokens: 5,
      totalTokens: 15,
      metadata: { input_cents_per_mtok: 10, output_cents_per_mtok: 20, cost_ccy: 'USD' },
    })
    expect(updates[0]?.values).toMatchObject({
      estimated_cost_cents: 0.0002,
      cost_ccy: 'USD',
      cost_state: 'ok',
    })
  })

  it('swallows a telemetry failure — the reply is already paid for', async () => {
    const spy = vi.spyOn(console, 'error').mockImplementation(() => {})
    const { client } = updateClient({ message: 'row disappeared' })
    await expect(
      finalizeAiUsage(client, 'claim-5', { status: 'completed', latencyMs: 5 }),
    ).resolves.toBeUndefined()
    expect(spy).toHaveBeenCalled()
    spy.mockRestore()
  })
})

describe('usageLimitBody', () => {
  it('tags every denial with the code the client matches on', () => {
    const body = usageLimitBody({
      kind: 'denied',
      scope: 'daily',
      limit: 120,
      used: 120,
      retryAfterSeconds: 900,
    })
    expect(body).toMatchObject({
      code: AI_USAGE_LIMIT_CODE,
      scope: 'daily',
      retry_after_seconds: 900,
    })
  })

  it('distinguishes a beta-wide ceiling from the caller’s own', () => {
    const mine = usageLimitBody({
      kind: 'denied',
      scope: 'burst',
      limit: 10,
      used: 10,
      retryAfterSeconds: 30,
    })
    const platform = usageLimitBody({
      kind: 'denied',
      scope: 'platform_daily',
      limit: 2000,
      used: 2000,
      retryAfterSeconds: 600,
    })
    expect(mine.error).toContain('You have reached')
    expect(platform.error).toContain('beta-wide')
  })

  it('names a prepaid pack on a commercial denial — not a wait', () => {
    const body = usageLimitBody({
      kind: 'denied',
      scope: 'commercial',
      limit: 80,
      used: 80,
      retryAfterSeconds: 86_400,
    })
    expect(body.error).toContain('prepaid pack')
    expect(body.scope).toBe('commercial')
  })

  it('answers an organization over its token cap as cap_reached', () => {
    const body = usageLimitBody({
      kind: 'denied',
      scope: 'org_daily_tokens',
      limit: 100000,
      used: 100000,
      retryAfterSeconds: 3600,
    })
    expect(body).toMatchObject({
      code: 'cap_reached',
      scope: 'org_daily_tokens',
      limit: 100000,
      used: 100000,
      retry_after_seconds: 3600,
    })
  })

  it('echoes the plan-tiered monthly limit only on commercial refusals', () => {
    /* claim_ai_usage returns `limit: v_monthly_limit` (20/80/200/400) — the
       client quotes this number, so a Free workspace is never told "80". */
    const commercial = usageLimitBody({
      kind: 'denied',
      scope: 'commercial',
      limit: 20,
      used: 20,
      retryAfterSeconds: 86_400,
    })
    expect(commercial).toMatchObject({ monthly_included: 20 })

    /* Internal ceilings (burst/daily/platform) stay server-side. */
    const burst = usageLimitBody({
      kind: 'denied',
      scope: 'burst',
      limit: 10,
      used: 10,
      retryAfterSeconds: 30,
    })
    expect('monthly_included' in burst).toBe(false)
  })
})
