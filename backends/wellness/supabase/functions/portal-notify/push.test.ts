import { describe, it } from 'jsr:@std/testing/bdd'
import { expect } from 'jsr:@std/expect'
import { apnsDead, apnsPayload, fcmDead, fcmMessage, localeLang, PUSH_ENDPOINT_MAX_LENGTH, PUSH_PROVIDER_RESPONSE_LIMIT, pushEndpointUrl, pushProviderFetch, pushWeb, readPushJson, WAKE_TAG, WAKE_TITLE } from './push.ts'

describe('the fixed wake', () => {
  it('is the service worker’s own pair — same words, same collapse tag', () => {
    const en = apnsPayload('en') as {
      aps: { alert: { title: string; body: string } } & Record<string, unknown>
    }
    const fr = apnsPayload('fr-CA') as {
      aps: { alert: { title: string; body: string } } & Record<string, unknown>
    }
    expect(en.aps.alert.title).toBe(WAKE_TITLE)
    expect(en.aps.alert.body).toBe('Today’s page is ready when you are.')
    expect(fr.aps.alert.body).toBe('La page du jour est prête quand vous l’êtes.')
    expect(en.aps['thread-id']).toBe(WAKE_TAG)
  })

  it('carries nothing member-shaped — text, tag, sound, no data', () => {
    const aps = apnsPayload('en').aps as Record<string, unknown>
    expect(Object.keys(aps).sort()).toEqual(['alert', 'sound', 'thread-id'])
    const msg = fcmMessage('tok', 'en') as { message: Record<string, unknown> }
    expect(msg.message.token).toBe('tok')
    expect(msg.message.data).toEqual({ kind: 'daily_reminder' })
    expect(msg.message.notification).toEqual({
      title: WAKE_TITLE,
      body: 'Today’s page is ready when you are.',
    })
  })

  it('reads the member’s own locale, French only from fr', () => {
    expect(localeLang('fr')).toBe('fr')
    expect(localeLang('fr-CA')).toBe('fr')
    expect(localeLang('en')).toBe('en')
    expect(localeLang('en-CA')).toBe('en')
    expect(localeLang(null)).toBe('en')
    expect(localeLang('de')).toBe('en')
  })
})

describe('dead tokens', () => {
  it('prunes APNs device-token failures, keeps transient ones', () => {
    expect(apnsDead(410, 'Unregistered')).toBe(true)
    expect(apnsDead(404, null)).toBe(true)
    expect(apnsDead(400, 'BadDeviceToken')).toBe(true)
    expect(apnsDead(400, 'DeviceTokenNotForTopic')).toBe(true)
    expect(apnsDead(400, 'BadCollapseId')).toBe(false)
    expect(apnsDead(429, 'TooManyRequests')).toBe(false)
    expect(apnsDead(500, 'InternalServerError')).toBe(false)
    expect(apnsDead(0, null)).toBe(false)
  })

  it('prunes FCM unregistered/invalid tokens, keeps transient ones', () => {
    expect(fcmDead(404, null)).toBe(true)
    expect(fcmDead(400, 'UNREGISTERED')).toBe(true)
    expect(fcmDead(400, 'INVALID_ARGUMENT')).toBe(true)
    expect(fcmDead(401, null)).toBe(false)
    expect(fcmDead(429, 'QUOTA_EXCEEDED')).toBe(false)
    expect(fcmDead(500, 'INTERNAL')).toBe(false)
    expect(fcmDead(0, null)).toBe(false)
  })
})


describe('push provider response boundaries', () => {
  it('accepts small provider error metadata', async () => {
    const parsed = await readPushJson(new Response(JSON.stringify({ reason: 'BadDeviceToken' })))
    expect(parsed).toEqual({ reason: 'BadDeviceToken' })
  })

  it('treats an over-ceiling body as absent metadata, not dead-token evidence', async () => {
    const parsed = await readPushJson(new Response('x'.repeat(PUSH_PROVIDER_RESPONSE_LIMIT + 1)))
    expect(parsed).toEqual({})
  })
})



describe('web push endpoint validation', () => {
  const config = async () => {
    const pair = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign'])
    return {
      privateJwk: JSON.stringify(await crypto.subtle.exportKey('jwk', pair.privateKey)),
      publicKey: 'test-public',
      subject: 'mailto:test@example.ca',
    }
  }

  it('accepts a public HTTPS push endpoint and sends only there', async () => {
    const calls: string[] = []
    const status = await pushWeb('https://push.example/endpoint', await config(), ((input: unknown) => {
      calls.push(String(input))
      return Promise.resolve(new Response(null, { status: 201 }))
    }) as typeof fetch)
    expect(status).toBe(201)
    expect(calls).toEqual(['https://push.example/endpoint'])
  })

  it('refuses internal, credentialed, non-web-port and oversized endpoints before signing or sending', async () => {
    const invalid = [
      'http://127.0.0.1:8080/push',
      'https://127.0.0.1/push',
      'https://localhost/push',
      'https://user:pass@push.example/push',
      'https://push.example:444/push',
      'https://intranet/push',
      `https://push.example/${'x'.repeat(PUSH_ENDPOINT_MAX_LENGTH)}`,
    ]
    for (const endpoint of invalid) {
      expect(pushEndpointUrl(endpoint)).toBeNull()
      let calls = 0
      const status = await pushWeb(endpoint, await config(), (() => {
        calls += 1
        return Promise.resolve(new Response(null, { status: 201 }))
      }) as typeof fetch)
      expect(status).toBe(0)
      expect(calls).toBe(0)
    }
  })
})

Deno.test('pushProviderFetch aborts a stalled provider at the requested ceiling', async () => {
  const originalFetch = globalThis.fetch
  globalThis.fetch = ((_input: unknown, init?: RequestInit) =>
    new Promise((_resolve, reject) => {
      init?.signal?.addEventListener('abort', () => reject(new DOMException('aborted', 'AbortError')))
    })) as typeof fetch
  try {
    let message = ''
    try {
      await pushProviderFetch('https://push.invalid', {}, 20)
    } catch (error) {
      message = error instanceof Error ? error.name : String(error)
    }
    expect(message).toBe('AbortError')
  } finally {
    globalThis.fetch = originalFetch
  }
})
