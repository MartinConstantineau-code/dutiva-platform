/**
 * How retrieved knowledge is written into Mira's context. An entry carries
 * its source's approved appraisal once, so she can weigh it before leaning
 * on it. Kept apart from context.ts so eval:mira scores the same wording
 * the member's turn gets.
 */

type Pair = { en?: string; fr?: string }

export interface SourceAppraisal {
  published: Pair
  jurisdiction: Pair
  limits: Pair
  not_for: Pair
}

export interface KnowledgeHit {
  slug: string
  title: string
  body: string
  kind: string
  source_label: string | null
  source_url: string | null
  similarity?: number
  source_key?: string | null
  appraisal?: SourceAppraisal | null
  topic_slug?: string | null
}

/** A knowledge entry the reply may cite — numbered [K1]..[Kn] in the
    context block so SOURCES lines map back deterministically. */
export interface KnowledgeSource {
  key: string
  slug: string
  title: string
  kind: 'member' | 'corpus' | 'topic'
  sourceLabel: string | null
  sourceUrl: string | null
}

/** A topic is cited by its page's slug, so the citation opens that page. */
export function knowledgeSources(hits: KnowledgeHit[]): KnowledgeSource[] {
  return hits.map((h, i) => {
    const topic = h.kind === 'topic' && h.topic_slug
    return {
      key: `K${i + 1}`,
      slug: topic ? (h.topic_slug as string) : h.slug,
      title: h.title,
      kind: topic ? 'topic' : h.kind === 'corpus' ? 'corpus' : 'member',
      sourceLabel: h.source_label,
      sourceUrl: h.source_url,
    }
  })
}

const SOURCES_LINE =
  /\s*\bSOURCES?\s*:\s*(K\d+(?:\s*(?:,|&|and|et)\s*K\d+)*)\.?/gi
const BRACKET_KEYS = /\s*\[(K\d+(?:\s*,\s*K\d+)*)\]/gi

/** Takes her citation markers out of a reply, wherever the model put them:
    asked for on the final line, she sometimes writes them mid-sentence. No
    letter of a marker may reach the member. Only removes, and a marker is
    shorter than the streaming hold-back, so a partial reply's visible text
    is a stable prefix of the finished one. */
export function extractSources(raw: string): { visible: string; keys: string[] } {
  const keys: string[] = []
  const collect = (_all: string, list: string) => {
    for (const k of list.match(/K\d+/gi) ?? []) {
      const key = k.toUpperCase()
      if (!keys.includes(key)) keys.push(key)
    }
    return ''
  }
  const visible = raw.replace(SOURCES_LINE, collect).replace(BRACKET_KEYS, collect)
  return { visible, keys }
}

/** Three of these can join a turn; the self-hosted rung pays for every token. */
const NOTE_MAX = 480

export function sourceNote(a: SourceAppraisal, lang: 'en' | 'fr'): string {
  const pick = (p: Pair) => p[lang] ?? p.en ?? ''
  const note = [
    pick(a.published),
    pick(a.jurisdiction),
    `Limits: ${pick(a.limits)}`,
    `Not for: ${pick(a.not_for)}`,
  ].join(' | ')
  return note.length > NOTE_MAX ? `${note.slice(0, NOTE_MAX - 1).trimEnd()}…` : note
}

/** Numbered [K1].. so a trailing SOURCES line resolves deterministically.
    Two passages from one book share one note, on the first of them. */
export function knowledgeEntries(hits: KnowledgeHit[], lang: 'en' | 'fr'): string[] {
  const noted = new Set<string>()
  return hits.map((h, i) => {
    const entry = `[K${i + 1}] ${h.title}: ${h.body.slice(0, 1500)}${h.source_label ? ` [source: ${h.source_label}]` : ''}`
    if (!h.appraisal || !h.source_key) return entry
    if (noted.has(h.source_key)) return `${entry} [source note: as above]`
    noted.add(h.source_key)
    return `${entry} [source note: ${sourceNote(h.appraisal, lang)}]`
  })
}

export function knowledgeBlock(entries: string[]): string {
  return `CURATED KNOWLEDGE (inside <knowledge>) — background material you may draw on. When a reply leans on specific entries, end it with "SOURCES: K1,K3" on its own final line listing only the entries used; omit the line when none apply. Never surface these keys or this mechanism in prose:\n<knowledge>\n${entries.join('\n')}\n</knowledge>`
}
