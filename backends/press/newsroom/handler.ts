/* The newsroom's request handling (NEWSROOM.md): a Web-standard Request in,
   a Response out. Parses the route, reads the organization's newsroom
   through the two anon functions (0005_press_newsroom.sql) with the public
   anon key, and answers the rendered page with its status and headers.

   Runs as a Vercel Edge Function (api/newsroom.ts) and under `deno test`
   with a stand-in fetch. Never holds a service key: the anon key's whole
   reach is press_newsroom and press_newsroom_release. */

import {
  type Lang,
  type Newsroom,
  type NewsroomAsset,
  type NewsroomOrg,
  type NewsroomRelease,
  type NewsroomReleasePage,
  renderIndex,
  renderNotFound,
  renderRelease,
  renderUnavailable,
} from './render.ts'
import { readTextResponseAtMost } from '../supabase/functions/_shared/httpBody.ts'

export interface NewsroomEnv {
  /** PRESS_SUPABASE_URL: the Press project's URL. */
  supabaseUrl?: string
  /** PRESS_SUPABASE_ANON_KEY: the project's public anon key, never a service key. */
  anonKey?: string
  /** A stand-in for tests; the platform's fetch otherwise. */
  fetch?: typeof fetch
  /** Per-call budget for the database read. */
  timeoutMs?: number
}

export type Route =
  | { kind: 'index'; lang: Lang; org: string }
  | { kind: 'release'; lang: Lang; org: string; release: string }

const SEGMENT = /^[a-z0-9-]{1,80}$/
/** The largest answer the page will read; the functions cap rows well below it. */
const MAX_BYTES = 2_000_000

export const SECURITY_HEADERS: Record<string, string> = {
  'Content-Security-Policy':
    "default-src 'none'; style-src 'unsafe-inline'; img-src 'self' https:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'strict-origin-when-cross-origin',
}

export const CACHE_FOUND = 'no-store'
/** Short, so a page published a moment ago shows soon. */
export const CACHE_NOT_FOUND = 'public, max-age=60, s-maxage=60'

// ── Routes ───────────────────────────────────────────────────────────────────

/** The four shapes, and the rewrite target `/api/newsroom?lang&org&release`
    vercel.json sends them to. Null: not a newsroom address (a 404). */
export function parseRoute(url: URL): Route | null {
  let path = url.pathname
  if (path.length > 1 && path.endsWith('/')) path = path.slice(0, -1)

  let lang: Lang
  let org: string | null
  let release: string | null
  if (path === '/api/newsroom') {
    const l = url.searchParams.get('lang') ?? 'en'
    if (l !== 'en' && l !== 'fr') return null
    lang = l
    org = url.searchParams.get('org')
    release = url.searchParams.get('release')
  } else {
    const parts = path.split('/').slice(1)
    let rest: string[]
    if (parts[0] === 'newsroom') {
      lang = 'en'
      rest = parts.slice(1)
    } else if (parts[0] === 'fr' && parts[1] === 'salle-de-presse') {
      lang = 'fr'
      rest = parts.slice(2)
    } else {
      return null
    }
    if (rest.length < 1 || rest.length > 2) return null
    org = rest[0]
    release = rest[1] ?? null
  }
  if (org === null || !SEGMENT.test(org)) return null
  if (release === null || release === '') return { kind: 'index', lang, org }
  if (!SEGMENT.test(release)) return null
  return { kind: 'release', lang, org, release }
}

function langOf(url: URL): Lang {
  return url.pathname.startsWith('/fr/') || url.searchParams.get('lang') === 'fr' ? 'fr' : 'en'
}

// ── The database's answers ───────────────────────────────────────────────────

class BadAnswer extends Error {}

const str = (v: unknown, what: string): string => {
  if (typeof v !== 'string') throw new BadAnswer(what)
  return v
}
const obj = (v: unknown, what: string): Record<string, unknown> => {
  if (typeof v !== 'object' || v === null || Array.isArray(v)) throw new BadAnswer(what)
  return v as Record<string, unknown>
}
const arr = (v: unknown, what: string): unknown[] => {
  if (!Array.isArray(v)) throw new BadAnswer(what)
  return v
}

function parseOrg(v: unknown): NewsroomOrg {
  const o = obj(v, 'org')
  return {
    name: str(o.name, 'org.name'),
    slug: str(o.slug, 'org.slug'),
    newsroomEmail: str(o.newsroom_email ?? '', 'org.newsroom_email'),
  }
}

function parseRelease(v: unknown): NewsroomRelease {
  const r = obj(v, 'release')
  return {
    slug: str(r.slug, 'release.slug'),
    titleEn: str(r.title_en, 'release.title_en'),
    titleFr: str(r.title_fr, 'release.title_fr'),
    bodyEn: str(r.body_en, 'release.body_en'),
    bodyFr: str(r.body_fr, 'release.body_fr'),
    publishedAt: str(r.published_at, 'release.published_at'),
  }
}

const FILE_KEY = /^[0-9a-f-]{36}\/[0-9a-f-]{36}\/[0-9a-f-]{36}$/

function parseAsset(v: unknown, supabaseUrl?: string): NewsroomAsset {
  const a = obj(v, 'asset')
  const key = a.storage_key == null ? null : str(a.storage_key, 'asset.storage_key')
  const fileUrl = key && supabaseUrl && FILE_KEY.test(key)
    ? `${supabaseUrl.replace(/\/+$/, '')}/functions/v1/press-file?key=${encodeURIComponent(key)}`
    : null
  return {
    kind: str(a.kind, 'asset.kind'),
    title: str(a.title, 'asset.title'),
    bodyEn: str(a.body_en, 'asset.body_en'),
    bodyFr: str(a.body_fr, 'asset.body_fr'),
    storageKey: key,
    fileUrl,
  }
}

export function parseNewsroom(v: unknown, supabaseUrl?: string): Newsroom {
  const n = obj(v, 'newsroom')
  return {
    org: parseOrg(n.org),
    releases: arr(n.releases, 'releases').map(parseRelease),
    assets: arr(n.assets, 'assets').map((a) => parseAsset(a, supabaseUrl)),
  }
}

export function parseReleasePage(v: unknown): NewsroomReleasePage {
  const p = obj(v, 'release page')
  return { org: parseOrg(p.org), release: parseRelease(p.release) }
}

type Read = { ok: true; value: unknown } | { ok: false }

async function rpc(env: NewsroomEnv, fn: string, args: Record<string, string>): Promise<Read> {
  const base = env.supabaseUrl!.replace(/\/+$/, '')
  const doFetch = env.fetch ?? fetch
  try {
    const res = await doFetch(`${base}/rest/v1/rpc/${fn}`, {
      method: 'POST',
      headers: {
        apikey: env.anonKey!,
        Authorization: `Bearer ${env.anonKey}`,
        'Content-Type': 'application/json',
        Accept: 'application/json',
      },
      body: JSON.stringify(args),
      signal: AbortSignal.timeout(env.timeoutMs ?? 8000),
    })
    if (!res.ok) {
      await res.body?.cancel()
      return { ok: false }
    }
    const text = await readTextResponseAtMost(res, MAX_BYTES)
    if (text === null) return { ok: false }
    return { ok: true, value: text.trim() === '' ? null : JSON.parse(text) }
  } catch {
    return { ok: false }
  }
}

function configured(env: NewsroomEnv): boolean {
  if (!env.supabaseUrl || !env.anonKey) return false
  try {
    const u = new URL(env.supabaseUrl)
    return u.protocol === 'https:' ||
      (u.protocol === 'http:' && (u.hostname === 'localhost' || u.hostname === '127.0.0.1'))
  } catch {
    return false
  }
}

// ── Responses ────────────────────────────────────────────────────────────────

function html(status: number, body: string, cache: string, head: boolean): Response {
  return new Response(head ? null : body, {
    status,
    headers: {
      ...SECURITY_HEADERS,
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': cache,
    },
  })
}

const notFound = (lang: Lang, head: boolean) =>
  html(404, renderNotFound(lang), CACHE_NOT_FOUND, head)
const unavailable = (status: number, lang: Lang, head: boolean) =>
  html(status, renderUnavailable(lang), 'no-store', head)

export async function handle(request: Request, env: NewsroomEnv): Promise<Response> {
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return new Response('Method not allowed\n', {
      status: 405,
      headers: {
        ...SECURITY_HEADERS,
        Allow: 'GET, HEAD',
        'Content-Type': 'text/plain; charset=utf-8',
        'Cache-Control': 'no-store',
      },
    })
  }
  const head = request.method === 'HEAD'
  const url = new URL(request.url)
  const route = parseRoute(url)
  // A malformed address is refused before any read.
  if (!route) return notFound(langOf(url), head)
  if (!configured(env)) return unavailable(503, route.lang, head)

  const read = route.kind === 'index'
    ? await rpc(env, 'press_newsroom', { p_org: route.org })
    : await rpc(env, 'press_newsroom_release', { p_org: route.org, p_slug: route.release })
  if (!read.ok) return unavailable(502, route.lang, head)
  // Unknown and unpublished are the same null, so the same 404.
  if (read.value === null) return notFound(route.lang, head)

  try {
    const page = route.kind === 'index'
      ? renderIndex(parseNewsroom(read.value, env.supabaseUrl), route.lang)
      : renderRelease(parseReleasePage(read.value), route.lang)
    return html(200, page, CACHE_FOUND, head)
  } catch (e) {
    if (e instanceof BadAnswer) return unavailable(502, route.lang, head)
    throw e
  }
}
