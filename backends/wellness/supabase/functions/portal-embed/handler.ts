/**
 * portal-embed — the consent-scoped indexer. Runs on write.
 * Only 'mira'-scope rows are managed here; 'member'-scope (member's own
 * private search) is a later surface.
 *
 * POST { action: 'index',  source_table, source_id } — verify consent → embed → upsert
 * POST { action: 'revoke', source_table, source_id } — delete mira-scope rows
 * POST { action: 'backfill' }                          — index everything already shared
 *
 * Consent is structural: a row is only indexed if the member's consent
 * marker is present server-side (shared_with_mira_at for journal
 * entries; mira_reads plus a non-empty note for check-ins) and that
 * part's synced journey switch is open. No effective consent → revoke
 * path.
 */
import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { readJsonObjectAtMost, readJsonResponseAtMost } from '../_shared/httpBody.ts'
import { allow, LIMITS, RATE_LIMITED } from '../_shared/rateLimit.ts'
import {
  EMBED_TIMEOUT_MS,
  type Provider,
  providerHeaders,
  providerHttpEndpoint,
  recordTelemetry,
  resolveProviders,
} from '../_shared/providerChain.ts'
import { bedrockCredentials, bedrockEmbed } from '../mira-chat/bedrock.ts'
import { bedrockCanadaError } from '../mira-chat/bedrockConverse.ts'

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!
const SUPABASE_ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!

const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'authorization, x-client-info, apikey, content-type',
}
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'content-type': 'application/json' },
  })

/** Embedding JSON is small structured output; 1 MiB is a transport
    memory/cost ceiling for provider-controlled data, not output policy. */
export const EMBED_MODEL_RESPONSE_LIMIT = 1024 * 1024

const CHUNK = 800
/** Bounded embedding response JSON; callers treat any transport failure as
    one failed rung. */
export async function readEmbeddingResponse(res: Response): Promise<unknown> {
  const read = await readJsonResponseAtMost(res, EMBED_MODEL_RESPONSE_LIMIT)
  if (read.kind !== 'ok') throw new Error(`embed_response_${read.kind}`)
  return read.value
}

const chunkText = (text: string): string[] => {
  const t = text.trim()
  if (!t) return []
  const out: string[] = []
  for (let i = 0; i < t.length; i += CHUNK) out.push(t.slice(i, i + CHUNK))
  return out
}

/** Which embedding column writes and reads target — the
    portal_settings row, data not a deploy. Default stays 768 until the
    founder flips it after the 1024 backfill (docs/wiki/Knowledge.md). */
async function embedDims(db: Db): Promise<768 | 1024> {
  const { data } = await db
    .from('portal_settings')
    .select('value')
    .eq('key', 'embedding_dims')
    .maybeSingle()
  return Number(data?.value) === 1024 ? 1024 : 768
}

/** Embeddings ride the 'mira_embed' chain — the MIRA_EMBED_* env pairs
 *  are retired; the route row is the config. First rung that answers
 *  wins, each attempt logged. Null when no rung answers — callers store
 *  text rows without vectors so a re-run backfills later. Indexing is
 *  always `search_document`; `dims` pins the vector size the caller
 *  writes so a wrong-model rung can't bank the wrong column. */
async function embedText(
  db: Db,
  providers: Provider[],
  text: string,
  dims?: number,
): Promise<{ vector: number[]; model: string } | null> {
  for (const p of providers) {
    const started = Date.now()
    try {
      let vector: number[], inputTokens: number | undefined
      if (p.kind === 'bedrock') {
        const canadaErr = bedrockCanadaError(p)
        if (canadaErr) throw new Error(canadaErr)
        const creds = bedrockCredentials(p, (n) => Deno.env.get(n))
        const out = await bedrockEmbed(
          p,
          creds,
          text,
          'search_document',
          AbortSignal.timeout(EMBED_TIMEOUT_MS),
        )
        vector = out.vector
        inputTokens = out.inputTokens
      } else {
        const endpoint = providerHttpEndpoint(p)
        if (!endpoint) throw new Error('provider_endpoint_invalid')
        const res = await fetch(`${endpoint}/v1/embeddings`, {
          method: 'POST',
          headers: providerHeaders(p),
          redirect: 'error',
          signal: AbortSignal.timeout(EMBED_TIMEOUT_MS),
          body: JSON.stringify({ model: p.model, input: text }),
        })
        if (!res.ok) throw new Error(`embed_http_${res.status}`)
        const v = ((await readEmbeddingResponse(res)) as any)?.data?.[0]?.embedding
        if (!Array.isArray(v)) throw new Error('embed_empty')
        vector = v as number[]
      }
      if (dims != null && vector.length !== dims) throw new Error('embed_dims')
      await recordTelemetry(db, null, {
        route: 'mira_embed',
        provider_id: p.id,
        rung: p.rung,
        latency_ms: Date.now() - started,
        prompt_tokens: inputTokens ?? null,
        outcome: 'ok',
      })
      return { vector, model: p.model }
    } catch (e) {
      const err = e instanceof Error ? e.message : String(e)
      await recordTelemetry(db, null, {
        route: 'mira_embed',
        provider_id: p.id,
        rung: p.rung,
        latency_ms: Date.now() - started,
        outcome: err === 'embed_http_429' ? 'throttled' : 'error',
        detail: { err },
      })
    }
  }
  return null
}

type Db = SupabaseClient

async function revokeSource(db: Db, userId: string, sourceTable: string, sourceId: string) {
  await db
    .from('portal_embeddings')
    .delete()
    .eq('user_id', userId)
    .eq('scope', 'mira')
    .eq('source_table', sourceTable)
    .eq('source_id', sourceId)
}

async function indexSource(
  db: Db,
  userId: string,
  sourceTable: string,
  sourceId: string,
  resolvedProviders?: Awaited<ReturnType<typeof resolveProviders>>,
) {
  // Re-fetch the source row and verify the consent marker ourselves —
  // the client asks; the function decides.
  let text: string | null = null
  const { data: member } = await db
    .from('portal_members')
    .select('journey_mood_chart, journey_journal')
    .eq('user_id', userId)
    .maybeSingle()
  if (sourceTable === 'portal_journal_entries') {
    const { data } = await db
      .from('portal_journal_entries')
      .select('body, shared_with_mira_at')
      .eq('id', sourceId)
      .eq('user_id', userId)
      .maybeSingle()
    text = data?.shared_with_mira_at && member?.journey_journal !== false ? data.body : null
  } else if (sourceTable === 'portal_checkins') {
    const { data } = await db
      .from('portal_checkins')
      .select('note, mira_reads')
      .eq('id', sourceId)
      .eq('user_id', userId)
      .maybeSingle()
    // "Just me", or the mood chart's master switch closed: nothing to
    // index, and anything indexed before goes. The row keeps the
    // member's per-entry choice; the switch is what Mira may use now.
    text = data?.mira_reads && member?.journey_mood_chart !== false ? (data.note ?? null) : null
  }

  if (!text?.trim()) {
    await revokeSource(db, userId, sourceTable, sourceId)
    return { indexed: 0, consented: false }
  }

  // Embed every chunk first. If any call fails, leave the existing
  // index exactly as it was — an outage must not wipe what Mira can
  // already find — and report it so the share can be retried. The
  // column follows the embedding_dims setting: 1024 writes land beside
  // the 768s, never on top of them.
  const chunks = chunkText(text)
  const dims = await embedDims(db)
  const providers = resolvedProviders ?? (await resolveProviders(db, 'mira_embed', false))
  const embedKey = dims === 1024 ? 'embedding_1024' : 'embedding'
  const rows: {
    chunk_index: number
    content: string
    embedding_model: string | null
    [k: string]: unknown
  }[] = []
  for (let i = 0; i < chunks.length; i++) {
    const emb = await embedText(db, providers, chunks[i], dims)
    if (!emb?.vector) {
      return { indexed: 0, consented: true, error: 'embed_unavailable' }
    }
    rows.push({
      chunk_index: i,
      content: chunks[i],
      [embedKey]: JSON.stringify(emb.vector),
      embedding_model: emb.model ?? null,
    })
  }

  // Swap in one transaction that re-checks consent at commit time —
  // an un-share that landed while we were embedding wins.
  const { data: written, error } = await db.rpc('replace_embeddings', {
    uid: userId,
    src_table: sourceTable,
    src_id: sourceId,
    rows,
  })
  if (error) return { indexed: 0, error: 'index_failed' }
  if ((written ?? 0) === 0 && rows.length) {
    return { indexed: 0, consented: false }
  }
  return { indexed: rows.length, consented: true }
}

/** Hard outer transport bound for indexing requests. Legitimate bodies are
    actions, source ids and small batch numbers; this is an edge-memory
    ceiling, not an input policy. */
export const PORTAL_EMBED_REQUEST_LIMIT = 64 * 1024

export async function portalEmbedHandler(
  req: Request,
  makeClient: typeof createClient = createClient,
): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS })
  if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405)

  const body = await readJsonObjectAtMost(req, PORTAL_EMBED_REQUEST_LIMIT)
  if (body === null) return json({ error: 'request_too_large' }, 413)
  const authHeader = req.headers.get('authorization')
  if (!authHeader) return json({ error: 'unauthorized' }, 401)
  const bearer = authHeader.replace(/^Bearer\s+/i, '')
  const action = String(body.action ?? 'index')

  /* Corpus and 1024 backfills are maintenance — service-role only,
     never a member JWT: they walk the shared shelf and every member's
     consented index, burning embedding cycles. The role claim gates,
     then PostgREST re-validates the signature so a forged unsigned JWT
     dies on the probe call. */
  let userId = ''
  if (action === 'corpus' || action === 'backfill_1024') {
    let role = ''
    try {
      role = JSON.parse(atob(bearer.split('.')[1])).role ?? ''
    } catch {
      /* opaque key formats (sb_secret_*) carry no claim */
    }
    if (role !== 'service_role') return json({ error: 'unauthorized' }, 401)
    const probe = makeClient(SUPABASE_URL, bearer, {
      auth: { persistSession: false },
    })
    const { error: probeErr } = await probe
      .from('portal_knowledge')
      .select('slug', { head: true, count: 'exact' })
    if (probeErr) return json({ error: 'unauthorized' }, 401)
  } else {
    // Explicit JWT — the global-headers authorization override breaks
    // GoTrue validation under current supabase-js@2 (verified live).
    const anon = makeClient(SUPABASE_URL, SUPABASE_ANON_KEY)
    const { data: userData } = await anon.auth.getUser(bearer)
    if (!userData.user) return json({ error: 'unauthorized' }, 401)
    userId = userData.user.id
  }

  const db = makeClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY)

  // Embedding actions fail closed when the whole provider chain is off.
  // Revoke is not a model call and stays available.
  const providers = action === 'revoke' ? [] : await resolveProviders(db, 'mira_embed', false)
  if (action !== 'revoke' && providers.length === 0) {
    return json({ error: 'cloud_off' }, 503)
  }

  try {
    if (action === 'revoke') {
      await revokeSource(db, userId, String(body.source_table), String(body.source_id))
      return json({ revoked: true })
    }

    /* Embedding a member's words costs per use: invite-only, as all of
       the cloud AI is (ADR-0011). Revoking stays open to everyone, and
       the staff actions below check staff. Without access nothing is
       indexed, and Mira (also invite-only) has nothing to read. */
    if (action === 'backfill' || action === 'index') {
      const { data: ai, error: aiErr } = await db.rpc('mira_ai_access', {
        uid: userId,
      })
      if (aiErr || ai !== true) return json({ skipped: 'mira_invite_only' })
    }

    if (action === 'index' && !(await allow(db, userId, LIMITS.embedIndex))) {
      return json(RATE_LIMITED, 429)
    }

    if (action === 'backfill') {
      // Re-embeds everything consented — expensive; a few per hour is plenty.
      if (!(await allow(db, userId, LIMITS.backfill))) {
        return json(RATE_LIMITED, 429)
      }
      // Index everything already consented: check-ins with notes +
      // journal entries shared via shared_with_mira_at.
      const [checkins, entries] = await Promise.all([
        db
          .from('portal_checkins')
          .select('id')
          .eq('user_id', userId)
          .eq('mira_reads', true)
          .not('note', 'is', null),
        db
          .from('portal_journal_entries')
          .select('id')
          .eq('user_id', userId)
          .not('shared_with_mira_at', 'is', null),
      ])
      let indexed = 0
      for (const c of checkins.data ?? []) {
        indexed += (await indexSource(db, userId, 'portal_checkins', c.id, providers)).indexed
      }
      for (const e of entries.data ?? []) {
        indexed += (await indexSource(db, userId, 'portal_journal_entries', e.id, providers))
          .indexed
      }
      return json({ backfilled: indexed })
    }

    /* The review desk keeps Mira's index current: published topics and
       edited passages arrive with no embedding. Staff only, small batches. */
    if (action === 'knowledge_index') {
      const { data: me } = await db
        .from('portal_members')
        .select('is_staff')
        .eq('user_id', userId)
        .maybeSingle()
      if (!me?.is_staff) return json({ error: 'forbidden' }, 403)
      if (!(await allow(db, userId, LIMITS.knowledgeIndex))) {
        return json(RATE_LIMITED, 429)
      }
      const dims = await embedDims(db)
      const embedKey = dims === 1024 ? 'embedding_1024' : 'embedding'
      const { data: rows, error: selErr } = await db
        .from('portal_knowledge')
        .select('id, title, body')
        .eq('status', 'active')
        .is(embedKey, null)
        .limit(10)
      if (selErr) return json({ error: 'embed_failed' }, 500)
      let embedded = 0,
        failed = 0
      for (const r of rows ?? []) {
        const emb = await embedText(db, providers, `${r.title}\n\n${r.body}`, dims)
        if (!emb) {
          failed++
          continue
        }
        const { error } = await db
          .from('portal_knowledge')
          .update({ [embedKey]: emb.vector, embedding_model: emb.model })
          .eq('id', r.id)
        if (error) failed++
        else embedded++
      }
      return json({ embedded, failed })
    }

    /* Corpus embeddings — portal_knowledge chunks aren't user-owned,
       so they live outside portal_embeddings' RLS shape: the vector
       rides on the knowledge row itself. Call repeatedly until
       remaining hits 0; each call embeds a bounded batch. The column
       follows embedding_dims, same as member rows. */
    if (action === 'corpus') {
      const batch = Math.min(50, Math.max(1, Number(body.batch) || 40))
      const dims = await embedDims(db)
      const embedKey = dims === 1024 ? 'embedding_1024' : 'embedding'
      const { data: rows, error: selErr } = await db
        .from('portal_knowledge')
        .select('id, title, body')
        .eq('status', 'active')
        .is(embedKey, null)
        .limit(batch)
      if (selErr) return json({ error: selErr.message }, 500)
      let done = 0,
        failed = 0
      for (const r of rows ?? []) {
        const emb = await embedText(db, providers, `${r.title}\n\n${r.body}`, dims)
        if (!emb) {
          failed++
          continue
        }
        const { error } = await db
          .from('portal_knowledge')
          .update({ [embedKey]: emb.vector, embedding_model: emb.model })
          .eq('id', r.id)
        if (error) failed++
        else done++
      }
      const { count } = await db
        .from('portal_knowledge')
        .select('id', { count: 'exact', head: true })
        .is(embedKey, null)
      return json({ embedded: done, failed, remaining: count ?? 0 })
    }

    /* The 1024 backfill — service-role like 'corpus', explicit column:
       it writes embedding_1024 whether or not embedding_dims has moved,
       because the runbook backfills BEFORE the switch. Resumable —
       call until remaining 0; only NULL targets get embedded. Covers
       the corpus and the members' shared rows alike. */
    if (action === 'backfill_1024') {
      const batch = Math.min(50, Math.max(1, Number(body.batch) || 40))
      let done = 0,
        failed = 0
      const [knowRows, memberRows] = await Promise.all([
        db
          .from('portal_knowledge')
          .select('id, title, body')
          .eq('status', 'active')
          .is('embedding_1024', null)
          .not('embedding', 'is', null)
          .limit(batch),
        db
          .from('portal_embeddings')
          .select('id, content')
          .is('embedding_1024', null)
          .not('embedding', 'is', null)
          .limit(batch),
      ])
      for (const r of knowRows.data ?? []) {
        const emb = await embedText(db, providers, `${r.title}\n\n${r.body}`, 1024)
        if (!emb) {
          failed++
          continue
        }
        const { error } = await db
          .from('portal_knowledge')
          .update({ embedding_1024: emb.vector, embedding_model: emb.model })
          .eq('id', r.id)
        if (error) failed++
        else done++
      }
      for (const r of memberRows.data ?? []) {
        const emb = await embedText(db, providers, String(r.content), 1024)
        if (!emb) {
          failed++
          continue
        }
        const { error } = await db
          .from('portal_embeddings')
          .update({ embedding_1024: emb.vector, embedding_model: emb.model })
          .eq('id', r.id)
        if (error) failed++
        else done++
      }
      const [kRest, mRest] = await Promise.all([
        db
          .from('portal_knowledge')
          .select('id', { count: 'exact', head: true })
          .is('embedding_1024', null)
          .not('embedding', 'is', null),
        db
          .from('portal_embeddings')
          .select('id', {
            count: 'exact',
            head: true,
          })
          .is('embedding_1024', null)
          .not('embedding', 'is', null),
      ])
      return json({
        embedded: done,
        failed,
        remaining: (kRest.count ?? 0) + (mRest.count ?? 0),
      })
    }

    const result = await indexSource(
      db,
      userId,
      String(body.source_table),
      String(body.source_id),
      providers,
    )
    return json(result)
  } catch (e) {
    return json({ error: 'embed_failed', message: String(e) }, 500)
  }
}
