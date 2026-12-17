/** Validation for operator-configured endpoint URLs that receive credentials
    or signed object addresses. These are not member-owned model endpoints:
    outside loopback-only disposable validation they must use HTTPS, and they
    must not smuggle credentials, query strings, fragments or surrounding
    whitespace into the configured authority. */

function loopbackHostname(hostname: string): boolean {
  const host = hostname.toLowerCase().replace(/\.$/, '')
  if (host === 'localhost' || host === '[::1]' || host === '::1') return true
  const parts = host.split('.')
  return parts.length === 4 && parts.every((part) => /^\d+$/.test(part)) &&
    Number(parts[0]) === 127 && parts.every((part) => Number(part) <= 255)
}

export function operatorEndpointUrlOk(url: string): boolean {
  if (!url || url.trim() !== url) return false
  let parsed: URL
  try {
    parsed = new URL(url)
  } catch {
    return false
  }
  const authority = /^[A-Za-z][A-Za-z0-9+.-]*:\/\/([^/?#]+)/.exec(url)?.[1]
  if (!authority || authority.includes('@')) return false
  if (parsed.username || parsed.password || parsed.search || parsed.hash) return false
  if (parsed.protocol === 'https:') return true
  return parsed.protocol === 'http:' && loopbackHostname(parsed.hostname)
}

/** The exact configured endpoint when it is safe to call, otherwise null. */
export function operatorEndpointUrl(raw: string | undefined): string | null {
  if (!raw || !operatorEndpointUrlOk(raw)) return null
  return raw
}
