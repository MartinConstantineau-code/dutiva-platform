import { assert, assertEquals } from '@std/assert'
import { estateHarness, ORG, post } from '../_shared/testing/fakeDb.ts'
import type { Net } from '../_shared/probe.ts'
import { handle } from './router.ts'

const DOMAIN = '44444444-4444-4444-8444-444444444444'
const HOST = '66666666-6666-4666-8666-666666666666'
const NOW = () => new Date('2026-11-23T12:00:00Z')

function net(over: Partial<Net> = {}): Net {
  return {
    resolve: () => Promise.resolve(['8.8.8.8', '10.0.0.9']),
    connect: () => Promise.resolve({ open: false }),
    rawGet: (address) =>
      Promise.resolve(address === '8.8.8.8' ? { status: 200, body: 'ab'.repeat(20) + '\n' } : null),
    pinnedGet: () => Promise.resolve(null),
    ...over,
  }
}

Deno.test('run-all needs the sweep secret', async () => {
  const h = estateHarness({ SENTINEL_SWEEP_SECRET: 's3cret' })
  const res = await handle(
    post({ action: 'run-all' }, null, { 'x-sentinel-sweep-secret': 'nope' }),
    h.deps,
    net(),
    NOW,
  )
  assertEquals(res.status, 403)
})

Deno.test('verify-asset: a DNS TXT match verifies; the token is the server’s', async () => {
  const h = estateHarness()
  h.db.seed('sentinel_assets', {
    id: DOMAIN,
    organization_id: ORG,
    kind: 'domain',
    identifier: 'maple.ca',
    verification: 'pending',
  })
  h.db.seed('sentinel_verifications', {
    organization_id: ORG,
    asset_id: DOMAIN,
    method: 'dns_txt',
    token: 'cd'.repeat(20),
    issued_at: '2026-11-23T10:00:00Z',
    expires_at: '2026-11-25T10:00:00Z',
    verified_at: null,
  })
  const answer = (data: string[]) => () =>
    new Response(JSON.stringify({ Answer: data.map((d) => ({ type: 16, data: `"${d}"` })) }))
  h.web.set(
    'https://cloudflare-dns.com/dns-query?name=maple.ca&type=TXT&do=1',
    answer(['v=spf1 -all']),
  )
  h.web.set(
    'https://cloudflare-dns.com/dns-query?name=_sentinel-verify.maple.ca&type=TXT&do=1',
    answer(['sentinel-verification=' + 'cd'.repeat(20)]),
  )
  const res = await handle(post({ action: 'verify-asset', asset_id: DOMAIN }), h.deps, net(), NOW)
  const body = await res.json()
  assertEquals(body.verified, true, JSON.stringify(body))
  assertEquals(h.db.rows('sentinel_assets')[0].verification, 'verified')
})

Deno.test('verify-asset: a file challenge proves only the public address that answered', async () => {
  const h = estateHarness()
  h.db.seed('sentinel_assets', {
    id: HOST,
    organization_id: ORG,
    kind: 'host',
    identifier: 'ns.maple.ca',
    verification: 'pending',
  })
  h.db.seed('sentinel_verifications', {
    organization_id: ORG,
    asset_id: HOST,
    method: 'file_challenge',
    token: 'ab'.repeat(20),
    issued_at: '2026-11-23T10:00:00Z',
    expires_at: '2026-11-25T10:00:00Z',
    verified_at: null,
  })
  const asked: string[] = []
  const res = await handle(
    post({ action: 'verify-asset', asset_id: HOST }),
    h.deps,
    net({
      rawGet: (address) => {
        asked.push(address)
        return Promise.resolve({ status: 200, body: 'ab'.repeat(20) })
      },
    }),
    NOW,
  )
  const body = await res.json()
  assertEquals(body.proven_addresses, ['8.8.8.8'])
  assertEquals(asked, ['8.8.8.8'], 'the private address is never contacted')
  const proofs = h.db.rows('sentinel_address_proofs')
  assertEquals([proofs.length, proofs[0].address, proofs[0].expires_at], [
    1,
    '8.8.8.8',
    '2026-12-23T12:00:00.000Z',
  ])
})

Deno.test('import-report: open ports on a registered host land in the probe’s slots', async () => {
  const h = estateHarness()
  h.db.seed('sentinel_assets', {
    id: HOST,
    organization_id: ORG,
    kind: 'host',
    identifier: '8.8.8.8',
    criticality: 'standard',
  })
  const xml = `<nmaprun><host><address addr="8.8.8.8" addrtype="ipv4"/><ports>
    <port protocol="tcp" portid="23"><state state="open"/><service name="telnet"/></port></ports></host>
    <host><address addr="9.9.9.9" addrtype="ipv4"/></host></nmaprun>`
  const res = await handle(
    post({ action: 'import-report', organization_id: ORG, file_name: 'scan.xml', content: xml }),
    h.deps,
    net(),
    NOW,
  )
  const body = await res.json()
  assertEquals([body.status, body.findings, body.unmatched], ['ok', 1, 1])
  const f = h.db.rows('sentinel_findings')[0]
  assertEquals([f.kind, f.dedupe_key, f.severity], [
    'port_surface',
    `port_surface:${HOST}:open:23`,
    'high',
  ])
  assertEquals(h.db.rows('sentinel_assets').length, 1, 'an unregistered host is never added')
})

Deno.test('delete-account refuses a last owner and deletes once another owner remains', async () => {
  const h = estateHarness()
  let res = await handle(post({ action: 'delete-account' }), h.deps, net(), NOW)
  assertEquals(res.status, 409)
  assertEquals((await res.json()).error, 'last_owner')
  assertEquals(h.db.deletedUsers, [])

  h.db.seed('organization_members', { organization_id: ORG, user_id: 'boss', role: 'owner' })
  res = await handle(
    post({ action: 'delete-account', operationId: '00000000-0000-4000-8000-0000000004aa' }),
    h.deps,
    net(),
    NOW,
  )
  assertEquals(res.status, 200)
  assertEquals((await res.json()).deleted, true)
  assertEquals(h.db.rows('sentinel_erasure_operations')[0].status, 'complete')
  assertEquals(h.db.deletedUsers, [
    '33333333-3333-4333-8333-333333333333',
  ])
})

Deno.test('delete-account recovers a lost response with only its operation id', async () => {
  const h = estateHarness()
  h.db.seed('sentinel_erasure_operations', {
    operation_id: '00000000-0000-4000-8000-0000000004ab',
    erased_user_id: '33333333-3333-4333-8333-333333333333',
    status: 'account_deleted',
  })

  const res = await handle(
    post({ action: 'delete-account', operationId: '00000000-0000-4000-8000-0000000004ab' }, null),
    h.deps,
    net(),
    NOW,
  )

  assertEquals(res.status, 200)
  assertEquals(await res.json(), { deleted: true, replayed: true })
  assertEquals(h.db.rows('sentinel_erasure_operations')[0].status, 'complete')
})

Deno.test('a run is rate-limited per member', async () => {
  const h = estateHarness()
  h.db.rpcs['sentinel_claim_run'] = () => ({ allowed: false, scope: 'member' })
  const res = await handle(post({ action: 'run', organization_id: ORG }), h.deps, net(), NOW)
  assertEquals(res.status, 429)
  assert(true)
})

Deno.test('the sweep expires a proposal by its own expiry', async () => {
  const { runOrg } = await import('./sweep.ts')
  const h = estateHarness()
  h.db.seed('sentinel_suggestions', {
    organization_id: ORG,
    kind: 'check_add',
    title_en: 'Old',
    title_fr: 'Ancien',
    payload: {},
    dedupe_key: 'expired-suggestion',
    filed_by: 'sweep',
    status: 'pending',
    expires_at: '2026-11-23T11:59:59Z',
  })
  h.db.seed('sentinel_suggestions', {
    organization_id: ORG,
    kind: 'check_add',
    title_en: 'Current',
    title_fr: 'Courant',
    payload: {},
    dedupe_key: 'current-suggestion',
    filed_by: 'sweep',
    status: 'pending',
    expires_at: '2026-11-23T12:00:01Z',
  })
  await runOrg({ deps: h.deps, net: net(), now: NOW() }, h.db.rows('organizations')[0], {
    forced: false,
    trigger: 'schedule',
  })
  const rows = h.db.rows('sentinel_suggestions')
  assertEquals(rows.find((r) => r.dedupe_key === 'expired-suggestion')?.status, 'expired')
  assertEquals(rows.find((r) => r.dedupe_key === 'current-suggestion')?.status, 'pending')
})

Deno.test('the sweep files a miss, resolves it once the check passes, and marks the day', async () => {
  const { runOrg } = await import('./sweep.ts')
  const h = estateHarness()
  h.db.seed('sentinel_assets', {
    id: DOMAIN,
    organization_id: ORG,
    kind: 'domain',
    identifier: 'maple.ca',
    verification: 'verified',
    criticality: 'crown_jewel',
  })
  h.db.seed('sentinel_checks', {
    organization_id: ORG,
    kind: 'dns_record',
    title: 'DMARC',
    enabled: true,
    cadence: 'daily',
    scope: { assetIds: [DOMAIN] },
    params: { assert: 'dmarc_present' },
  })
  const dmarc: string[] = []
  const doh = (name: string, type: string, data: () => string[], t = 16) =>
    h.web.set(
      `https://cloudflare-dns.com/dns-query?name=${name}&type=${type}&do=1`,
      () =>
        new Response(JSON.stringify({ Answer: data().map((d) => ({ type: t, data: `"${d}"` })) })),
    )
  doh('maple.ca', 'TXT', () => ['v=spf1 -all'])
  doh('_dmarc.maple.ca', 'TXT', () => dmarc)
  for (
    const [n, ty] of [['default._domainkey.maple.ca', 'TXT'], ['maple.ca', 'MX'], [
      'maple.ca',
      'NS',
    ], ['maple.ca', 'CNAME']]
  ) doh(n, ty, () => [])
  const ctx = { deps: h.deps, net: net(), now: NOW() }
  const org = h.db.rows('organizations')[0]
  let out = await runOrg(ctx, org, { forced: false, trigger: 'schedule' })
  assertEquals(out.findingsNew, 1, JSON.stringify(out.warnings))
  const f = h.db.rows('sentinel_findings')[0]
  assertEquals([f.status, f.severity, f.dedupe_key], [
    'new',
    'high',
    `dns_record:${DOMAIN}:dmarc_missing`,
  ], 'a crown jewel lifts medium to high')
  assertEquals(h.db.rows('sentinel_posture_marks')[0].score, 85)
  dmarc.push('v=DMARC1; p=reject')
  out = await runOrg(ctx, org, { forced: true, trigger: 'manual' })
  assertEquals([out.findingsResolved, h.db.rows('sentinel_findings')[0].status], [1, 'resolved'])
  assertEquals(h.db.rows('sentinel_findings').length, 1, 'one row per slot')
  assertEquals(
    h.db.rows('sentinel_posture_marks').length,
    1,
    'the day’s mark is refreshed, not stacked',
  )
})
