/**
 * The network and text layer for monitor-law-changes — fetch with timeouts,
 * Range requests for big XML/zip sources, HTML text extraction, hashing.
 */
import type { PageConfig } from './pages.ts'
import type { RangeFetcher } from './zipRange.ts'
import { declaredOver, readStreamAtMost, readTextAtMost } from '../_shared/httpBody.ts'
import { providerFetch } from '../_shared/providerFetch.ts'
import { isAllowedLawHost } from './lawHosts.ts'

export const LAW_MONITOR_UA =
  'Dutiva-LawMonitor/2.1 (compliance@dutiva.ca; Canadian employment law compliance platform)'

export interface FetchResult {
  ok: boolean
  text: string | null
  /** May differ from the requested URL when a redirect was followed. */
  finalUrl: string
  wasRedirected: boolean
  statusCode: number
}

export function extractText(html: string): string {
  return html
    .replace(/<script[\s\S]*?<\/script>/gi, '')
    .replace(/<style[\s\S]*?<\/style>/gi, '')
    .replace(/<[^>]+>/g, ' ')
    .replace(/&nbsp;/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/\s+/g, ' ')
    .trim()
}

export async function sha256(text: string): Promise<string> {
  const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  return Array.from(new Uint8Array(buf))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('')
}

/**
 * Bytes requested from an XML statute. Everything read from those documents
 * lives in the `<Identification>` block at the very top, and the Acts run to
 * megabytes, so a Range request turns each check into a couple of KB. A server
 * that ignores `Range` simply returns the whole file, which still parses.
 */
export const XML_HEAD_BYTES = 16384

/* Government legislation pages and XML statutes are public/provider-controlled
   memory input. HTML pages are ordinarily far below 2 MiB. The XML path asks
   for only the 16 KiB identification head; the 8 MiB fallback ceiling bounds
   a server that ignores Range and returns the whole Act instead. */
export const LAW_HTML_RESPONSE_LIMIT = 2 * 1024 * 1024
export const LAW_XML_RESPONSE_LIMIT = 8 * 1024 * 1024
/* The Québec archive is documented at about 45 MiB. Keep fallback whole-file
   reads bounded rather than accepting an unlimited response when a host does
   not honour Range. */
export const LAW_ZIP_FALLBACK_RESPONSE_LIMIT = 64 * 1024 * 1024


const LAW_REDIRECT_STATUSES = new Set([301, 302, 303, 307, 308])
const LAW_MAX_REDIRECTS = 3

interface LawResponse {
  res: Response
  finalUrl: string
  wasRedirected: boolean
}

/* Follow only redirects that stay inside the reviewed legislation authority
   set. Fetch's automatic redirect mode would otherwise let a compromised or
   misconfigured source pull the server into an arbitrary internal or external
   target. The caller's timeout covers the whole chain, not each hop. */
async function fetchLawRedirectChain(
  url: string,
  init: RequestInit,
  timeoutMs: number,
): Promise<LawResponse> {
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), timeoutMs)
  try {
    let current = url
    let redirects = 0
    for (;;) {
      const res = await providerFetch(current, {
        ...init,
        redirect: 'manual',
        signal: controller.signal,
      }, timeoutMs)
      if (!LAW_REDIRECT_STATUSES.has(res.status)) {
        return { res, finalUrl: current, wasRedirected: current !== url }
      }
      redirects += 1
      const location = res.headers.get('location')
      if (redirects > LAW_MAX_REDIRECTS || !location) throw new Error('law redirect refused')
      let next: string
      try {
        next = new URL(location, current).toString()
      } catch {
        throw new Error('law redirect refused')
      }
      if (!isAllowedLawHost(next)) throw new Error('law redirect target refused')
      await res.body?.cancel().catch(() => {})
      current = next
    }
  } finally {
    clearTimeout(timer)
  }
}

export async function fetchWithTimeout(
  url: string,
  timeoutMs = 18000,
  rangeBytes?: number,
): Promise<FetchResult> {
  try {
    const { res, finalUrl, wasRedirected } = await fetchLawRedirectChain(url, {
      headers: {
        'User-Agent': LAW_MONITOR_UA,
        Accept: 'text/html,application/xhtml+xml,application/pdf,*/*',
        ...(rangeBytes === undefined ? {} : { Range: `bytes=0-${rangeBytes - 1}` }),
      },
    }, timeoutMs)
    const maxBytes = rangeBytes === undefined ? LAW_HTML_RESPONSE_LIMIT : LAW_XML_RESPONSE_LIMIT
    const text = res.ok ? await readTextAtMost(res, maxBytes) : null
    const withinCeiling = text !== null
    return {
      ok: res.ok && withinCeiling,
      text,
      finalUrl,
      wasRedirected,
      statusCode: res.status,
    }
  } catch {
    return { ok: false, text: null, finalUrl: url, wasRedirected: false, statusCode: 0 }
  }
}

/** Content-Length of a remote file without downloading it. */
export async function headContentLength(url: string): Promise<number | null> {
  try {
    const { res } = await fetchLawRedirectChain(url, { method: 'HEAD' }, 12_000)
    if (!res.ok) return null
    const len = Number(res.headers.get('content-length'))
    return Number.isFinite(len) && len > 0 ? len : null
  } catch {
    return null
  }
}

/**
 * A RangeFetcher for a remote file. The Données Québec host answers 206
 * (verified 2026-10-04); a server that ignores Range returns 200 with the
 * whole file — still correct once sliced to the requested window.
 */
export function zipRangeFetcher(url: string): RangeFetcher {
  return async (start: number, end: number) => {
    const { res } = await fetchLawRedirectChain(url, {
      headers: { Range: `bytes=${start}-${end}`, 'User-Agent': LAW_MONITOR_UA },
    }, 18_000)
    if (!res.ok && res.status !== 206) throw new Error(`range fetch failed: HTTP ${res.status}`)
    const wanted = end - start + 1
    const maxBytes = res.status === 206 ? wanted : LAW_ZIP_FALLBACK_RESPONSE_LIMIT
    if (declaredOver(res.headers, maxBytes)) {
      throw new Error('range fetch exceeded its byte ceiling')
    }
    const bytes = await readStreamAtMost(res.body, maxBytes)
    if (bytes === null) throw new Error('range fetch exceeded its byte ceiling')
    const buf = new Uint8Array(bytes)
    return res.status === 200 ? buf.subarray(start, end + 1) : buf
  }
}

/** Try the primary URL, then each fallback in order. First success wins. */
export async function fetchWithFallbacks(page: PageConfig): Promise<FetchResult & { usedUrl: string }> {
  const urls = [page.url, ...page.fallbacks]
  const rangeBytes = page.source?.kind === 'justice-xml' ? XML_HEAD_BYTES : undefined
  let lastResult: FetchResult = {
    ok: false,
    text: null,
    finalUrl: page.url,
    wasRedirected: false,
    statusCode: 0,
  }
  for (const url of urls) {
    const result = await fetchWithTimeout(url, 18000, rangeBytes)
    if (result.ok) return { ...result, usedUrl: url }
    lastResult = result
  }
  return { ...lastResult, usedUrl: page.url }
}
