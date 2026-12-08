/**
 * cfAccess — Cloudflare Access service-token headers for local-model
 * endpoints (judge.dutiva.ca and friends). Per-endpoint env pairs, not
 * global: a blanket header would leak the token to any third-party
 * base URL someone configures later. Unset = empty headers.
 */
export function cfAccessHeaders(
  idVar: string,
  secretVar: string,
): Record<string, string> {
  const id = Deno.env.get(idVar)
  const secret = Deno.env.get(secretVar)
  return id && secret
    ? { 'CF-Access-Client-Id': id, 'CF-Access-Client-Secret': secret }
    : {}
}
