/**
 * Trusted generated-speech permit helpers shared by `mira-chat` (trusted
 * issuance) and `portal-voice` (atomic consumption/freshness checks).
 * They carry digests and non-secret provider configuration only — never
 * provider keys, text or audio.
 */

export type VoicePermitRoute = 'parts' | 'legacy'

export interface VoicePermitCall {
  userId: string
  permitId: string
  route: VoicePermitRoute
  voice: string
  lang: 'en' | 'fr'
  textDigest: string
  providerRevision: string
}

export type VoicePermitState =
  | 'ok'
  | 'not_found'
  | 'replayed'
  | 'not_consumed'
  | 'expired'
  | 'mismatch'
  | 'not_entitled'
  | 'stale_consent'

export function canonicalJson(value: unknown): string {
  if (value === null || typeof value !== 'object') return JSON.stringify(value)
  if (Array.isArray(value)) return `[${value.map(canonicalJson).join(',')}]`
  const row = value as Record<string, unknown>
  return `{${Object.keys(row)
    .sort()
    .map((key) => `${JSON.stringify(key)}:${canonicalJson(row[key])}`)
    .join(',')}}`
}

export async function sha256Hex(text: string): Promise<string> {
  const bytes = new TextEncoder().encode(text)
  const digest = await globalThis.crypto.subtle.digest('SHA-256', bytes)
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, '0')).join('')
}

/** Provider identity without secrets. A change to endpoint, voice, model,
    language set or wire format is a different provider configuration and
    therefore invalidates permits issued for the old one. */
export async function voiceProviderRevision(config: Record<string, unknown>): Promise<string> {
  return sha256Hex(canonicalJson(config))
}

export function partsProviderConfig(input: {
  url: string
  voice: string
  langs: string[]
  maxSentences: number
  sentenceTimeoutMs: number
  totalTimeoutMs: number
}): Record<string, unknown> {
  return {
    route: 'parts',
    url: input.url,
    voice: input.voice,
    langs: [...input.langs].sort(),
    maxSentences: input.maxSentences,
    sentenceTimeoutMs: input.sentenceTimeoutMs,
    totalTimeoutMs: input.totalTimeoutMs,
  }
}

export function legacyProviderConfig(input: {
  url: string
  model: string
  voice: string
  format: string
  timeoutMs: number
}): Record<string, unknown> {
  return {
    route: 'legacy',
    url: input.url.replace(/\/+$/, ''),
    model: input.model,
    voice: input.voice,
    format: input.format,
    timeoutMs: input.timeoutMs,
  }
}

export function validPermitId(value: unknown): value is string {
  return (
    typeof value === 'string' &&
    /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/.test(value)
  )
}

export function textWithinCap(text: string, chars = 2000): boolean {
  return Array.from(text).length <= chars
}
