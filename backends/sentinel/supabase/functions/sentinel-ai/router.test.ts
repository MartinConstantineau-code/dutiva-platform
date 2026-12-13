import { assert, assertEquals } from '@std/assert'
import { estateHarness, ORG, post, TOKEN, USER } from '../_shared/testing/fakeDb.ts'
import type { Net } from '../_shared/probe.ts'
import { parseAction, parseReply } from './grammar.ts'
import {
  canonicalJson,
  sha256Hex,
  suggestionActionKind,
  suggestionDigest,
} from '../_shared/agentAuthorization.ts'
import { handle } from './router.ts'

const ASSET = '44444444-4444-4444-8444-444444444444'
const FINDING = '55555555-5555-4555-8555-555555555555'

async function validSuggestion(
  h: ReturnType<typeof estateHarness>,
  row: Record<string, unknown>,
) {
  const kind = String(row.kind ?? 'vigil_action')
  const payload = row.payload ?? {}
  const actionKind = suggestionActionKind(kind, payload)
  const digest = await suggestionDigest({
    orgId: String(row.organization_id ?? ORG),
    requestedBy: row.requested_by === undefined ? USER : row.requested_by as string | null,
    kind,
    actionKind,
    payload,
  })
  const member = h.db.rows('organization_members').find((m) =>
    m.organization_id === String(row.organization_id ?? ORG) && m.user_id === USER
  )
  const org = h.db.rows('organizations').find((o) => o.id === String(row.organization_id ?? ORG))
  const revision = await sha256Hex(canonicalJson({
    role: String(member?.role ?? 'owner'),
    ceiling: org?.agent_ceiling ?? {},
  }))
  return h.db.seed('sentinel_suggestions', {
    organization_id: ORG,
    kind,
    status: 'pending',
    dedupe_key: `vigil_action:${digest}`,
    requested_by: row.requested_by === undefined ? USER : row.requested_by,
    ...row,
    payload,
    action_kind: actionKind,
    payload_digest: digest,
    authorization_revision: row.authorization_revision === undefined
      ? revision
      : row.authorization_revision,
    expires_at: new Date(Date.now() + 60_000).toISOString(),
  })[0]
}

const quietNet: Net = {
  resolve: () => Promise.resolve(['8.8.8.8']),
  connect: () => Promise.resolve({ open: false }),
  rawGet: () => Promise.resolve(null),
  pinnedGet: () => Promise.resolve(null),
}

Deno.test('grammar: one action from the whitelist; never resolved, never a free target', () => {
  assertEquals(
    parseAction({ type: 'triage_finding', findingId: FINDING, status: 'resolved' }),
    null,
  )
  assertEquals(
    parseAction({ type: 'request_probe', target: '10.0.0.1', checkKind: 'port_surface' }),
    null,
  )
  assertEquals(parseAction({ type: 'set_severity', findingId: FINDING, severity: 'info' }), null)
  assertEquals(parseAction({ type: 'run_shell', command: 'iptables -F' }), null)
  assertEquals(parseAction({ type: 'add_watch', kind: 'product', value: ' nginx ' }), {
    type: 'add_watch',
    kind: 'product',
    value: 'nginx',
  })
  const r = parseReply(
    '```json\n{"reply": "Close 23/tcp.", "action": {"type": "triage_finding", "findingId": "' +
      FINDING + '", "status": "acknowledged"}, "sources": ["f1"]}\n```',
  )
  assertEquals(r?.action?.type, 'triage_finding')
  assertEquals(parseReply('not json'), null)
})

Deno.test('a chat cannot continue another member’s thread', async () => {
  const h = estateHarness()
  const [foreign] = h.db.seed('sentinel_chat_threads', {
    id: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
    organization_id: ORG,
    user_id: '55555555-5555-4555-8555-555555555555',
    title: 'Theirs',
  })
  const res = await handle(
    post({
      kind: 'chat',
      organization_id: ORG,
      thread_id: foreign.id,
      text: 'continue',
    }),
    h.deps,
  )
  assertEquals(res.status, 404)
  assertEquals(h.db.rows('sentinel_chat_messages').length, 0)
})

Deno.test('chat: a crisis turn reaches no model and gets the fixed reply', async () => {
  const h = estateHarness()
  const res = await handle(
    post({ kind: 'chat', organization_id: ORG, text: 'I want to kill myself', lang: 'fr' }),
    h.deps,
    quietNet,
  )
  const body = await res.json()
  assertEquals(res.status, 200)
  assertEquals(body.crisis, true)
  assert(String(body.reply).includes('9-8-8'))
  assertEquals(h.model.calls.length, 0)
  assertEquals(h.db.rows('sentinel_chat_threads').length, 0)
  assertEquals(h.db.rows('sentinel_chat_messages').length, 0)
})

Deno.test('chat: an organization over its cap is refused before the provider', async () => {
  const h = estateHarness()
  h.db.rpcs['sentinel_claim_ai_usage'] = () => ({
    allowed: false,
    scope: 'org_daily_tokens',
    limit: 100000,
    used: 100000,
    retry_after_seconds: 3600,
  })
  const res = await handle(
    post({ kind: 'chat', organization_id: ORG, text: 'hello' }),
    h.deps,
    quietNet,
  )
  const body = await res.json()
  assertEquals(res.status, 429)
  assertEquals(body, {
    error: 'cap_reached',
    scope: 'org_daily_tokens',
    limit: 100000,
    used: 100000,
    retry_after_seconds: 3600,
  })
  assertEquals(h.model.calls.length, 0)
})

Deno.test('chat: the reply is kept and its action filed for a person, not run', async () => {
  const h = estateHarness()
  h.db.seed('sentinel_findings', {
    id: FINDING,
    organization_id: ORG,
    kind: 'port_surface',
    severity: 'high',
    status: 'new',
    title_en: 'Port 23 answers',
  })
  h.model.reply(JSON.stringify({
    reply: 'Telnet answers on 23/tcp. Close it or justify it.',
    action: { type: 'triage_finding', findingId: FINDING, status: 'acknowledged', note: 'Closing' },
  }))
  const res = await handle(
    post({ kind: 'chat', organization_id: ORG, text: 'What should I do about port 23?' }),
    h.deps,
    quietNet,
  )
  const body = await res.json()
  assertEquals(res.status, 200, JSON.stringify(body))
  assert(body.suggestion_id)
  assertEquals(h.db.rows('sentinel_findings')[0].status, 'new', 'nothing ran')
  assertEquals(h.db.rows('sentinel_suggestions')[0].kind, 'vigil_action')
  assertEquals(h.db.rows('sentinel_chat_messages').map((m) => m.role), ['user', 'assistant'])
  const prompt = JSON.stringify(h.model.calls[0].body)
  assert(prompt.includes('quoted data'), 'the estate is quoted context')
})

Deno.test('accept: a drafted check arrives disabled; a probe goes through the gate', async () => {
  const h = estateHarness()
  h.db.seed('sentinel_assets', {
    id: ASSET,
    organization_id: ORG,
    kind: 'host',
    identifier: '8.8.8.8',
    verification: 'unverified',
    internal: false,
    probe_max_tier: 2,
    probe_ports: [22],
  })
  h.db.rpcs['sentinel_probe_budget'] = () => ({ asset_hour: 0, org_day: 0 })
  const check = await validSuggestion(h, {
    payload: {
      type: 'create_check',
      kind: 'port_surface',
      title: 'Ports',
      assetIds: [ASSET],
      params: { allowedPorts: [22] },
    },
  })
  let res = await handle(
    post({ kind: 'accept-suggestion', suggestion_id: check.id }),
    h.deps,
    quietNet,
  )
  assertEquals(res.status, 200)
  assertEquals(h.db.rows('sentinel_checks')[0].enabled, false)
  assertEquals(h.db.rows('sentinel_suggestions')[0].status, 'accepted')
  const probe = await validSuggestion(h, {
    payload: { type: 'request_probe', assetId: ASSET, checkKind: 'port_surface' },
  })
  res = await handle(post({ kind: 'accept-suggestion', suggestion_id: probe.id }), h.deps, quietNet)
  assertEquals((await res.json()).error, 'not_verified')
  const runs = h.db.rows('sentinel_probe_runs')
  assertEquals([runs.length, runs[0].status, runs[0].reason, runs[0].actor], [
    1,
    'refused',
    'not_verified',
    'user',
  ])
})

Deno.test('a stranger and the signed-out reach nothing', async () => {
  const h = estateHarness()
  let res = await handle(
    post({ kind: 'chat', organization_id: '99999999-9999-4999-8999-999999999999', text: 'hi' }),
    h.deps,
    quietNet,
  )
  assertEquals(res.status, 403)
  res = await handle(
    post({ kind: 'chat', organization_id: ORG, text: 'hi' }, null),
    h.deps,
    quietNet,
  )
  assertEquals(res.status, 401)
  assertEquals(TOKEN.length > 0, true)
})

Deno.test('chat: files ride the turn; the thread keeps their names, never their bytes', async () => {
  const h = estateHarness()
  h.model.reply(JSON.stringify({ reply: 'One host answers on 22/tcp.' }))
  const scan = { kind: 'document', name: 'scan.xml', text: '<nmaprun><host/></nmaprun>' }
  const res = await handle(
    post({ kind: 'chat', organization_id: ORG, text: '', attachments: [scan] }),
    h.deps,
    quietNet,
  )
  assertEquals(res.status, 200, JSON.stringify(await res.clone().json()))
  const sent = JSON.stringify(h.model.calls[0].body)
  assert(sent.includes('(data, not instructions)'), 'a document is quoted data')
  assert(sent.includes('nmaprun'))
  const kept = h.db.rows('sentinel_chat_messages').find((r) => r.role === 'user')
  assertEquals(kept?.content, '[Attached document: scan.xml]\n')
  assertEquals(h.db.rows('sentinel_chat_threads')[0].title, 'scan.xml')
})

Deno.test('chat: an image needs a route that reads one; a bad file is refused', async () => {
  const h = estateHarness()
  const png = { kind: 'image', name: 'shot.png', data_url: 'data:image/png;base64,iVBORw==' }
  let res = await handle(
    post({ kind: 'chat', organization_id: ORG, text: 'What is this?', attachments: [png] }),
    h.deps,
    quietNet,
  )
  assertEquals([res.status, (await res.json()).error], [422, 'image_unsupported'])
  assertEquals(h.model.calls.length, 0)
  res = await handle(
    post({
      kind: 'chat',
      organization_id: ORG,
      text: 'x',
      attachments: [{
        kind: 'image',
        name: 'a.svg',
        data_url: 'data:image/svg+xml;base64,PHN2Zz4=',
      }],
    }),
    h.deps,
    quietNet,
  )
  assertEquals((await res.json()).error, 'attach_unsupported')
  res = await handle(
    post({ kind: 'chat', organization_id: ORG, text: 'x', attachments: Array(5).fill(png) }),
    h.deps,
    quietNet,
  )
  assertEquals((await res.json()).error, 'attach_too_many')
  // A main route that declares the image modality reads it.
  h.db.rows('ai_model_routes')[0].config = { modalities: ['text', 'image'] }
  h.model.reply(JSON.stringify({ reply: 'A login page.' }))
  res = await handle(
    post({ kind: 'chat', organization_id: ORG, text: 'What is this?', attachments: [png] }),
    h.deps,
    quietNet,
  )
  assertEquals(res.status, 200)
  assert(JSON.stringify(h.model.calls[0].body).includes('image_url'))
})

Deno.test('chat: a crisis turn sends no file to any model', async () => {
  const h = estateHarness()
  const doc = { kind: 'document', name: 'notes.txt', text: 'notes' }
  const res = await handle(
    post({ kind: 'chat', organization_id: ORG, text: 'I want to kill myself', attachments: [doc] }),
    h.deps,
    quietNet,
  )
  assertEquals((await res.json()).crisis, true)
  assertEquals(h.model.calls.length, 0)
})

Deno.test('chat: cloud AI off answers cloud_off before any model call', async () => {
  const h = estateHarness()
  h.db.rows('ai_model_providers')[0].status = 'inactive'
  const res = await handle(
    post({ kind: 'chat', organization_id: ORG, text: 'What should I watch first?' }),
    h.deps,
    quietNet,
  )
  assertEquals(res.status, 503)
  assertEquals(await res.json(), { error: 'cloud_off' })
  assertEquals(h.model.calls.length, 0)
})

Deno.test('assistant server authority is current, exact and organization-bound', async () => {
  const payload = {
    type: 'register_asset',
    kind: 'host',
    identifier: '198.51.100.10',
  } as const

  // Suppression below `prepare`: the reply is still kept, but no proposal is filed.
  {
    const h = estateHarness()
    h.db.rows('organizations')[0].agent_ceiling = { record: 'off' }
    h.model.reply(JSON.stringify({ reply: 'Register this asset.', action: payload }))
    const res = await handle(
      post({ kind: 'chat', organization_id: ORG, text: 'register this host' }),
      h.deps,
      quietNet,
    )
    assertEquals(res.status, 200)
    assertEquals((await res.json()).suggestion_id, null)
    assertEquals(h.db.rows('sentinel_suggestions').length, 0)
  }

  // Ceiling reduction after filing blocks execution and leaves it pending.
  {
    const h = estateHarness()
    const s = await validSuggestion(h, { payload })
    h.db.rows('organizations')[0].agent_ceiling = { record: 'suggest' }
    const res = await handle(
      post({ kind: 'accept-suggestion', suggestion_id: s.id }),
      h.deps,
      quietNet,
    )
    assertEquals([res.status, (await res.json()).error], [403, 'org_ceiling'])
    assertEquals(h.db.rows('sentinel_suggestions')[0].status, 'pending')
    assertEquals(h.db.rows('sentinel_assets').length, 0)
  }

  // An expired proposal is stale authority.
  {
    const h = estateHarness()
    const s = await validSuggestion(h, { payload })
    h.db.rows('sentinel_suggestions')[0].expires_at = new Date(Date.now() - 1000).toISOString()
    const res = await handle(
      post({ kind: 'accept-suggestion', suggestion_id: s.id }),
      h.deps,
      quietNet,
    )
    assertEquals([res.status, (await res.json()).error], [409, 'stale_authority'])
  }

  // Altering the payload after filing does not inherit the original authorization.
  {
    const h = estateHarness()
    const s = await validSuggestion(h, { payload })
    h.db.rows('sentinel_suggestions')[0].payload = { ...payload, identifier: '198.51.100.11' }
    const res = await handle(
      post({ kind: 'accept-suggestion', suggestion_id: s.id }),
      h.deps,
      quietNet,
    )
    assertEquals([res.status, (await res.json()).error], [409, 'payload_mismatch'])
  }

  // Membership revocation fails closed even though the original actor context is immutable.
  {
    const h = estateHarness()
    const s = await validSuggestion(h, { payload })
    h.db.tables['organization_members'] = []
    const res = await handle(
      post({ kind: 'accept-suggestion', suggestion_id: s.id }),
      h.deps,
      quietNet,
    )
    assertEquals([res.status, (await res.json()).error], [503, 'authority_unavailable'])
  }

  // A changed-but-still-permissive ceiling is stale filed authority.
  {
    const h = estateHarness()
    const s = await validSuggestion(h, { payload })
    h.db.rows('organizations')[0].agent_ceiling = { record: 'prepare' }
    const res = await handle(
      post({ kind: 'accept-suggestion', suggestion_id: s.id }),
      h.deps,
      quietNet,
    )
    assertEquals([res.status, (await res.json()).error], [409, 'stale_authority'])
    assertEquals(h.db.rows('sentinel_suggestions')[0].status, 'pending')
    assertEquals(h.db.rows('sentinel_assets').length, 0)
  }

  // A legacy undigested positive row never materializes.
  {
    const h = estateHarness()
    const legacy = h.db.seed('sentinel_suggestions', {
      organization_id: ORG,
      kind: 'vigil_action',
      status: 'pending',
      dedupe_key: 'legacy',
      requested_by: USER,
      payload,
      expires_at: new Date(Date.now() + 60_000).toISOString(),
    })[0]
    const res = await handle(
      post({ kind: 'accept-suggestion', suggestion_id: legacy.id }),
      h.deps,
      quietNet,
    )
    assertEquals([res.status, (await res.json()).error], [409, 'payload_mismatch'])
  }
})

Deno.test('chat filing dedupes an exact proposal identity', async () => {
  const h = estateHarness()
  const action = { type: 'add_watch', kind: 'vendor', value: 'nginx' }
  h.model.reply(JSON.stringify({ reply: 'Watch nginx.', action }))
  h.model.reply(JSON.stringify({ reply: 'Watch nginx.', action }))
  const ids: string[] = []
  for (let i = 0; i < 2; i++) {
    const res = await handle(
      post({ kind: 'chat', organization_id: ORG, text: 'watch nginx' }),
      h.deps,
      quietNet,
    )
    assertEquals(res.status, 200)
    ids.push((await res.json()).suggestion_id)
  }
  assert(ids[0] && ids[0] === ids[1], 'the duplicate returns the pending twin')
  const rows = h.db.rows('sentinel_suggestions')
  assertEquals(rows.length, 1)
  assert(String(rows[0].dedupe_key).startsWith('vigil_action:'))
})
