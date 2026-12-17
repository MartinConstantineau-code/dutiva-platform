/**
 * The wake payloads — pure, no Deno deps, vitest-able.
 *
 * Same rule as the web push: nothing about the member's record rides
 * the wire. The words are the service worker's fixed pair, picked by
 * the member's own locale; the collapse/thread key matches the web's
 * tag so at most one wake is ever in flight on a device.
 */

import { readJsonResponseAtMost } from '../_shared/httpBody.ts'

const PRIVATE_PUSH_SUFFIXES = ['.localhost', '.internal', '.local', '.lan', '.home.arpa', '.intranet']
const PRIVATE_PUSH_HOSTS = new Set(['localhost', 'localhost.localdomain', 'metadata.google.internal'])
export const PUSH_ENDPOINT_MAX_LENGTH = 2048

/** Browser push endpoints are member-supplied network targets. They must be
    public-shaped HTTPS hostnames before the server signs or sends anything.
    DNS rebinding remains outside this boundary because the edge runtime has
    no resolver hook; literal and obvious internal targets fail closed. */
export function pushEndpointUrl(raw: string): URL | null {
  if (raw.length > PUSH_ENDPOINT_MAX_LENGTH) return null
  let url: URL
  try {
    url = new URL(raw.trim())
  } catch {
    return null
  }
  if (url.protocol !== 'https:' || url.username !== '' || url.password !== '') return null
  if (url.port !== '' && url.port !== '443') return null
  const host = url.hostname.toLowerCase().replace(/\.$/, '')
  if (host === '' || PRIVATE_PUSH_HOSTS.has(host)) return null
  if (PRIVATE_PUSH_SUFFIXES.some((suffix) => host.endsWith(suffix))) return null
  if (/^\d{1,3}(\.\d{1,3}){3}$/.test(host)) return null
  if (host.startsWith('[') || host.includes(':') || !host.includes('.')) return null
  return url
}

export interface VapidConfig {
  privateJwk: string
  publicKey: string
  subject: string
}

const b64u = (buf: ArrayBuffer | Uint8Array | string) => {
  const bytes =
    typeof buf === 'string' ? new TextEncoder().encode(buf) : new Uint8Array(buf)
  let s = ''
  for (const b of bytes) s += String.fromCharCode(b)
  return btoa(s).replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '')
}

let vapidKey: { key: CryptoKey; privateJwk: string } | null = null

/** ES256-signed VAPID JWT for one push endpoint. */
async function vapidJwt(endpoint: string, config: VapidConfig): Promise<string> {
  if (!vapidKey || vapidKey.privateJwk !== config.privateJwk) {
    const jwk = JSON.parse(config.privateJwk)
    vapidKey = {
      privateJwk: config.privateJwk,
      key: await crypto.subtle.importKey(
        'jwk',
        jwk,
        { name: 'ECDSA', namedCurve: 'P-256' },
        false,
        ['sign'],
      ),
    }
  }
  const claims = {
    aud: new URL(endpoint).origin,
    exp: Math.floor(Date.now() / 1000) + 12 * 3600,
    sub: config.subject,
  }
  const input = `${b64u('{"typ":"JWT","alg":"ES256"}')}.${b64u(JSON.stringify(claims))}`
  const sig = await crypto.subtle.sign(
    { name: 'ECDSA', hash: 'SHA-256' },
    vapidKey.key,
    new TextEncoder().encode(input),
  )
  return `${input}.${b64u(sig)}`
}

export type PushFetch = (input: string | URL | Request, init?: RequestInit) => Promise<Response>

/** One payload-free web push. Returns the HTTP status (0 on network error). */
export async function pushWeb(
  endpoint: string,
  config: VapidConfig,
  fetchImpl: PushFetch = pushProviderFetch,
): Promise<number> {
  try {
    const target = pushEndpointUrl(endpoint)
    if (!target) return 0
    const targetUrl = target.toString()
    const jwt = await vapidJwt(targetUrl, config)
    const res = await fetchImpl(targetUrl, {
      method: 'POST',
      redirect: 'error',
      headers: {
        authorization: `vapid t=${jwt}, k=${config.publicKey}`,
        ttl: '0',
        urgency: 'low',
        'content-length': '0',
      },
    })
    return res.status
  } catch {
    return 0
  }
}

/** APNs/FCM error metadata is small structured provider output. This
    ceiling bounds memory/cost if the provider path is hostile or broken. */
export const PUSH_PROVIDER_RESPONSE_LIMIT = 64 * 1024

/** Push-provider/OAuth calls use one short wall-clock ceiling. A stalled
    provider is transient evidence, never proof that a token is dead. */
export const PUSH_PROVIDER_TIMEOUT_MS = 10_000

/** Fetches a push provider with a timeout while preserving a caller signal. */
export function pushProviderFetch(
  input: string | URL | Request,
  init: RequestInit = {},
  timeoutMs = PUSH_PROVIDER_TIMEOUT_MS,
): Promise<Response> {
  if (init.signal) return fetch(input, init)
  return fetch(input, { ...init, signal: AbortSignal.timeout(timeoutMs) })
}

/** Bounded provider JSON. An over-ceiling or malformed body deliberately
    reads as absent metadata: transient, never dead-token evidence. */
export async function readPushJson(res: Response): Promise<unknown> {
  const read = await readJsonResponseAtMost(res, PUSH_PROVIDER_RESPONSE_LIMIT)
  return read.kind === 'ok' ? read.value : {}
}

export const WAKE_TITLE = 'Mira'
export const WAKE_TAG = 'dutiva-daily'

const WAKE_BODY: Record<'en' | 'fr', string> = {
  en: 'Today’s page is ready when you are.',
  fr: 'La page du jour est prête quand vous l’êtes.',
}

/** portal_members.locale ('en', 'fr', 'fr-CA', …) → the pair's key. */
export function localeLang(locale: string | null | undefined): 'en' | 'fr' {
  return (locale ?? 'en').toLowerCase().startsWith('fr') ? 'fr' : 'en'
}

/** APNs notification payload — fixed text, one thread, a sound. */
export function apnsPayload(locale: string | null | undefined): Record<string, unknown> {
  return {
    aps: {
      alert: { title: WAKE_TITLE, body: WAKE_BODY[localeLang(locale)] },
      sound: 'default',
      'thread-id': WAKE_TAG,
    },
  }
}

/** FCM v1 message — the same fixed text, data-tagged for the app. */
export function fcmMessage(
  token: string,
  locale: string | null | undefined,
): Record<string, unknown> {
  return {
    message: {
      token,
      notification: { title: WAKE_TITLE, body: WAKE_BODY[localeLang(locale)] },
      data: { kind: 'daily_reminder' },
      android: {
        collapse_key: WAKE_TAG,
        priority: 'NORMAL',
        ttl: '3600s',
        notification: { tag: WAKE_TAG },
      },
    },
  }
}

/** APNs failure that means the token is dead and should be pruned:
    400 BadDeviceToken/DeviceTokenNotForTopic, 404, 410 Unregistered. */
export function apnsDead(status: number, reason: string | null): boolean {
  if (status === 404 || status === 410) return true
  if (status !== 400) return false
  return reason === 'BadDeviceToken' || reason === 'DeviceTokenNotForTopic'
    || reason === 'Unregistered'
}

/** FCM failure that means the token is dead: 404 or UNREGISTERED.
    A 400 INVALID_ARGUMENT on the token shape is dead too — nothing we
    sent can make it valid next time. */
export function fcmDead(status: number, errorStatus: string | null): boolean {
  if (status === 404) return true
  if (errorStatus === 'UNREGISTERED') return true
  return status === 400 && errorStatus === 'INVALID_ARGUMENT'
}
