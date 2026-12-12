import { describe, expect, it } from 'vitest'
import { advisorSystemPrompt, completionWithAddedUsage, loadConversation, recordCompletion, SYSTEM_PROMPT } from './completion.ts'

describe('advisorSystemPrompt tiering', () => {
  it('external accounts get the standing not-a-lawyer opening', () => {
    const prompt = advisorSystemPrompt(false)
    expect(prompt).toBe(SYSTEM_PROMPT)
    expect(prompt).toContain('You are not a lawyer')
    expect(prompt).toContain('do not provide legal')
    expect(prompt).toContain('qualified legal counsel')
    expect(prompt).not.toContain('@dutiva.ca')
  })

  it('internal @dutiva.ca accounts get the direct-advice register', () => {
    const prompt = advisorSystemPrompt(true)
    expect(prompt).toContain('@dutiva.ca')
    expect(prompt).toContain('give your recommendation')
  })

  it('internal register keeps the legal boundary and statutory precision', () => {
    const prompt = advisorSystemPrompt(true)
    expect(prompt).toContain('You are not a lawyer')
    expect(prompt).toContain('qualified legal counsel')
    expect(prompt).toContain('never cite bill numbers')
    expect(prompt).toContain('Ontario Employment Standards Act')
    expect(prompt).toContain('Never emit raw HTML')
  })

  it('both tiers share the grounding and formatting body', () => {
    for (const advice of [false, true]) {
      const prompt = advisorSystemPrompt(advice)
      expect(prompt).toContain('Be factual and grounded at all times')
      expect(prompt).toContain('Use a Markdown table')
      expect(prompt).toContain('```chart')
    }
  })
})


describe('completionWithAddedUsage', () => {
  it('uses the repaired reply while charging both upstream calls', () => {
    const combined = completionWithAddedUsage(
      {
        choices: [{ message: { content: 'flagged' } }],
        usage: { prompt_tokens: 100, completion_tokens: 20, total_tokens: 130 },
      },
      {
        choices: [{ message: { content: 'repaired' } }],
        usage: { prompt_tokens: 80, completion_tokens: 10, total_tokens: 95 },
      },
    )
    expect(combined.choices?.[0]?.message?.content).toBe('repaired')
    expect(combined.usage).toEqual({ prompt_tokens: 180, completion_tokens: 30, total_tokens: 225 })
  })
})

describe('loadConversation tenant boundary', () => {
  const clientReturning = (row: Record<string, unknown>) => {
    const query = {
      eq: () => query,
      single: async () => ({ data: row, error: null }),
    }
    return {
      from: () => ({
        select: () => query,
      }),
    } as never
  }

  it('returns the conversation when its organization matches the request', async () => {
    const row = { id: 'c1', messages: [], organization_id: 'org-a' }
    const out = await loadConversation(clientReturning(row), 'u1', 'org-a', 'c1')
    expect(out).toEqual(row)
  })

  it('refuses another organization\'s conversation for the same person', async () => {
    const out = await loadConversation(
      clientReturning({ id: 'c1', messages: [], organization_id: 'org-a' }),
      'u1',
      'org-b',
      'c1',
    )
    expect(out).toBeInstanceOf(Response)
    expect((out as Response).status).toBe(404)
  })

  it('does not adopt a legacy organization-less conversation into an organization', async () => {
    const out = await loadConversation(
      clientReturning({ id: 'c1', messages: [], organization_id: null }),
      'u1',
      'org-a',
      'c1',
    )
    expect(out).toBeInstanceOf(Response)
    expect((out as Response).status).toBe(404)
  })
})

describe('recordCompletion metering', () => {
  it('folds action-extraction tokens into the turn claim', async () => {
    let written: Record<string, unknown> | undefined
    const client = {
      from: () => ({
        update: (values: Record<string, unknown>) => ({
          eq: async () => {
            written = values
            return { error: null }
          },
        }),
      }),
    } as never

    await recordCompletion(
      client,
      'claim-1',
      {
        usage: { prompt_tokens: 100, completion_tokens: 40, total_tokens: 150 },
      },
      900,
      { chunks: [], failed: false },
      'included',
      undefined,
      { prompt_tokens: 30, completion_tokens: 10, total_tokens: 45 },
    )

    expect(written).toMatchObject({
      prompt_tokens: 130,
      completion_tokens: 50,
      total_tokens: 195,
    })
    expect((written?.metadata as Record<string, unknown>).agent_extraction_tokens).toEqual({
      prompt_tokens: 30,
      completion_tokens: 10,
      total_tokens: 45,
    })
  })
})
