import { afterEach, describe, expect, it, vi } from 'vitest'
import { sendInviteToRecipient, signingInviteIdempotencyKey } from './signingInvite'

const row = {
  id: '11111111-1111-4111-8111-111111111111',
  name: 'Alex Recipient',
  email: 'alex@example.com',
  signing_order: 1,
  signing_token: 'token',
  token_expires_at: null,
}

function adminHarness(failures: { update?: number; audit?: number }) {
  let updates = 0
  let audits = 0
  return {
    updates: () => updates,
    audits: () => audits,
    admin: {
      from: () => ({
        update: () => ({
          eq: () => {
            updates += 1
            return Promise.resolve({
              error: updates <= (failures.update ?? 0) ? { message: 'database unavailable' } : null,
            })
          },
        }),
        insert: () => {
          audits += 1
          return Promise.resolve({
            error: audits <= (failures.audit ?? 0) ? { message: 'audit unavailable' } : null,
          })
        },
      }),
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

function opts() {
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
    const first = await sendInviteToRecipient(db.admin as never, opts())
    const second = await sendInviteToRecipient(db.admin as never, opts())

    expect(first.ok).toBe(false)
    expect(second.ok).toBe(true)
    expect(provider.sent).toHaveLength(1)
    expect(provider.keys).toHaveLength(2)
    expect(provider.keys[0]).toBeTruthy()
    expect(provider.keys[0]).toBe(provider.keys[1])
  })

  it('does not call a missing audit receipt success, and its retry does not duplicate mail', async () => {
    const db = adminHarness({ audit: 1 })
    const provider = providerHarness()
    const first = await sendInviteToRecipient(db.admin as never, opts())
    const second = await sendInviteToRecipient(db.admin as never, opts())

    expect(first.ok).toBe(false)
    expect(second.ok).toBe(true)
    expect(db.audits()).toBe(2)
    expect(provider.sent).toHaveLength(1)
    expect(provider.keys[0]).toBe(provider.keys[1])
  })

  it('binds the key to exact content and separates an initial invite from a daily reminder', async () => {
    const content = { subject: 'Please sign DOC-1', text: 'Hello Alex Recipient' }
    const initial = await signingInviteIdempotencyKey(
      row,
      false,
      content,
      new Date('2026-12-15T12:00:00Z'),
    )
    const changedEmail = await signingInviteIdempotencyKey(
      { ...row, email: 'alex+new@example.com' },
      false,
      content,
      new Date('2026-12-15T12:00:00Z'),
    )
    const changedContent = await signingInviteIdempotencyKey(
      row,
      false,
      { ...content, text: 'Bonjour Alex Recipient' },
      new Date('2026-12-15T12:00:00Z'),
    )
    const reminder = await signingInviteIdempotencyKey(
      row,
      true,
      content,
      new Date('2026-12-15T12:00:00Z'),
    )
    const nextReminder = await signingInviteIdempotencyKey(
      row,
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
