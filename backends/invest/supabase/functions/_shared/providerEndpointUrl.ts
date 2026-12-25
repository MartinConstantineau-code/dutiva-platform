/** Validation for operator-configured provider endpoint URLs that receive
    credentials or holder-derived content. Outside loopback-only disposable
    validation they must use HTTPS, and they must not smuggle credentials,
    query strings, fragments or surrounding whitespace into the configured
    authority. */

function loopbackHostname(hostname: string): boolean {
  const host = hostname.toLowerCase().replace(/\.$/, "");
  if (host === "localhost" || host === "[::1]" || host === "::1") return true;
  const parts = host.split(".");
  return parts.length === 4 && parts.every((part) => /^\d+$/.test(part)) &&
    Number(parts[0]) === 127 && parts.every((part) => Number(part) <= 255);
}

export function providerBaseUrlOk(url: string): boolean {
  if (!url || url.trim() !== url) return false;
  let parsed: URL;
  try {
    parsed = new URL(url);
  } catch {
    return false;
  }
  const authority = /^[A-Za-z][A-Za-z0-9+.-]*:\/\/([^/?#]+)/.exec(url)?.[1];
  if (!authority || authority.includes("@")) return false;
  if (parsed.username || parsed.password || parsed.search || parsed.hash) return false;
  if (parsed.protocol === "https:") return true;
  return parsed.protocol === "http:" && loopbackHostname(parsed.hostname);
}

/** The validated provider base in the exact shape endpoint paths are
    appended to: no trailing slash, or null when it is not trustworthy. */
export function providerBaseUrl(raw: string | undefined): string | null {
  if (!raw || !providerBaseUrlOk(raw)) return null;
  return raw.replace(/\/+$/, "");
}
