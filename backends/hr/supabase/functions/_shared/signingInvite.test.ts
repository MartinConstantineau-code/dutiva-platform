import { afterEach, describe, expect, it, vi } from 'vitest'
import { sendInviteToRecipient, signingInviteIdempotencyKey } from './signingInvite'

const baseRow = {
  id: '11111111-1111-4111-8111-111111111111',
  name: 'Alex Recipient',
  email: 'alex@example.com',
  signing_order: 1,
  signing_token: 'token',
  token_expires_at: null,
  last_invite_sent_at: null,
  initial_invite_started_at: null,
}

function adminHarness(failures: { update?: number; audit?: number } = {}) {
  let updates = 0
  let audits = 0
  const recipient = { ...baseRow }
  const auditRows: Record<string, unknown>[] = []

  function finishUpdate(patch: Record<string, unknown>) {
    updates += 1
    if (updates > 1 && updates <= 1 + (failures.update ?? 0)) {
      return Promise.resolve({ data: null, error: { message: 'database unavailable' } })
    }
    Object.assign(recipient, patch)
    return Promise.resolve({ data: [{ id: recipient.id }], error: null })
  }

  function recipientQuery(patch: Record<string, unknown>) {
    const query = {
      eq: () => query,
      is: () => query,
      select: () => Promise.resolve(finishUpdate(patch)),
      then: (resolve: (value: unknown) => unknown, reject?: (reason: unknown) => unknown) =>
        finishUpdate(patch).then(resolve, reject),
    }
    return query
  }

  function auditSelect() {
    const query = {
      eq: () => query,
      limit: () => Promise.resolve({ data: auditRows, error: null }),
    }
    return query
  }

  return {
    updates: () => updates,
    audits: () => audits,
    recipient: () => ({ ...recipient }),
    auditRows,
    admin: {
      from: (table: string) => {
        if (table === 'hr_document_recipients') {
          return { update: (patch: Record<string, unknown>) => recipientQuery(patch) }
        }
        return {
          select: () => auditSelect(),
          insert: (row: Record<string, unknown>) => {
            audits += 1
            if (audits <= (failures.audit ?? 0)) {
              return Promise.resolve({ error: { message: 'audit unavailable' } })
            }
            auditRows.push(row)
            return Promise.resolve({ error: null })
          },
        }
      },
    },
  }
}

function providerHarness() {
  const sent: string[] = []
  const keys: Array<string | undefined> = []
  const seen = new Map<string, string>()
  vi.stubGlobal('fetch', async (_url: string, init: { headers?: Record<string, string> }) => {
    const key = init.headers?.['Idempotency-Key']
    keys.push(key)
    if (key && seen.has(key)) {
      return new Response(JSON.stringify({ id: seen.get(key) }), { status: 200 })
    }
    const id = `provider-${sent.length + 1}`
    sent.push(id)
    if (key) seen.set(key, id)
    return new Response(JSON.stringify({ id }), { status: 200 })
  })
  return { sent, keys }
}

function opts(db: ReturnType<typeof adminHarness>, row = db.recipient()) {
  return {
    apiKey: 're_test',
    from: 'Dutiva <signing@example.com>',
    organizationId: '22222222-2222-4222-8222-222222222222',
    documentId: '33333333-3333-4333-8333-333333333333',
    documentRef: 'DOC-1',
    documentTitle: 'Employment agreement',
    organizationName: 'Maple Co',
    siteUrl: 'https://dutiva.example',
    language: 'en' as const,
    actorLabel: 'hr@example.com',
    row,
  }
}

afterEach(() => {
  vi.unstubAllGlobals()
})

describe('signing invite idempotency', () => {
  it('retries the same provider operation when the local receipt update is lost', async () => {
    const db = adminHarness({ update: 1 })
    const provider = providerHarness()
    const first = await sendInviteToRecipient(db.admin as never, opts(db))
    const second = await sendInviteToRecipient(db.admin as never, opts(db))

    expect(first.ok).toBe(false)
    expect(second.ok).toBe(true)
    expect(provider.sent).toHaveLength(1)
    expect(provider.keys).toHaveLength(2)
    expect(provider.keys[0]).toBeTruthy()
    expect(provider.keys[0]).toBe(provider.keys[1])
  })

  it('uses the durable recipient receipt instead of sending the initial invite again', async () => {
    const db = adminHarness({ audit: 1 })
    const provider = providerHarness()
    const first = await sendInviteToRecipient(db.admin as never, opts(db))
    const second = await sendInviteToRecipient(db.admin as never, opts(db))

    expect(first.ok).toBe(false)
    expect(second.ok).toBe(true)
    expect(db.audits()).toBe(2)
    expect(provider.sent).toHaveLength(1)
    expect(provider.keys).toHaveLength(1)
    expect(db.auditRows).toHaveLength(1)
  })

  it('fails closed rather than resending after the provider idempotency window', async () => {
    const db = adminHarness()
    const provider = providerHarness()
    const stale = {
      ...baseRow,
      initial_invite_started_at: '2026-12-01T00:00:00.000Z',
    }
    const result = await sendInviteToRecipient(db.admin as never, opts(db, stale))

    expect(result).toEqual({ ok: false, error: 'invite_unconfirmed' })
    expect(provider.sent).toHaveLength(0)
    expect(provider.keys).toHaveLength(0)
  })

  it('fails closed when the reserved facts no longer match the retry content', async () => {
    const db = adminHarness()
    const provider = providerHarness()
    const altered = {
      ...baseRow,
      initial_invite_started_at: new Date().toISOString(),
      initial_invite_operation_key: 'different-content-key',
    }
    const result = await sendInviteToRecipient(db.admin as never, opts(db, altered))

    expect(result).toEqual({ ok: false, error: 'invite_unconfirmed' })
    expect(provider.sent).toHaveLength(0)
    expect(provider.keys).toHaveLength(0)
  })

  it('binds the key to exact content and separates an initial invite from a daily reminder', async () => {
    const content = { subject: 'Please sign DOC-1', text: 'Hello Alex Recipient' }
    const initial = await signingInviteIdempotencyKey(
      baseRow,
      false,
      content,
      new Date('2026-12-15T12:00:00Z'),
    )
    const changedEmail = await signingInviteIdempotencyKey(
      { ...baseRow, email: 'alex+new@example.com' },
      false,
      content,
      new Date('2026-12-15T12:00:00Z'),
    )
    const changedContent = await signingInviteIdempotencyKey(
      baseRow,
      false,
      { ...content, text: 'Bonjour Alex Recipient' },
      new Date('2026-12-15T12:00:00Z'),
    )
    const reminder = await signingInviteIdempotencyKey(
      baseRow,
      true,
      content,
      new Date('2026-12-15T12:00:00Z'),
    )
    const nextReminder = await signingInviteIdempotencyKey(
      baseRow,
      true,
      content,
      new Date('2026-12-16T12:00:00Z'),
    )

    expect(initial).not.toBe(changedEmail)
    expect(initial).not.toBe(changedContent)
    expect(initial).not.toBe(reminder)
    expect(reminder).not.toBe(nextReminder)
    expect(initial.length).toBeLessThanOrEqual(256)
    expect(reminder.length).toBeLessThanOrEqual(256)
  })
})
