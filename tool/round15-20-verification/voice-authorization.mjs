// Review-only gate for the product server, not an issuer or database policy.
// consume must atomically verify a server-issued unused permit, current
// membership/consent, provider enabled state, expiry and trusted non-safety
// classification. Never supply consume from a client or a local cache.
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const bounded = (v, n) => typeof v === 'string' && v.length > 0 && v.length <= n;

export async function authorizeGeneratedSpeech(request, server, consume) {
  if (!request || !server || typeof consume !== 'function' ||
      !bounded(server.ownerId, 128) || !bounded(server.configRevision, 128) ||
      !bounded(server.voice, 128) || server.enabled !== true ||
      !['parts', 'legacy'].includes(server.route) || !['en','fr'].includes(request.lang) ||
      typeof request.permitId !== 'string' || !uuid.test(request.permitId) ||
      request.voice !== server.voice || typeof request.text !== 'string' ||
      !request.text.trim() || Array.from(request.text).length > 2000) return false;
  // Text is exactly what the approved provider would receive. No trim,
  // normalization, truncation or client-supplied safety claim enters the digest.
  try {
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(request.text));
    const textDigest = Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2,'0')).join('');
    return (await consume({ownerId:server.ownerId, permitId:request.permitId,
      route:server.route, voice:server.voice, configRevision:server.configRevision,
      lang:request.lang, textDigest})) === true;
  } catch {
    return false;
  }
}
