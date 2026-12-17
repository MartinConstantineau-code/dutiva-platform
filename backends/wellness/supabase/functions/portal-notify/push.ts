/**
 * The wake payloads — pure, no Deno deps, vitest-able.
 *
 * Same rule as the web push: nothing about the member's record rides
 * the wire. The words are the service worker's fixed pair, picked by
 * the member's own locale; the collapse/thread key matches the web's
 * tag so at most one wake is ever in flight on a device.
 */

import { readJsonResponseAtMost } from '../_shared/httpBody.ts'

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
