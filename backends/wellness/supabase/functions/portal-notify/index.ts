/**
 * portal-notify — the reminder sender. Invoked by pg_cron (via
 * trigger_portal_notify + vault-held service key) every 15 minutes.
 *
 * For each member with an enabled pref whose member-local clock is
 * inside the 15-min slot: check what's still open today (check-in,
 * habits) and push a *payload-free* wake to their subscriptions — the
 * notification text is fixed in the service worker, so nothing about
 * the member's record rides the wire. Dead endpoints get pruned.
 *
 * Native apps get the same wake through portal_device_tokens: APNs
 * (.p8 JWT, apns-push-type alert) and FCM v1 (service-account OAuth),
 * the worker's own fixed pair in the member's locale — still nothing
 * member-shaped in the payload. Each channel sends only when its own
 * secrets are set; the founder sets them (see the function's README
 * notes in docs/wiki/Backend-Supabase.md).
 *
 * Auth: x-notify-key = NOTIFY_CRON_KEY — a random shared secret the
 * trigger reads from Vault (not the service key). Not member-callable;
 * the sender itself uses the service client because member auth never
 * reaches a cron.
 */
import { createClient } from 'npm:@supabase/supabase-js@2'
import { isDue, type NotifyPref } from './due.ts'
import { apnsDead, apnsPayload, fcmDead, fcmMessage, pushProviderFetch, readPushJson } from './push.ts'
import { secretEquals } from '../_shared/secretEqual.ts'

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
const NOTIFY_CRON_KEY = Deno.env.get('NOTIFY_CRON_KEY') ?? ''
const VAPID_PRIVATE_JWK = Deno.env.get('VAPID_PRIVATE_JWK') ?? ''
const VAPID_PUBLIC_KEY = Deno.env.get('VAPID_PUBLIC_KEY') ?? ''
const VAPID_SUBJECT = Deno.env.get('VAPID_SUBJECT') ?? 'mailto:hello@dutiva.ca'

// APNs — the founder's .p8 key (PEM), its id, the team, the app topic.
const APNS_KEY_ID = Deno.env.get('APNS_KEY_ID') ?? ''
const APNS_TEAM_ID = Deno.env.get('APNS_TEAM_ID') ?? ''
const APNS_PRIVATE_KEY = Deno.env.get('APNS_PRIVATE_KEY') ?? ''
const APNS_BUNDLE_ID = Deno.env.get('APNS_BUNDLE_ID') ?? ''
const APNS_SANDBOX = Deno.env.get('APNS_SANDBOX') === 'true'

// FCM v1 — the service account's three fields.
const FCM_PROJECT_ID = Deno.env.get('FCM_PROJECT_ID') ?? ''
const FCM_CLIENT_EMAIL = Deno.env.get('FCM_CLIENT_EMAIL') ?? ''
const FCM_PRIVATE_KEY = Deno.env.get('FCM_PRIVATE_KEY') ?? ''

const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'authorization, x-client-info, apikey, content-type',
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'content-type': 'application/json' },
  })

const b64u = (buf: ArrayBuffer | Uint8Array | string) => {
  const bytes =
    typeof buf === 'string' ? new TextEncoder().encode(buf) : new Uint8Array(buf)
  let s = ''
  for (const b of bytes) s += String.fromCharCode(b)
  return btoa(s).replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '')
}

let vapidKey: CryptoKey | null = null

/** ES256-signed VAPID JWT for one push endpoint. */
async function vapidJwt(endpoint: string): Promise<string> {
  if (!vapidKey) {
    const jwk = JSON.parse(VAPID_PRIVATE_JWK)
    vapidKey = await crypto.subtle.importKey(
      'jwk',
      jwk,
      { name: 'ECDSA', namedCurve: 'P-256' },
      false,
      ['sign'],
    )
  }
  const claims = {
    aud: new URL(endpoint).origin,
    exp: Math.floor(Date.now() / 1000) + 12 * 3600,
    sub: VAPID_SUBJECT,
  }
  const input = `${b64u('{"typ":"JWT","alg":"ES256"}')}.${b64u(JSON.stringify(claims))}`
  const sig = await crypto.subtle.sign(
    { name: 'ECDSA', hash: 'SHA-256' },
    vapidKey,
    new TextEncoder().encode(input),
  )
  return `${input}.${b64u(sig)}`
}

/** One payload-free push. Returns the HTTP status (0 on network error). */
async function push(endpoint: string): Promise<number> {
  try {
    const jwt = await vapidJwt(endpoint)
    const res = await pushProviderFetch(endpoint, {
      method: 'POST',
      redirect: 'error',
      headers: {
        authorization: `vapid t=${jwt}, k=${VAPID_PUBLIC_KEY}`,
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

/** PEM text (with or without armour) → DER bytes for importKey. */
function pemBytes(pem: string): Uint8Array {
  const b64 = pem
    .replace(/-----BEGIN [A-Z0-9 ]+-----/g, '')
    .replace(/-----END [A-Z0-9 ]+-----/g, '')
    .replace(/\s+/g, '')
  const bin = atob(b64)
  const out = new Uint8Array(bin.length)
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i)
  return out
}

/* APNs — ES256 JWT over the founder's .p8, cached inside its one-hour
   window (Apple wants iat fresh within the hour; 50 min is the margin). */
let apnsKey: CryptoKey | null = null
let apnsJwtCached: { jwt: string; at: number } | null = null

async function apnsJwt(): Promise<string> {
  const now = Date.now()
  if (apnsJwtCached && now - apnsJwtCached.at < 50 * 60 * 1000) return apnsJwtCached.jwt
  if (!apnsKey) {
    apnsKey = await crypto.subtle.importKey(
      'pkcs8',
      pemBytes(APNS_PRIVATE_KEY) as BufferSource,
      { name: 'ECDSA', namedCurve: 'P-256' },
      false,
      ['sign'],
    )
  }
  const header = b64u(JSON.stringify({ alg: 'ES256', kid: APNS_KEY_ID }))
  const claims = b64u(JSON.stringify({ iss: APNS_TEAM_ID, iat: Math.floor(now / 1000) }))
  const input = `${header}.${claims}`
  const sig = await crypto.subtle.sign(
    { name: 'ECDSA', hash: 'SHA-256' },
    apnsKey,
    new TextEncoder().encode(input),
  )
  const jwt = `${input}.${b64u(sig)}`
  apnsJwtCached = { jwt, at: now }
  return jwt
}

/** One APNs wake — the fixed text in the member's locale. */
async function pushApns(token: string, locale: string | null | undefined): Promise<{ status: number; reason: string | null }> {
  try {
    const host = APNS_SANDBOX ? 'api.sandbox.push.apple.com' : 'api.push.apple.com'
    const res = await pushProviderFetch(`https://${host}/3/device/${token}`, {
      method: 'POST',
      redirect: 'error',
      headers: {
        authorization: `bearer ${await apnsJwt()}`,
        'apns-topic': APNS_BUNDLE_ID,
        'apns-push-type': 'alert',
        'apns-priority': '5',
        'apns-expiration': String(Math.floor(Date.now() / 1000) + 3600),
        'content-type': 'application/json',
      },
      body: JSON.stringify(apnsPayload(locale)),
    })
    const reason = res.ok ? null : ((await readPushJson(res)) as { reason?: string }).reason ?? null
    return { status: res.status, reason }
  } catch {
    return { status: 0, reason: null }
  }
}

/* FCM v1 — RS256 service-account JWT swapped for an OAuth token, cached
   until it nearly lapses. */
let fcmKey: CryptoKey | null = null
let fcmTokenCached: { token: string; exp: number } | null = null

async function fcmAccessToken(): Promise<string> {
  const now = Math.floor(Date.now() / 1000)
  if (fcmTokenCached && fcmTokenCached.exp - 60 > now) return fcmTokenCached.token
  if (!fcmKey) {
    fcmKey = await crypto.subtle.importKey(
      'pkcs8',
      pemBytes(FCM_PRIVATE_KEY) as BufferSource,
      { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
      false,
      ['sign'],
    )
  }
  const header = b64u(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))
  const claims = b64u(
    JSON.stringify({
      iss: FCM_CLIENT_EMAIL,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
      aud: 'https://oauth2.googleapis.com/token',
      iat: now,
      exp: now + 3600,
    }),
  )
  const input = `${header}.${claims}`
  const sig = await crypto.subtle.sign(
    { name: 'RSASSA-PKCS1-v1_5' },
    fcmKey,
    new TextEncoder().encode(input),
  )
  const res = await pushProviderFetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    redirect: 'error',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: `grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=${input}.${b64u(sig)}`,
  })
  const body = (await readPushJson(res)) as { access_token?: string; expires_in?: number }
  if (!res.ok || !body.access_token) throw new Error(`fcm_oauth_${res.status}`)
  fcmTokenCached = { token: body.access_token, exp: now + (body.expires_in ?? 3600) }
  return body.access_token
}

/** One FCM wake — the same fixed text. The error's status string
    decides whether the token is dead. */
async function pushFcm(token: string, locale: string | null | undefined): Promise<{ status: number; errorStatus: string | null }> {
  try {
    const res = await pushProviderFetch(
      `https://fcm.googleapis.com/v1/projects/${FCM_PROJECT_ID}/messages:send`,
      {
        method: 'POST',
        redirect: 'error',
        headers: {
          authorization: `Bearer ${await fcmAccessToken()}`,
          'content-type': 'application/json',
        },
        body: JSON.stringify(fcmMessage(token, locale)),
      },
    )
    if (res.ok) return { status: res.status, errorStatus: null }
    const body = (await readPushJson(res)) as {
      error?: { status?: string; details?: { errorCode?: string }[] }
    }
    const code = body.error?.details?.find((d) => d.errorCode)?.errorCode ?? body.error?.status ?? null
    return { status: res.status, errorStatus: code }
  } catch {
    return { status: 0, errorStatus: null }
  }
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS })
  if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405)

  const key = req.headers.get('x-notify-key') ?? ''
  if (!secretEquals(key, NOTIFY_CRON_KEY)) {
    return json({ error: 'unauthorized' }, 401)
  }
  const webConfigured = Boolean(VAPID_PRIVATE_JWK && VAPID_PUBLIC_KEY)
  const apnsConfigured = Boolean(APNS_KEY_ID && APNS_TEAM_ID && APNS_PRIVATE_KEY && APNS_BUNDLE_ID)
  const fcmConfigured = Boolean(FCM_PROJECT_ID && FCM_CLIENT_EMAIL && FCM_PRIVATE_KEY)
  if (!webConfigured && !apnsConfigured && !fcmConfigured) {
    return json({ error: 'push_not_configured' }, 503)
  }

  const db = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY)
  const { data: prefs } = await db
    .from('portal_notification_prefs')
    .select('user_id, checkin_enabled, habits_enabled, time_local, days, quiet_until, last_sent_on')
    .or('checkin_enabled.eq.true,habits_enabled.eq.true')

  const stats = { members: prefs?.length ?? 0, sent: 0, web: 0, apns: 0, fcm: 0, skipped_done: 0, skipped_notdue: 0, pruned: 0 }

  for (const pref of (prefs ?? []) as (NotifyPref & { user_id: string })[]) {
    const { data: member } = await db
      .from('portal_members')
      .select('timezone, locale')
      .eq('user_id', pref.user_id)
      .maybeSingle()
    const tz = member?.timezone || 'UTC'
    const { due, day } = isDue(pref, new Date(), tz)
    if (!due) {
      stats.skipped_notdue++
      continue
    }

    // Skip-if-done — the non-negotiable: never ping about a finished act.
    let open = false
    if (pref.checkin_enabled) {
      const { count } = await db
        .from('portal_checkins')
        .select('id', { count: 'exact', head: true })
        .eq('user_id', pref.user_id)
        .eq('day', day)
      if (!count) open = true
    }
    if (!open && pref.habits_enabled) {
      const [{ data: habits }, { data: logs }] = await Promise.all([
        db.from('portal_habits').select('id').eq('user_id', pref.user_id).is('archived_at', null),
        db
          .from('portal_habit_logs')
          .select('habit_id')
          .eq('user_id', pref.user_id)
          .eq('day', day),
      ])
      const kept = new Set((logs ?? []).map((l) => l.habit_id))
      if ((habits ?? []).some((h) => !kept.has(h.id))) open = true
    }
    if (!open) {
      stats.skipped_done++
      continue
    }

    const [{ data: subs }, { data: devices }] = await Promise.all([
      db.from('portal_push_subscriptions').select('id, endpoint').eq('user_id', pref.user_id),
      db.from('portal_device_tokens').select('id, platform, token').eq('user_id', pref.user_id),
    ])

    let delivered = false
    if (webConfigured) {
      for (const sub of subs ?? []) {
        const status = await push(sub.endpoint)
        if (status >= 200 && status < 300) {
          delivered = true
          stats.web++
        }
        if (status === 404 || status === 410) {
          await db.from('portal_push_subscriptions').delete().eq('id', sub.id)
          stats.pruned++
        }
      }
    }

    for (const device of devices ?? []) {
      if (device.platform === 'apns' && apnsConfigured) {
        const { status, reason } = await pushApns(device.token, member?.locale)
        if (status >= 200 && status < 300) {
          delivered = true
          stats.apns++
        } else if (apnsDead(status, reason)) {
          await db.from('portal_device_tokens').delete().eq('id', device.id)
          stats.pruned++
        }
      } else if (device.platform === 'fcm' && fcmConfigured) {
        const { status, errorStatus } = await pushFcm(device.token, member?.locale)
        if (status >= 200 && status < 300) {
          delivered = true
          stats.fcm++
        } else if (fcmDead(status, errorStatus)) {
          await db.from('portal_device_tokens').delete().eq('id', device.id)
          stats.pruned++
        }
      }
    }
    if (delivered) {
      stats.sent++
      await db
        .from('portal_notification_prefs')
        .update({ last_sent_on: day })
        .eq('user_id', pref.user_id)
    }
  }

  return json({ ok: true, ...stats })
})
