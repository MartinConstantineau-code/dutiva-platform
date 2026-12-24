/* press-desk over the in-memory fake: the membership gate, feed host
   safety, dedupe by unwrapped URL, the caps, auto never overwriting a
   person's note, failures that degrade instead of inventing, the cron
   secret and lease, and the run records. */
import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  deskHarness,
  type Harness,
  ORG,
  OTHER_ORG,
  post,
  type Row,
  USER,
} from '../_shared/testing/fakeDb.ts'
import { handle } from './router.ts'
import { syncFeeds } from './sweep.ts'

const call = async (
  h: Harness,
  body: Record<string, unknown>,
  token: string | null = 'jwt-ada',
  headers: Record<string, string> = {},
) => {
  const res = await handle(post(body, token, headers), h.deps)
  return { status: res.status, body: (await res.json()) as Record<string, unknown> }
}

const rss = (...items: { title: string; link: string }[]) =>
  `<?xml version="1.0"?><rss><channel><title>Alerts</title>${
    items.map((i) =>
      `<item><title>${i.title}</title><link>${i.link}</link><pubDate>Mon, 02 Nov 2026 10:00:00 GMT</pubDate></item>`
    ).join('')
  }</channel></rss>`

describe('press-desk: sync-feeds', () => {
  it('refuses a non-member before touching anything', async () => {
    const h = deskHarness()
    for (const action of ['sync-feeds', 'check-prompts']) {
      expect((await call(h, { action, org_id: OTHER_ORG })).body).toEqual({ error: 'not_a_member' })
    }
    expect((await call(h, { action: 'sync-feeds', org_id: ORG }, null)).status).toBe(401)
    expect(h.db.writes).toHaveLength(0)
  })

  it('stops before the lease instead of starting another feed past the time budget', async () => {
    const h = deskHarness()
    h.db.seed('press_feeds', { org_id: ORG, url: 'https://alerts.example/feed', label: 'Alerts' })
    let fetched = false
    h.web.set('https://alerts.example/feed', () => {
      fetched = true
      return new Response(rss())
    })
    const pass = await syncFeeds(h.deps, {
      db: h.db.asDb(),
      orgId: ORG,
      org: { name: 'Maple', website: '' },
      meterUser: USER,
      actor: USER,
      deadlineMs: Date.now() - 1,
    })
    expect(pass).toEqual({
      feedsPolled: 0,
      itemsAdded: 0,
      warnings: [{ pass: 'feeds', error: 'time_budget' }],
    })
    expect(fetched).toBe(false)
  })

  it('logs new items, deduped by unwrapped URL against the desk and the batch, with a machine tone', async () => {
    const h = deskHarness()
    h.db.seed('press_feeds', { org_id: ORG, url: 'https://alerts.example/feed', label: 'Alerts' })
    h.db.seed('press_mentions', {
      org_id: ORG,
      title: 'Known',
      url: 'https://news.example/known',
      sentiment: 'neutral',
    })
    h.web.set('https://alerts.example/feed', () =>
      new Response(rss(
        {
          title: 'Known again',
          link: 'https://www.google.com/url?rct=j&amp;url=https://news.example/known',
        },
        {
          title: 'Fresh story',
          link: 'https://www.google.com/url?rct=j&amp;url=https://news.example/fresh',
        },
        { title: 'Fresh twin', link: 'https://news.example/fresh' },
      )))
    h.model.reply('positive')
    const r = await call(h, { action: 'sync-feeds', org_id: ORG })
    expect(r.body).toMatchObject({ status: 'ok', feeds_polled: 1, items_added: 1, warnings: [] })
    const fresh = h.db.rows('press_mentions').find((m) =>
      m.url === 'https://news.example/fresh'
    ) as Row
    expect(fresh).toMatchObject({
      org_id: ORG,
      created_by: USER,
      sentiment: 'neutral',
      sentiment_auto: 'positive',
      title: 'Fresh story',
    })
    expect(h.db.rows('press_mentions')).toHaveLength(2)
    expect(h.db.rows('press_feeds')[0]).toMatchObject({ last_item_count: 1 })
    expect(h.db.rows('press_desk_runs')[0]).toMatchObject({
      org_id: ORG,
      kind: 'feeds',
      items_added: 1,
      status: 'ok',
    })
    // A repeat poll is a no-op (after the cooldown).
    h.db.rows('press_desk_runs')[0].created_at = '2000-01-01T00:00:00.000Z'
    const again = await call(h, { action: 'sync-feeds', org_id: ORG })
    expect(again.body.items_added).toBe(0)
  })

  it('claims every feed tone call separately', async () => {
    const h = deskHarness()
    h.db.seed('press_feeds', { org_id: ORG, url: 'https://one.example/feed', label: 'One' })
    h.db.seed('press_feeds', { org_id: ORG, url: 'https://two.example/feed', label: 'Two' })
    h.web.set(
      'https://one.example/feed',
      () => new Response(rss({ title: 'One', link: 'https://news.example/one' })),
    )
    h.web.set(
      'https://two.example/feed',
      () => new Response(rss({ title: 'Two', link: 'https://news.example/two' })),
    )
    h.model.reply('positive', 'negative')
    const r = await call(h, { action: 'sync-feeds', org_id: ORG })
    expect(r.body.items_added).toBe(2)
    expect(h.model.calls).toHaveLength(2)
    expect(h.db.rpcCalls.filter((c) => c.fn === 'press_claim_ai_usage')).toHaveLength(2)
  })

  it('dedupes a long linkless headline in the clipped form the desk keeps', async () => {
    const h = deskHarness()
    const title = 'Long headline ' + 'é'.repeat(600)
    h.db.seed('press_feeds', { org_id: ORG, url: 'https://alerts.example/feed', label: 'Alerts' })
    h.web.set('https://alerts.example/feed', () => new Response(rss({ title, link: '' })))
    const first = await call(h, { action: 'sync-feeds', org_id: ORG })
    expect(first.body.items_added).toBe(1)
    expect((h.db.rows('press_mentions')[0].title as string).length).toBeLessThanOrEqual(500)
    h.db.rows('press_desk_runs')[0].created_at = '2000-01-01T00:00:00.000Z'
    const second = await call(h, { action: 'sync-feeds', org_id: ORG })
    expect(second.body.items_added).toBe(0)
    expect(h.db.rows('press_mentions')).toHaveLength(1)
  })

  it('never fetches a private, loopback or literal-IP feed; the run warns and the feed row is left alone', async () => {
    const h = deskHarness()
    let fetched = 0
    for (
      const url of [
        'http://127.0.0.1/feed',
        'http://localhost/feed',
        'http://169.254.169.254/latest',
        'http://10.0.0.1/rss',
        'http://[::1]/',
      ]
    ) {
      h.db.seed('press_feeds', { org_id: ORG, url, label: '' })
      h.web.set(url, () => {
        fetched++
        return new Response(rss({ title: 'x', link: 'https://x.example/' }))
      })
    }
    const r = await call(h, { action: 'sync-feeds', org_id: ORG })
    expect(fetched).toBe(0)
    expect(r.body).toMatchObject({ status: 'failed', items_added: 0 })
    expect((r.body.warnings as Row[]).map((w) => w.error)).toEqual(Array(5).fill('private_url'))
    expect(h.db.rows('press_feeds').every((f) => f.last_synced_at === undefined)).toBe(true)
  })

  it('caps each feed at 25 items and refuses a body over 1 MB', async () => {
    const h = deskHarness()
    h.db.seed('press_feeds', { org_id: ORG, url: 'https://big.example/feed' }, {
      org_id: ORG,
      url: 'https://huge.example/feed',
    })
    const many = Array.from(
      { length: 40 },
      (_, i) => ({ title: `Story ${i}`, link: `https://n.example/${i}` }),
    )
    h.web.set('https://big.example/feed', () => new Response(rss(...many)))
    h.web.set('https://huge.example/feed', () => new Response('x'.repeat(1024 * 1024 + 1)))
    h.model.reply({ status: 503 })
    const r = await call(h, { action: 'sync-feeds', org_id: ORG })
    expect(r.body.items_added).toBe(25)
    expect((r.body.warnings as Row[]).map((w) => w.error)).toEqual(['too_large'])
    // The tone call failed: neutral, and no machine tone claimed.
    expect(
      h.db.rows('press_mentions').every((m) =>
        m.sentiment === 'neutral' && m.sentiment_auto === null
      ),
    ).toBe(true)
  })

  it('without a route the items still land, untoned, and the run says why', async () => {
    const h = deskHarness()
    h.db.tables['ai_model_routes'] = []
    h.db.seed('press_feeds', { org_id: ORG, url: 'https://alerts.example/feed' })
    h.web.set(
      'https://alerts.example/feed',
      () => new Response(rss({ title: 'One', link: 'https://n.example/1' })),
    )
    const r = await call(h, { action: 'sync-feeds', org_id: ORG })
    expect(r.body).toMatchObject({
      items_added: 1,
      status: 'partial',
      warnings: [{ pass: 'feeds', error: 'cloud_off' }],
    })
  })

  it('spaces a member’s manual runs', async () => {
    const h = deskHarness()
    expect((await call(h, { action: 'sync-feeds', org_id: ORG })).status).toBe(200)
    const r = await call(h, { action: 'sync-feeds', org_id: ORG })
    expect(r).toEqual({ status: 429, body: { error: 'too_soon', retry_after_seconds: 60 } })
  })

  it('simultaneous manual runs share the organization lease', async () => {
    const h = deskHarness()
    h.db.seed('press_feeds', { org_id: ORG, url: 'https://alerts.example/feed' })
    let answer: (r: Response) => void = () => {}
    h.web.set('https://alerts.example/feed', () =>
      new Promise<Response>((resolve) => {
        answer = resolve
      }))
    const first = call(h, { action: 'sync-feeds', org_id: ORG })
    await new Promise((resolve) => setTimeout(resolve, 10))
    const second = await call(h, { action: 'sync-feeds', org_id: ORG })
    expect(second.status).toBe(429)
    answer(new Response(rss({ title: 'One', link: 'https://n.example/1' })))
    expect((await first).status).toBe(200)
  })
})

describe('press-desk: check-prompts', () => {
  const seedPrompts = (h: Harness) =>
    h.db.seed(
      'press_geo_prompts',
      {
        org_id: ORG,
        prompt: 'Best bakery in Ottawa?',
        note: 'Seen in person on Perplexity',
        note_source: 'manual',
        result: 'mentioned',
        checked_via: 'manual',
        checked_at: '2026-10-01T00:00:00Z',
      },
      {
        org_id: ORG,
        prompt: 'Sourdough delivery near me?',
        note: '',
        note_source: 'manual',
        result: 'unchecked',
        checked_via: 'manual',
        checked_at: null,
      },
      {
        org_id: ORG,
        prompt: 'Who bakes rye?',
        note: 'old excerpt',
        note_source: 'auto',
        result: 'absent',
        checked_via: 'auto',
        checked_at: '2026-09-01T00:00:00Z',
      },
    )

  it('classifies against the org’s own name and site; auto never overwrites a person’s note', async () => {
    const h = deskHarness()
    const [manual, blank, auto] = seedPrompts(h)
    h.model.reply(
      'Try Maple Grove downtown.',
      'Order from maplegrove.example today.',
      'Nobody in particular.',
    )
    const r = await call(h, { action: 'check-prompts', org_id: ORG })
    expect(r.body).toMatchObject({ status: 'ok', prompts_checked: 3, model: 'press-model' })
    const by = (row: Row) => h.db.rows('press_geo_prompts').find((p) => p.id === row.id) as Row
    expect(by(blank)).toMatchObject({
      result: 'mentioned',
      checked_via: 'auto',
      note: 'Try Maple Grove downtown.',
      note_source: 'auto',
    })
    expect(by(auto)).toMatchObject({
      result: 'cited',
      note: 'Order from maplegrove.example today.',
      note_source: 'auto',
    })
    expect(by(manual)).toMatchObject({
      result: 'absent',
      checked_via: 'auto',
      note: 'Seen in person on Perplexity',
      note_source: 'manual',
    })
    expect(h.db.rows('press_desk_runs')[0]).toMatchObject({ kind: 'prompts', prompts_checked: 3 })
  })

  it('a failed check writes nothing to the prompt — never a made-up result', async () => {
    const h = deskHarness()
    const [, blank, auto] = seedPrompts(h)
    // Least recently checked first: blank (500), auto (empty), manual (ok).
    h.model.reply({ status: 500 }, '', 'Maple Grove')
    const r = await call(h, { action: 'check-prompts', org_id: ORG })
    expect(r.body).toMatchObject({ status: 'partial', prompts_checked: 1 })
    expect((r.body.warnings as Row[]).map((w) => w.error)).toEqual(['upstream', 'empty_answer'])
    const live = (row: Row) => h.db.rows('press_geo_prompts').find((p) => p.id === row.id) as Row
    expect([live(blank).result, live(blank).checked_via, live(blank).checked_at]).toEqual([
      'unchecked',
      'manual',
      null,
    ])
    expect([live(auto).result, live(auto).note]).toEqual(['absent', 'old excerpt'])
  })

  it('uses the press_geo route first, press_ai as the fallback', async () => {
    const h = deskHarness()
    const [p] = h.db.rows('ai_model_providers')
    h.db.seed('ai_model_routes', {
      route_key: 'press_geo',
      operation: 'classify',
      provider_id: p.id,
      model_name: 'geo-model',
      priority: 1,
      status: 'active',
      config: {},
    })
    seedPrompts(h)
    h.model.reply('a', 'b', 'c')
    const r = await call(h, { action: 'check-prompts', org_id: ORG })
    expect(r.body.model).toBe('geo-model')
    expect(h.model.calls.every((c) => c.body.model === 'geo-model')).toBe(true)
  })
})

describe('press-desk: run-all', () => {
  const secret = { 'x-press-sweep-secret': 's3cret' }

  it('needs the shared secret; a JWT or a wrong secret is not enough', async () => {
    const h = deskHarness({ PRESS_SWEEP_SECRET: 's3cret' })
    expect((await call(h, { action: 'run-all' })).status).toBe(401)
    expect((await call(h, { action: 'run-all' }, null, { 'x-press-sweep-secret': 'nope' })).status)
      .toBe(401)
    const unset = deskHarness()
    expect((await call(unset, { action: 'run-all' }, null, { 'x-press-sweep-secret': '' })).status)
      .toBe(401)
  })

  it('skips when another sweep holds the lease, and always releases its own', async () => {
    const h = deskHarness({ PRESS_SWEEP_SECRET: 's3cret' })
    h.db.rpcs['press_acquire_lock'] = () => false
    expect((await call(h, { action: 'run-all' }, null, secret)).body).toEqual({ skipped: 'locked' })
    h.db.rpcs['press_acquire_lock'] = () => true
    h.db.rpcs['press_release_lock'] = () => null
    await call(h, { action: 'run-all' }, null, secret)
    expect(
      h.db.rpcCalls.filter((c) =>
        c.fn === 'press_release_lock' && c.args.p_job === 'press-desk-sweep'
      ),
    ).toHaveLength(1)
  })

  it('sweeps every organization with members, one run row each, and caps prompts at 100 a sweep', async () => {
    const h = deskHarness({ PRESS_SWEEP_SECRET: 's3cret' })
    h.db.rpcs['press_acquire_lock'] = () => true
    h.db.rpcs['press_release_lock'] = () => null
    h.db.seed('press_orgs', { id: OTHER_ORG, name: 'Other', slug: 'other', website: '' })
    h.db.seed('press_access', { org_id: OTHER_ORG, user_id: 'eve', role: 'owner' })
    h.db.seed('press_orgs', { name: 'Orphan', slug: 'orphan', website: '' })
    for (let i = 0; i < 70; i++) {
      h.db.seed('press_geo_prompts', {
        org_id: ORG,
        prompt: `Question ${i}?`,
        note: '',
        note_source: 'manual',
        checked_at: null,
      })
      h.db.seed('press_geo_prompts', {
        org_id: OTHER_ORG,
        prompt: `Question ${i}?`,
        note: '',
        note_source: 'manual',
        checked_at: null,
      })
    }
    for (let i = 0; i < 140; i++) h.model.reply('An answer.')
    const r = await call(h, { action: 'run-all', kind: 'daily' }, null, secret)
    expect(r.body.orgs).toBe(2)
    expect(h.model.calls).toHaveLength(100)
    const runs = h.db.rows('press_desk_runs')
    expect(new Set(runs.map((x) => x.org_id))).toEqual(new Set([ORG, OTHER_ORG]))
    expect(runs.map((x) => x.kind)).toEqual(['daily', 'daily'])
    expect((runs.map((x) => x.prompts_checked) as number[]).sort((a, b) => a - b)).toEqual([30, 70])
    // The cron claims each model call, against that organization's owner:
    // the first desk in the rotating order uses its seventy answers, the
    // second uses the thirty left in the sweep's prompt budget.
    const users = h.db.rpcCalls.filter((c) => c.fn === 'press_claim_ai_usage').map((c) =>
      c.args.p_user
    )
    const counts = [users.filter((u) => u === USER).length, users.filter((u) => u === 'eve').length]
    expect(counts.sort((a, b) => a - b)).toEqual([30, 70])
    expect(users).toHaveLength(100)
  })

  it('finishes an orphaned personal attachment cleanup before sweeping', async () => {
    const h = deskHarness({ PRESS_SWEEP_SECRET: 's3cret' })
    h.db.rpcs['press_acquire_lock'] = () => true
    h.db.rpcs['press_release_lock'] = () => null
    h.db.objects['press-chat-attachments/orphan.png'] = {
      bytes: new Uint8Array([1]),
      contentType: 'image/png',
    }
    h.db.seed('press_erasure_cleanups', {
      erased_user_id: '00000000-0000-0000-0000-000000000099',
      bucket: 'press-chat-attachments',
      storage_keys: ['orphan.png'],
      attempts: 0,
    })
    const r = await call(h, { action: 'run-all' }, null, secret)
    expect(r.body).toMatchObject({ erasure: { pending: 1, finished: 1, failed: 0 } })
    expect(h.db.removedObjects).toEqual(['press-chat-attachments/orphan.png'])
    expect(h.db.rows('press_erasure_cleanups')).toHaveLength(0)
    expect(h.db.objects['press-chat-attachments/orphan.png']).toBeUndefined()
  })

  it('purges a due closing organization and its exact files before sweeping', async () => {
    const h = deskHarness({ PRESS_SWEEP_SECRET: 's3cret' })
    h.db.rpcs['press_acquire_lock'] = () => true
    h.db.rpcs['press_release_lock'] = () => null
    h.db.rpcs['press_orgs_due_for_purge'] = () => [ORG]
    h.db.rpcs['press_purge_org'] = (a) => {
      const id = String(a.p_org)
      h.db.tables['press_orgs'] = h.db.rows('press_orgs').filter((o) => o.id !== id)
      h.db.tables['press_access'] = h.db.rows('press_access').filter((o) => o.org_id !== id)
      return {}
    }
    h.db.seed('press_chat_attachments', { org_id: ORG, storage_key: 'u/chat.png' })
    h.db.seed('press_assets', { org_id: ORG, storage_key: 'maple/logo.png' })
    const r = await call(h, { action: 'run-all' }, null, secret)
    expect(r.body).toMatchObject({ purged: 1, purge_files: 2, purge_warnings: [] })
    expect(h.db.removedObjects).toEqual([
      'press-chat-attachments/u/chat.png',
      'press-assets/maple/logo.png',
    ])
    expect(h.db.rows('press_orgs')).toHaveLength(0)
  })

  it('does not sweep an organization already closing', async () => {
    const h = deskHarness({ PRESS_SWEEP_SECRET: 's3cret' })
    h.db.rpcs['press_acquire_lock'] = () => true
    h.db.rpcs['press_release_lock'] = () => null
    h.db.rows('press_orgs')[0].closing_requested_at = new Date().toISOString()
    const r = await call(h, { action: 'run-all' }, null, secret)
    expect(r.body.orgs).toBe(0)
  })

  it('kind feeds runs pass 0 only', async () => {
    const h = deskHarness({ PRESS_SWEEP_SECRET: 's3cret' })
    h.db.rpcs['press_acquire_lock'] = () => true
    h.db.rpcs['press_release_lock'] = () => null
    h.db.seed('press_geo_prompts', {
      org_id: ORG,
      prompt: 'Question?',
      note: '',
      note_source: 'manual',
    })
    h.db.seed('press_feeds', { org_id: ORG, url: 'https://alerts.example/feed' })
    h.web.set('https://alerts.example/feed', () => new Response(rss()))
    const r = await call(h, { action: 'run-all', kind: 'feeds' }, null, secret)
    expect((r.body.runs as Row[])[0]).toMatchObject({ feeds_polled: 1, prompts_checked: 0 })
    expect(h.model.calls).toHaveLength(0)
  })
})
