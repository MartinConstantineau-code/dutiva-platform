import { assert, assertEquals } from '@std/assert'
import {
  band,
  compareVersions,
  dedupeKey,
  evalAttestationDue,
  evalDns,
  evalHttp,
  evalPorts,
  evalTls,
  inRange,
  isDue,
  posture,
  scopeAssets,
  severityFor,
  vulnMatches,
} from './engine.ts'
import { gate, isPublicAddress } from './probe.ts'
import { ghsaRange, ghsaRows, kevRows, nvdRows, parseNmap } from './sources.ts'

const NOW = new Date('2026-11-23T12:00:00Z')

Deno.test('severity: exploited raises to high, a crown jewel lifts a band, the floor holds', () => {
  assertEquals(severityFor({ base: 'medium' }), 'medium')
  assertEquals(severityFor({ base: 'low', exploited: true }), 'high')
  assertEquals(severityFor({ base: 'medium', criticality: 'crown_jewel' }), 'high')
  assertEquals(severityFor({ base: 'low', floor: 'medium' }), 'medium')
  assertEquals(severityFor({ base: 'critical', floor: 'low' }), 'critical')
})

Deno.test('posture: the formula is the spec, with its bands and components', () => {
  const m = posture({
    open: [{ severity: 'high', kind: 'port_surface' }, { severity: 'medium', kind: 'vuln_match' }],
    expiredAttestations: 1,
    unassessedRequired: 3,
    controls: { met: 2, gap: 1, total: 4 },
  })
  assertEquals(m.score, 100 - 15 - 5 - 1 - 3)
  assertEquals(m.band, 'guarded')
  assertEquals(m.components, { exposure: 85, vulnerabilities: 95, hygiene: 99, compliance: 63 })
  assertEquals(m.severityCounts.low, 1)
  assertEquals(
    posture({
      open: Array(5).fill({ severity: 'critical', kind: 'x' }),
      expiredAttestations: 0,
      unassessedRequired: 0,
      controls: { met: 0, gap: 0, total: 0 },
    }).score,
    0,
  )
  assertEquals([band(85), band(84), band(40), band(39)], [
    'strong',
    'guarded',
    'exposed',
    'critical',
  ])
})

Deno.test('dedupe keys are identities, never titles', () => {
  assertEquals(dedupeKey('dns_record', 'a1', 'dmarc_missing'), 'dns_record:a1:dmarc_missing')
  assertEquals(
    dedupeKey('alert', null, 'sweep_overdue:2026-11-22'),
    'alert:org:sweep_overdue:2026-11-22',
  )
})

Deno.test('scope and cadence', () => {
  const assets = [
    { id: 'a', kind: 'domain', identifier: 'maple.ca', tags: ['prod'] },
    { id: 'b', kind: 'host', identifier: '8.8.8.8' },
    { id: 'c', kind: 'domain', identifier: 'old.ca', archived_at: '2026-01-01' },
  ]
  assertEquals(scopeAssets({ kinds: ['domain'] }, assets).map((a) => a.id), ['a'])
  assertEquals(scopeAssets({ tags: ['prod'], assetIds: ['b'] }, assets).map((a) => a.id), [
    'a',
    'b',
  ])
  assertEquals(scopeAssets({}, assets), [])
  assert(isDue({ cadence: 'daily', enabled: true }, NOW))
  assert(!isDue({ cadence: 'daily', enabled: false }, NOW, true))
  assert(!isDue({ cadence: 'manual', enabled: true }, NOW))
  assert(isDue({ cadence: 'manual', enabled: true }, NOW, true))
  assert(
    !isDue({ cadence: 'weekly', enabled: true, last_evaluated_at: '2026-11-20T12:00:00Z' }, NOW),
  )
  assert(
    isDue({ cadence: 'weekly', enabled: true, last_evaluated_at: '2026-11-16T12:00:00Z' }, NOW),
  )
})

Deno.test('versions and ranges match numerically, never guessing a version', () => {
  assertEquals(compareVersions('1.10.0', '1.9.9'), 1)
  assertEquals(compareVersions('v2.0', '2.0.0'), 0)
  assert(inRange('15.0.0', { introduced: '13.0.0', fixed: '15.0.3' }))
  assert(!inRange('15.0.3', { introduced: '13.0.0', fixed: '15.0.3' }))
  assert(!inRange(null, { introduced: '0' }))
  assert(inRange('2.4.1', { lastAffected: '2.4.1' }))
  const hit = vulnMatches(
    [{ ecosystem: 'npm', name: 'Next', version: '15.0.0' }, {
      ecosystem: 'npm',
      name: 'react',
      version: '19.0.0',
    }],
    [{ ecosystem: 'npm', name: 'next', ranges: [{ introduced: '0', fixed: '15.0.3' }] }],
  )
  assertEquals(hit.map((h) => h.name), ['Next'])
})

Deno.test('dns: each assertion, and a dangling alias lands high', () => {
  const o = {
    txt: ['v=spf1 -all'],
    dmarc: [],
    dkim: [],
    mx: ['mx1.maple.ca.'],
    ns: ['a.ns.ca'],
    ad: false,
  }
  assertEquals(evalDns('spf_present', [], o), [])
  assertEquals(evalDns('dmarc_present', [], o)[0].signature, 'dmarc_missing')
  assertEquals(evalDns('expected_mx', ['MX1.maple.ca'], o), [])
  assertEquals(
    evalDns('expected_mx', ['mx2.maple.ca'], o)[0].signature,
    'expected_mx:mx2.maple.ca,+mx1.maple.ca',
  )
  assertEquals(
    evalDns('no_dangling_cname', [], {
      ...o,
      cname: { target: 'gone.example', resolves: false },
    })[0].base,
    'high',
  )
})

Deno.test('tls: expiry from the newest certificate, and a new issuer', () => {
  const certs = [
    { notAfter: '2026-11-28T00:00:00Z', issuer: 'Let’s Encrypt' },
    { notAfter: '2026-08-01T00:00:00Z', issuer: 'DigiCert' },
  ]
  const m = evalTls(certs, { daysToExpiry: 30, issuerChanged: true }, NOW)
  assertEquals(m.map((x) => [x.signature, x.base]), [['expiring', 'high'], [
    'issuer:Let’s Encrypt',
    'low',
  ]])
  assertEquals(evalTls([], {}, NOW), [])
})

Deno.test('http and ports', () => {
  const m = evalHttp(
    {
      headers: { 'Strict-Transport-Security': 'max-age=1', Server: 'nginx/1.25.3' },
      redirectsToHttps: false,
      paths: [{ path: '/.env', status: 200 }, { path: '/.git/HEAD', status: 404 }],
    },
    {
      requireHeaders: ['strict-transport-security', 'content-security-policy'],
      httpsRedirect: true,
      noServerLeak: true,
    },
  )
  assertEquals(m.map((x) => x.signature), [
    'header:content-security-policy',
    'no_https_redirect',
    'server_leak',
    'path:/.env',
  ])
  const p = evalPorts([{ port: 443 }, { port: 23 }, { port: 8080 }], [443])
  assertEquals(p.map((x) => [x.signature, x.base]), [['open:23', 'high'], ['open:8080', 'medium']])
})

Deno.test('attestations decay', () => {
  const m = evalAttestationDue(
    [{ subject: 'x', claim: 'mfa', attested_until: '2026-11-30T00:00:00Z' }],
    ['mfa', 'backup_tested'],
    14,
    NOW,
  )
  assertEquals(m.map((x) => [x.signature, x.base]), [['due:mfa', 'info'], [
    'due:backup_tested',
    'low',
  ]])
})

Deno.test('a probe reaches only public unicast addresses', () => {
  for (const a of ['93.184.215.14', '8.8.8.8', '2606:4700::1111', '::ffff:8.8.8.8']) {
    assert(isPublicAddress(a), a)
  }
  for (
    const a of [
      '10.0.0.4',
      '172.16.3.1',
      '192.168.1.1',
      '127.0.0.1',
      '169.254.169.254',
      '100.64.0.1',
      '0.0.0.0',
      '224.0.0.1',
      '255.255.255.255',
      '192.0.2.1',
      '198.51.100.1',
      '203.0.113.7',
      '198.18.0.1',
      '240.0.0.1',
      '::1',
      'fe80::1',
      'fc00::1',
      'fd12:3456::1',
      '2001:db8::7',
      '2002::1',
      '64:ff9b::808:808',
      '::ffff:10.0.0.1',
      'ff02::1',
      'maple.ca',
      '',
    ]
  ) assert(!isPublicAddress(a), a)
})

Deno.test('the gate: verification, policy and ceiling, ports, a current proof, the budget', () => {
  const asset = {
    id: 'h',
    identifier: '8.8.8.8',
    kind: 'host',
    verification: 'verified',
    internal: false,
    probe_max_tier: 2,
    probe_ports: [443],
  }
  const proof = { asset_id: 'h', address: '8.8.8.8', expires_at: '2026-12-01T00:00:00Z' }
  const g = (
    over: Partial<typeof asset>,
    opts: Partial<
      { ceiling: number; tier: 0 | 1 | 2; proofs: typeof proof[]; hour: number; day: number }
    > = {},
  ) =>
    gate({
      asset: { ...asset, ...over },
      ceiling: opts.ceiling ?? 2,
      tier: opts.tier ?? 2,
      proofs: opts.proofs ?? [proof],
      budget: { assetHour: opts.hour ?? 0, orgDay: opts.day ?? 0 },
      now: NOW,
    })
  assertEquals(g({}, {}), null)
  assertEquals(g({ verification: 'pending' }, { tier: 0 }), null)
  assertEquals(g({ internal: true }), 'internal')
  assertEquals(g({ verification: 'pending' }), 'not_verified')
  assertEquals(g({}, { ceiling: 1 }), 'over_policy')
  assertEquals(g({ probe_max_tier: 1 }), 'over_policy')
  assertEquals(g({ probe_ports: [] }), 'no_ports')
  assertEquals(g({}, { proofs: [{ ...proof, expires_at: '2026-11-01T00:00:00Z' }] }), 'no_proof')
  assertEquals(g({}, { proofs: [{ ...proof, address: '10.0.0.1' }] }), 'no_proof')
  assertEquals(g({}, { hour: 1 }), 'rate_limited')
  assertEquals(g({}, { tier: 1, day: 200 }), 'daily_ceiling')
})

Deno.test('nmap: open TCP ports per host; entities and junk refused', () => {
  const xml = `<?xml version="1.0"?><nmaprun><host><address addr="8.8.8.8" addrtype="ipv4"/>
    <hostnames><hostname name="ns.maple.ca"/></hostnames><ports>
    <port protocol="tcp" portid="22"><state state="open"/><service name="ssh"/></port>
    <port protocol="tcp" portid="80"><state state="closed"/></port>
    <port protocol="udp" portid="53"><state state="open"/></port></ports></host></nmaprun>`
  const r = parseNmap(xml)
  assertEquals(r.errors, [])
  assertEquals(r.hosts, [{
    address: '8.8.8.8',
    hostnames: ['ns.maple.ca'],
    ports: [{ port: 22, service: 'ssh' }],
  }])
  assertEquals(parseNmap('<html/>').errors, ['not_nmap'])
  assertEquals(parseNmap('<!DOCTYPE x [<!ENTITY a "b">]><nmaprun></nmaprun>').errors, [
    'entities_refused',
  ])
})

Deno.test('feeds normalize to intel rows keyed by source and id', () => {
  const kev = kevRows({
    vulnerabilities: [{
      cveID: 'CVE-2026-0001',
      vendorProject: 'Acme',
      product: 'Gate',
      vulnerabilityName: 'Acme Gate RCE',
      dateAdded: '2026-11-20',
      shortDescription: 'x',
    }, { cveID: 'junk' }],
  })
  assertEquals(kev.length, 1)
  assertEquals([kev[0].exploited, kev[0].severity, kev[0].affects[0].name], [
    true,
    'high',
    'Acme Gate',
  ])
  const nvd = nvdRows({
    vulnerabilities: [{
      cve: {
        id: 'CVE-2026-0002',
        published: '2026-11-21T10:00:00.000',
        descriptions: [{ lang: 'en', value: 'A flaw' }],
        metrics: { cvssMetricV31: [{ cvssData: { baseScore: 9.8 } }] },
      },
    }],
  })
  assertEquals([nvd[0].cvss, nvd[0].severity, nvd[0].published_at], [
    9.8,
    'critical',
    '2026-11-21T10:00:00.000Z',
  ])
  assertEquals(ghsaRange('>= 13.0.0, < 15.0.3', null), { introduced: '13.0.0', fixed: '15.0.3' })
  const gh = ghsaRows([{
    ghsa_id: 'GHSA-abcd-efgh-ijkl',
    severity: 'moderate',
    summary: 'next flaw',
    vulnerabilities: [{
      package: { ecosystem: 'npm', name: 'next' },
      vulnerable_version_range: '< 15.0.3',
      first_patched_version: '15.0.3',
    }],
  }])
  assertEquals([gh[0].severity, gh[0].affects[0].ecosystem, gh[0].affects[0].ranges[0].fixed], [
    'medium',
    'npm',
    '15.0.3',
  ])
})
