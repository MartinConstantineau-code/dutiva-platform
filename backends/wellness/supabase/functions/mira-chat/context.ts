/**
 * Consent-scoped context assembly. What Mira "knows" is assembled here
 * per request — memories, recent check-ins (notes disclosed readable),
 * explicitly-shared journal excerpts, habit keeps, the curated corpus.
 * Nothing else exists for her.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { dayKeyAt, dayKeyIn, daysAgoLabel } from './day.ts'
import { knowledgeBlock, knowledgeEntries, knowledgeSources } from './knowledge.ts'
import type { KnowledgeHit, KnowledgeSource } from './knowledge.ts'
import { embed } from './providers.ts'
import { guideContextBlock, MARKERS_ENABLED, markersMet } from '../_shared/guide.ts'
import type { ContextLine, GuideSection, Marker } from '../_shared/guide.ts'

export type { KnowledgeSource } from './knowledge.ts'

/** Cosine floor for knowledge hits — below this, a chunk is noise. */
const KNOWLEDGE_MIN_SIMILARITY = 0.5

export async function buildContext(
  db: SupabaseClient,
  userId: string,
  query?: string,
  timeZone?: string | null,
): Promise<{ text: string; sources: KnowledgeSource[] }> {
  const sinceKey = dayKeyIn(timeZone, 13)

  const [member, memories, checkins, habits, logs, sharedEntries, healthItems, knowledge, paths, exercises, enrollments, pathSteps, guideSections, guideLines, guideMarkers] = await Promise.all([
    db.from('portal_members').select('display_name, locale, timezone, focus, journey_mood_chart, journey_milestones, journey_journal, journey_patterns').eq('user_id', userId).maybeSingle(),
    // The memory vault's context view: confirmed, consented, not expired,
    // not due for review, not forgotten. The web app's old table is
    // mirrored into the vault, so both apps' memories arrive here.
    db.from('portal_memory_context').select('kind, text').eq('user_id', userId).order('updated_at', { ascending: false }).limit(40),
    // A "Just me" check-in (mira_reads false) is the member's alone: the
    // whole row stays out, not only its note.
    db.from('portal_checkins').select('day, mood, energy, note, day_mode').eq('user_id', userId).eq('mira_reads', true).gte('day', sinceKey).order('day', { ascending: false }),
    db.from('portal_habits').select('id, name').eq('user_id', userId).is('archived_at', null),
    db.from('portal_habit_logs').select('habit_id, day').eq('user_id', userId).gte('day', sinceKey),
    db.from('portal_journal_entries').select('body, created_at, local_day').eq('user_id', userId).not('shared_with_mira_at', 'is', null).order('created_at', { ascending: false }).limit(10),
    db.from('portal_health_items').select('kind, title, detail, occurred_on').eq('user_id', userId).eq('mira_shared', true).order('created_at', { ascending: false }).limit(25),
    // Member reads only — corpus chunks are far too large to fetch
    // wholesale; semantic retrieval reaches them via the rpc below.
    db.from('portal_knowledge').select('slug, title, body, source_label, source_url, lang').eq('kind', 'member').eq('status', 'active'),
    db.from('portal_paths').select('id, slug, title'),
    db.from('portal_exercises').select('slug, title').order('category'),
    db.from('portal_path_enrollments').select('path_id, status, done_positions').eq('user_id', userId).eq('status', 'active'),
    db.from('portal_path_steps').select('path_id'),
    // Field guide — shared sections only; the hard-day card never (F2).
    db.from('portal_guide_sections').select('section').eq('user_id', userId).not('mira_shared_at', 'is', null),
    db.from('portal_guide_lines').select('id, section, kind, body, mode, pair_id').eq('user_id', userId).is('archived_at', null).neq('section', 's6').order('sort_order'),
    MARKERS_ENABLED
      ? db.from('portal_guide_markers').select('id, line_id, measure, habit_id, threshold, hits, window_days, snoozed_until, active').eq('user_id', userId)
      : Promise.resolve({ data: [] as Marker[] }),
  ])

  const keptByHabit = new Map<string, number>()
  for (const l of logs.data ?? []) keptByHabit.set(l.habit_id, (keptByHabit.get(l.habit_id) ?? 0) + 1)

  // The journey switches are master consent above the rows' own
  // per-entry choices. Missing columns/rows mean the switch predates the
  // member row and reads open; an explicit false closes the whole part.
  const moodChartOpen = member.data?.journey_mood_chart !== false
  const milestonesOpen = member.data?.journey_milestones !== false
  const journalOpen = member.data?.journey_journal !== false
  const patternsOpen = member.data?.journey_patterns !== false
  const readableCheckins = moodChartOpen ? (checkins.data ?? []) : []
  const readableEntries = journalOpen ? (sharedEntries.data ?? []) : []
  const readableHealthItems = (healthItems.data ?? []).filter(
    (i) => milestonesOpen || i.kind !== 'event',
  )

  // Today first, in the member's calendar — every dated line below is
  // read against it, never against "now" as the model imagines it.
  const todayKey = dayKeyIn(timeZone)
  const blocks: string[] = [`TODAY (member's calendar): ${todayKey}`]

  // Member-stated basics — always in context, never hidden from the member.
  const prof = member.data
  if (prof && (prof.display_name || prof.timezone || prof.focus)) {
    const profile = [
      prof.display_name ? `name: ${prof.display_name}` : null,
      prof.timezone ? `timezone: ${prof.timezone}` : null,
      prof.focus ? `here for: ${prof.focus}` : null,
    ]
      .filter(Boolean)
      .join(', ')
    blocks.push(`MEMBER PROFILE (member-stated):\n${profile}`)
  }

  const mems = (memories.data ?? [])
    .filter((m) => patternsOpen || m.kind !== 'pattern')
    .map((m) => `- ${m.text}`)
  if (mems.length) blocks.push(`WHAT THE MEMBER LET YOU REMEMBER:\n${mems.join('\n')}`)

  const checkinLines = readableCheckins.map(
    (c) => `${c.day} (${daysAgoLabel(c.day, todayKey)}): mood ${c.mood ?? '—'}/5, energy ${c.energy ?? '—'}/5${c.day_mode ? `, chose a ${c.day_mode === 'low' ? 'low-battery' : c.day_mode} day` : ''}${c.note ? ` — "${c.note.slice(0, 500)}"` : ''}`,
  )
  if (checkinLines.length) blocks.push(`RECENT CHECK-INS (last ~2 weeks):\n${checkinLines.join('\n')}`)

  const habitLines = (habits.data ?? []).map(
    (h) => `- ${h.name}: kept ${keptByHabit.get(h.id) ?? 0} day(s) in window`,
  )
  if (habitLines.length) blocks.push(`HABITS:\n${habitLines.join('\n')}`)

  const shared = readableEntries.map(
    (e) => `- "${e.body.slice(0, 500)}" (${typeof e.local_day === 'string' && e.local_day ? e.local_day : dayKeyAt(String(e.created_at ?? ''), timeZone)})`,
  )
  if (shared.length) blocks.push(`JOURNAL EXCERPTS THE MEMBER EXPLICITLY SHARED:\n${shared.join('\n')}`)

  const record = readableHealthItems.map(
    (i) =>
      `- ${i.kind}: ${i.title}${i.occurred_on ? ` (${i.occurred_on})` : ''}${i.detail?.note ? ` — ${i.detail.note}` : ''}`,
  )
  if (record.length)
    blocks.push(
      `HEALTH RECORD ITEMS THE MEMBER SHARED (member-entered facts — not clinical reads; she may help organize them, never assert new ones):\n${record.join('\n')}`,
    )

  // Field guide (§7) — only sections the member shared, after the record.
  const sharedSections = new Set(((guideSections.data ?? []) as { section: GuideSection }[]).map((r) => r.section))
  if (sharedSections.size) {
    const gLines = (guideLines.data ?? []) as ContextLine[]
    const met = MARKERS_ENABLED
      ? markersMet(
          (guideMarkers.data ?? []) as Marker[],
          todayKey,
          readableCheckins.map((c) => ({ day: c.day, mood: c.mood, energy: c.energy, day_mode: c.day_mode ?? null })),
          logs.data ?? [],
        )
      : []
    const block = guideContextBlock(sharedSections, gLines, new Set(met.map((m) => m.line_id)))
    if (block) blocks.push(block)
  }

  /* Retrieval: embed the member's message → top-k over the shared
     corpus (chunks + member reads in their language). Falls back to
     the member shelf when the embed route is down or there is no query
     — small, hedged, still citable. Entries are numbered [K1].. so a
     trailing SOURCES line resolves deterministically. */
  const corpusLang = member.data?.locale === 'fr' ? 'fr' : 'en'
  let hits: KnowledgeHit[] = []
  let embedderDown = false
  if (query?.trim()) {
    const emb = await embed(db, userId, query.slice(0, 2000))
    if (emb) {
      const { data } = await db.rpc('match_portal_knowledge', {
        query_embedding: emb.vector,
        match_lang: corpusLang,
        match_count: 3,
      })
      // Only what's actually relevant — "hi" shouldn't pull in three
      // textbook passages the model then feels obliged to use.
      hits = ((data ?? []) as typeof hits).filter((h) => (h.similarity ?? 1) >= KNOWLEDGE_MIN_SIMILARITY)
    } else {
      embedderDown = true
    }
  }
  // Retrieval unavailable — a few member reads stand in, never the whole
  // shelf (that used to blow the prompt budget on the self-hosted rung).
  if (embedderDown) {
    hits = (knowledge.data ?? [])
      .filter((k) => (k as { lang?: string }).lang === corpusLang)
      .slice(0, 3)
      .map((k) => ({ slug: k.slug, title: k.title, body: k.body, kind: 'member', source_label: k.source_label, source_url: k.source_url }))
  }
  const sources: KnowledgeSource[] = knowledgeSources(hits)
  if (hits.length) blocks.push(knowledgeBlock(knowledgeEntries(hits, corpusLang)))

  /* Catalogs carry display titles alongside slugs — the model needs the
     title to write it in prose; slugs alone produced "Working-with-Worry"
     leaking into member-facing text. Tool args still take the slug. */
  const bi = (t: { en?: string; fr?: string } | null) => `"${t?.en ?? ''}" / "${t?.fr ?? ''}"`
  const exRows = (exercises.data ?? []) as { slug: string; title: { en?: string; fr?: string } }[]
  const exCatalog = exRows.map((e) => `${e.slug} (${bi(e.title)})`)
  blocks.push(
    `EXERCISE CATALOG (suggest_exercise takes the slug; in prose name the display title in the member's language, never the slug): ${exCatalog.join(', ') || 'none'}`,
  )

  const pathRows = (paths.data ?? []) as { id: string; slug: string; title: { en?: string; fr?: string } }[]
  const catalog = pathRows.map((p) => `${p.slug} (${bi(p.title)})`)
  const stepCounts = new Map<string, number>()
  for (const s of pathSteps.data ?? []) stepCounts.set(s.path_id, (stepCounts.get(s.path_id) ?? 0) + 1)
  const activePath = (enrollments.data ?? []).map((e) => {
    const path = pathRows.find((p) => p.id === e.path_id)
    return path ? `${path.slug} (${bi(path.title)} — ${(e.done_positions ?? []).length}/${stepCounts.get(e.path_id) ?? '?'} steps done)` : null
  }).filter(Boolean)
  blocks.push(
    `PATH CATALOG (suggest_path takes the slug; in prose name the display title in the member's language, never the slug): ${catalog.join(', ') || 'none'}` +
      (activePath.length ? `\nMEMBER'S ACTIVE PATH: ${activePath.join('; ')}` : ''),
  )

  return { text: blocks.join('\n\n'), sources }
}
