/* Server-side authority for assistant-driven organization mutations. The
   digest uses a canonical JSON form (object keys sorted at every depth), so
   the same proposal payload has exactly one identity regardless of key order. */

export type ActionKind =
  | 'read'
  | 'organize'
  | 'remind'
  | 'draft'
  | 'record'
  | 'send'
  | 'money'
  | 'verdict'
export type AutonomyLevel = 'off' | 'suggest' | 'prepare' | 'act'

const RANK: Record<AutonomyLevel, number> = { off: 0, suggest: 1, prepare: 2, act: 3 }

export function canonicalJson(value: unknown): string {
  if (value === null || typeof value !== 'object') return JSON.stringify(value)
  if (Array.isArray(value)) return `[${value.map(canonicalJson).join(',')}]`
  const row = value as Record<string, unknown>
  return `{${
    Object.keys(row).sort().map((key) => `${JSON.stringify(key)}:${canonicalJson(row[key])}`).join(
      ',',
    )
  }}`
}

export async function sha256Hex(text: string): Promise<string> {
  const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, '0')).join('')
}

export function ceilingLevel(ceiling: unknown, kind: ActionKind): AutonomyLevel {
  if (!ceiling || typeof ceiling !== 'object' || Array.isArray(ceiling)) return 'act'
  const value = (ceiling as Record<string, unknown>)[kind]
  return value === 'off' || value === 'suggest' || value === 'prepare' || value === 'act'
    ? value
    : 'act'
}

/** Whether the organization ceiling permits this stage. Drafts made at the
    member's explicit request need `suggest`; filing or executing an approved
    organization mutation needs `prepare`; only an autonomous server action
    would need `act` (Ops has none). */
export function ceilingAllows(
  ceiling: unknown,
  kind: ActionKind,
  stage: 'requested_draft' | 'proposal' | 'approved_execution' | 'autonomous',
): boolean {
  const required: AutonomyLevel = stage === 'requested_draft'
    ? 'suggest'
    : stage === 'autonomous'
    ? 'act'
    : 'prepare'
  return RANK[ceilingLevel(ceiling, kind)] >= RANK[required]
}
