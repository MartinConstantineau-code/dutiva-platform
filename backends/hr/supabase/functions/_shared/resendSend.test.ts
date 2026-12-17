import { afterEach, describe, expect, it, vi } from 'vitest'
import { resendSend } from './resendSend'
import { SMALL_PROVIDER_RESPONSE_LIMIT } from './httpBody'

describe('resendSend provider response boundary', () => {
  afterEach(() => vi.unstubAllGlobals())

  it('returns the provider id for a small successful response', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response(JSON.stringify({ id: 're_small' }))))
    await expect(resendSend('key', 'from@example.ca', {
      to: 'to@example.ca',
      subject: 'subject',
      text: 'body',
    })).resolves.toBe('re_small')
  })

  it('does not parse an over-ceiling successful response into memory', async () => {
    const body = JSON.stringify({ id: 're_large', padding: 'x'.repeat(SMALL_PROVIDER_RESPONSE_LIMIT) })
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response(body)))
    await expect(resendSend('key', 'from@example.ca', {
      to: 'to@example.ca',
      subject: 'subject',
      text: 'body',
    })).resolves.toBeNull()
  })

  it('bounds provider error text before it enters the exception message', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue(
      new Response('x'.repeat(SMALL_PROVIDER_RESPONSE_LIMIT + 1), { status: 500 }),
    ))
    await expect(resendSend('key', 'from@example.ca', {
      to: 'to@example.ca',
      subject: 'subject',
      text: 'body',
    })).rejects.toThrow('response_too_large')
  })
})
