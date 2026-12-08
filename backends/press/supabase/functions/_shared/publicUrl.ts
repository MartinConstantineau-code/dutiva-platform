/* The one way Press fetches a URL someone else chose (a pasted link, a saved
   feed): public http(s) only, every redirect hop re-checked, a timeout and a
   byte cap (DESK.md, sweep pass 0 and fetch-meta). Ported from the portal's
   pr-fetch-meta/handlers.ts and pr-mentions-feed's fetch loop, tightened to
   the spec: any literal IP is refused (not only private ones), and so are
   credentials in the URL, single-label hosts and non-web ports, so neither
   function can be turned into a network scanner.

   Out of scope, as in the portal: DNS rebinding (a public name that
   resolves to a private address). The edge runtime gives no resolver hook;
   the hostname checks below are the boundary. */

export type FetchImpl = (input: string | URL, init?: RequestInit) => Promise<Response>

const PRIVATE_SUFFIXES = ['.localhost', '.internal', '.local', '.lan', '.home.arpa', '.intranet']
const PRIVATE_HOSTS = new Set(['localhost', 'localhost.localdomain', 'metadata.google.internal'])

/** Throws 'invalid_url' (not a web URL) or 'private_url' (not public). */
export function assertPublicHttpUrl(raw: string): URL {
  let url: URL
  try {
    url = new URL(raw.trim())
  } catch {
    throw new Error('invalid_url')
  }
  if (url.protocol !== 'http:' && url.protocol !== 'https:') throw new Error('invalid_url')
  if (url.username !== '' || url.password !== '') throw new Error('private_url')
  if (url.port !== '' && url.port !== '80' && url.port !== '443') throw new Error('private_url')
  const host = url.hostname.toLowerCase().replace(/\.$/, '')
  if (host === '' || PRIVATE_HOSTS.has(host)) throw new Error('private_url')
  if (PRIVATE_SUFFIXES.some((s) => host.endsWith(s))) throw new Error('private_url')
  // The URL parser folds 0x7f.1, 2130706433 and friends to dotted form.
  if (/^\d{1,3}(\.\d{1,3}){3}$/.test(host)) throw new Error('private_url')
  if (host.startsWith('[') || host.includes(':')) throw new Error('private_url')
  if (!host.includes('.')) throw new Error('private_url')
  return url
}

export type CappedFetch =
  | { ok: true; text: string; finalUrl: string; contentType: string }
  | {
    ok: false
    error: 'invalid_url' | 'private_url' | 'fetch_failed' | 'too_large'
    status?: number
  }

export interface CapOptions {
  timeoutMs: number
  maxBytes: number
  maxRedirects: number
  /** 'fail' refuses a body over the cap; 'truncate' keeps the first bytes. */
  overflow: 'fail' | 'truncate'
  accept: string
  userAgent: string
  fetchImpl?: FetchImpl
}

export async function fetchPublic(raw: string, opts: CapOptions): Promise<CappedFetch> {
  let target: URL
  try {
    target = assertPublicHttpUrl(raw)
  } catch (e) {
    return {
      ok: false,
      error: (e as Error).message === 'invalid_url' ? 'invalid_url' : 'private_url',
    }
  }
  const fetchImpl = opts.fetchImpl ?? fetch
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), opts.timeoutMs)
  try {
    let res: Response | null = null
    for (let hops = 0; hops <= opts.maxRedirects; hops++) {
      const r = await fetchImpl(target, {
        signal: controller.signal,
        redirect: 'manual',
        headers: { 'User-Agent': opts.userAgent, Accept: opts.accept },
      })
      const loc = r.headers.get('location')
      if (r.status >= 300 && r.status < 400 && loc) {
        await r.body?.cancel()
        try {
          target = assertPublicHttpUrl(new URL(loc, target).toString())
        } catch {
          return { ok: false, error: 'private_url' }
        }
        continue
      }
      res = r
      break
    }
    if (!res) return { ok: false, error: 'fetch_failed' }
    if (!res.ok) {
      await res.body?.cancel()
      return { ok: false, error: 'fetch_failed', status: res.status }
    }
    const reader = res.body?.getReader()
    if (!reader) return { ok: false, error: 'fetch_failed' }
    const chunks: Uint8Array[] = []
    let size = 0
    for (;;) {
      const { done, value } = await reader.read()
      if (done) break
      if (size + value.byteLength > opts.maxBytes) {
        await reader.cancel()
        if (opts.overflow === 'fail') return { ok: false, error: 'too_large' }
        chunks.push(value.slice(0, opts.maxBytes - size))
        size = opts.maxBytes
        break
      }
      size += value.byteLength
      chunks.push(value)
    }
    const buf = new Uint8Array(size)
    let off = 0
    for (const c of chunks) {
      buf.set(c, off)
      off += c.byteLength
    }
    return {
      ok: true,
      text: new TextDecoder().decode(buf),
      finalUrl: target.toString(),
      contentType: res.headers.get('content-type') ?? '',
    }
  } catch {
    return { ok: false, error: 'fetch_failed' }
  } finally {
    clearTimeout(timer)
  }
}
