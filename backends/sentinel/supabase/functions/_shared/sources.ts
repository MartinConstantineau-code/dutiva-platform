/* What Sentinel reads from outside, normalized (ENGINE.md, Ingest; Import
   paths), and nothing it writes there:

   - `parseNmap`: an nmap XML report the organization ran itself, to hosts
     and open TCP ports. Malformed input fails with the reasons; nothing
     partly applies.
   - `kevRows`, `nvdRows`, `ghsaRows`: the CISA KEV catalogue, NVD's CVE
     API 2.0 and GitHub's global advisories, to `sentinel_intel` rows keyed
     `(source, external_id)`. A feed's own words stay as published; there is
     no French title unless a feed has one.
   - `dnsLookup` and `ctCertificates` (tier 0): DNS over HTTPS and the
     certificate transparency logs, what any third party can read. */

import type { FetchImpl } from './deps.ts'
import { readJsonResponseAtMost } from './httpBody.ts'
import type { CertObservation, DnsObservation, Severity } from './engine.ts'
import { cvssSeverity } from './engine.ts'

/* Provider-controlled source responses are memory/cost input even when the
   extracted security evidence is small. These are outer transport ceilings,
   not feed/evidence policy. KEV is a full catalogue; NVD is bounded by its
   2,000-result recent-CVE query; GHSA by its 100-advisory page. DNS answers
   are small, while crt.sh can legitimately return many certificates for a
   large estate. */
export const KEV_RESPONSE_LIMIT = 8 * 1024 * 1024
export const NVD_RESPONSE_LIMIT = 16 * 1024 * 1024
export const GHSA_RESPONSE_LIMIT = 4 * 1024 * 1024
export const DOH_RESPONSE_LIMIT = 64 * 1024
export const CT_RESPONSE_LIMIT = 4 * 1024 * 1024

/** Reads one bounded upstream JSON value. The error names only the transport
    failure class; callers keep their ordinary stalled/failed-source path. */
export async function readSourceJson(res: Response, max: number, label: string): Promise<unknown> {
  const read = await readJsonResponseAtMost(res, max)
  if (read.kind !== 'ok') throw new Error(`${label}_response_${read.kind}`)
  return read.value
}

// ── nmap ────────────────────────────────────────────────────────────────────

export interface ScanHost {
  address: string
  hostnames: string[]
  ports: { port: number; service: string }[]
}

export function parseNmap(xml: string): { hosts: ScanHost[]; errors: string[] } {
  const errors: string[] = []
  if (!/<nmaprun[\s>]/.test(xml)) return { hosts: [], errors: ['not_nmap'] }
  if (!/<\/nmaprun>/.test(xml)) errors.push('truncated')
  if (/<!DOCTYPE|<!ENTITY/i.test(xml)) return { hosts: [], errors: ['entities_refused'] }
  const attr = (tag: string, name: string) =>
    tag.match(new RegExp(`\\b${name}="([^"]*)"`))?.[1] ?? ''
  const hosts: ScanHost[] = []
  for (const m of xml.matchAll(/<host[\s>][\s\S]*?<\/host>/g)) {
    const block = m[0]
    const addrTag = [...block.matchAll(/<address\b[^>]*>/g)].map((a) => a[0])
      .find((t) => /addrtype="ipv[46]"/.test(t))
    if (!addrTag) {
      errors.push('host_without_address')
      continue
    }
    const hostnames = [...block.matchAll(/<hostname\b[^>]*>/g)].map((h) =>
      attr(h[0], 'name').toLowerCase()
    ).filter(Boolean)
    const ports: ScanHost['ports'] = []
    for (const p of block.matchAll(/<port\b[^>]*>[\s\S]*?<\/port>/g)) {
      const tag = p[0].match(/<port\b[^>]*>/)![0]
      if (attr(tag, 'protocol') !== 'tcp') continue
      const state = p[0].match(/<state\b[^>]*>/)?.[0] ?? ''
      if (attr(state, 'state') !== 'open') continue
      const port = Number(attr(tag, 'portid'))
      if (!Number.isInteger(port) || port < 1 || port > 65535) {
        errors.push('bad_port')
        continue
      }
      const svc = p[0].match(/<service\b[^>]*>/)?.[0] ?? ''
      ports.push({ port, service: attr(svc, 'name') })
    }
    hosts.push({ address: attr(addrTag, 'addr'), hostnames, ports })
  }
  if (hosts.length === 0 && errors.length === 0) errors.push('no_hosts')
  return { hosts, errors }
}

// ── Feeds ───────────────────────────────────────────────────────────────────

export interface IntelRow {
  source: 'nvd' | 'kev' | 'ghsa'
  external_id: string
  kind: 'cve' | 'kev' | 'advisory'
  affects: {
    ecosystem: string
    name: string
    ranges: { introduced?: string; fixed?: string; lastAffected?: string }[]
  }[]
  severity: Severity
  cvss: number | null
  exploited: boolean
  published_at: string | null
  url: string
  title_en: string
  title_fr: string
  summary: string
}

const s = (v: unknown, max = 500) => (typeof v === 'string' ? v.trim().slice(0, max) : '')

/** CISA's Known Exploited Vulnerabilities catalogue. */
export function kevRows(json: unknown): IntelRow[] {
  const list = (json as { vulnerabilities?: unknown[] })?.vulnerabilities ?? []
  return list.flatMap((v) => {
    const r = v as Record<string, unknown>
    const id = s(r.cveID, 40)
    if (!/^CVE-\d{4}-\d{4,}$/.test(id)) return []
    const vendor = s(r.vendorProject, 100), product = s(r.product, 100)
    return [{
      source: 'kev',
      external_id: id,
      kind: 'kev',
      affects: product
        ? [{ ecosystem: 'product', name: `${vendor} ${product}`.trim(), ranges: [] }]
        : [],
      severity: 'high',
      cvss: null,
      exploited: true,
      published_at: s(r.dateAdded, 10) ? `${s(r.dateAdded, 10)}T00:00:00Z` : null,
      url: `https://nvd.nist.gov/vuln/detail/${id}`,
      title_en: s(r.vulnerabilityName),
      title_fr: '',
      summary: s(r.shortDescription, 8000),
    }]
  })
}

/** NVD's CVE API 2.0 (`vulnerabilities[].cve`). */
export function nvdRows(json: unknown): IntelRow[] {
  const list =
    (json as { vulnerabilities?: { cve?: Record<string, unknown> }[] })?.vulnerabilities ?? []
  return list.flatMap(({ cve }) => {
    if (!cve) return []
    const id = s(cve.id, 40)
    if (!/^CVE-\d{4}-\d{4,}$/.test(id)) return []
    const metrics = (cve.metrics ?? {}) as Record<string, { cvssData?: { baseScore?: number } }[]>
    const score = ['cvssMetricV40', 'cvssMetricV31', 'cvssMetricV30', 'cvssMetricV2']
      .map((k) => metrics[k]?.[0]?.cvssData?.baseScore).find((n) => typeof n === 'number') ?? null
    const desc = ((cve.descriptions ?? []) as { lang: string; value: string }[]).find((d) =>
      d.lang === 'en'
    )?.value ?? ''
    const fr = ((cve.descriptions ?? []) as { lang: string; value: string }[]).find((d) =>
      d.lang === 'fr'
    )?.value ?? ''
    return [{
      source: 'nvd',
      external_id: id,
      kind: 'cve',
      affects: [],
      severity: cvssSeverity(score),
      cvss: score,
      exploited: false,
      published_at: s(cve.published, 40)
        ? new Date(
          s(cve.published, 40) + (/(Z|[+-]\d\d:?\d\d)$/.test(s(cve.published, 40)) ? '' : 'Z'),
        ).toISOString()
        : null,
      url: `https://nvd.nist.gov/vuln/detail/${id}`,
      title_en: desc.slice(0, 200),
      title_fr: fr.slice(0, 200),
      summary: desc.slice(0, 8000),
    }]
  })
}

const GHSA_ECOSYSTEM: Record<string, string> = {
  npm: 'npm',
  pip: 'pypi',
  maven: 'maven',
  nuget: 'nuget',
  go: 'go',
  rust: 'crates',
  rubygems: 'rubygems',
  composer: 'packagist',
}

/** Parses a GitHub range (`>= 1.0.0, < 1.4.2`) to introduced/fixed. */
export function ghsaRange(range: string, patched: string | null) {
  const out: { introduced?: string; fixed?: string; lastAffected?: string } = {}
  for (const part of range.split(',').map((p) => p.trim())) {
    const m = part.match(/^(>=|>|<=|<|=)\s*(\S+)$/)
    if (!m) continue
    if (m[1] === '>=' || m[1] === '>') out.introduced = m[2]
    if (m[1] === '<') out.fixed = m[2]
    if (m[1] === '<=') out.lastAffected = m[2]
    if (m[1] === '=') {
      out.introduced = m[2]
      out.lastAffected = m[2]
    }
  }
  if (!out.fixed && patched) out.fixed = patched
  return out
}

/** GitHub's global security advisories (REST `/advisories`). */
export function ghsaRows(json: unknown): IntelRow[] {
  return ((Array.isArray(json) ? json : []) as Record<string, unknown>[]).flatMap((a) => {
    const id = s(a.ghsa_id, 40)
    if (!/^GHSA-[\w-]+$/.test(id)) return []
    const sev = s(a.severity, 20).toLowerCase()
    const severity = (['critical', 'high', 'medium', 'low'].includes(sev)
      ? sev
      : sev === 'moderate'
      ? 'medium'
      : 'medium') as Severity
    const affects = ((a.vulnerabilities ?? []) as Record<string, unknown>[]).flatMap((v) => {
      const pkg = (v.package ?? {}) as Record<string, unknown>
      const eco = GHSA_ECOSYSTEM[s(pkg.ecosystem, 20).toLowerCase()]
      const name = s(pkg.name, 200)
      if (!eco || !name) {
        return []
      }
      return [{
        ecosystem: eco,
        name,
        ranges: [
          ghsaRange(s(v.vulnerable_version_range, 200), s(v.first_patched_version, 60) || null),
        ],
      }]
    })
    const cvss = typeof (a.cvss as { score?: number })?.score === 'number'
      ? (a.cvss as { score: number }).score
      : null
    return [{
      source: 'ghsa',
      external_id: id,
      kind: 'advisory',
      affects,
      severity,
      cvss,
      exploited: false,
      published_at: s(a.published_at, 40) || null,
      url: s(a.html_url, 2000),
      title_en: s(a.summary),
      title_fr: '',
      summary: s(a.description, 8000),
    }]
  })
}

// ── Passive observations ────────────────────────────────────────────────────

const DOH = 'https://cloudflare-dns.com/dns-query'

async function doh(
  fetch: FetchImpl,
  name: string,
  type: string,
): Promise<{ data: string[]; ad: boolean }> {
  const r = await fetch(`${DOH}?name=${encodeURIComponent(name)}&type=${type}&do=1`, {
    redirect: 'error',
    headers: { accept: 'application/dns-json' },
    signal: AbortSignal.timeout(6000),
  })
  if (!r.ok) throw new Error(`doh_${r.status}`)
  const j = await readSourceJson(r, DOH_RESPONSE_LIMIT, 'doh') as {
    Answer?: { type: number; data: string }[]
    AD?: boolean
  }
  const want = { A: 1, NS: 2, CNAME: 5, MX: 15, TXT: 16, AAAA: 28 }[type] ?? 0
  return {
    data: (j.Answer ?? []).filter((a) => a.type === want).map((a) =>
      type === 'TXT'
        ? a.data.replace(/^"|"$/g, '').replace(/"\s*"/g, '')
        : type === 'MX'
        ? a.data.split(' ').pop()!
        : a.data
    ),
    ad: j.AD === true,
  }
}

export async function dnsLookup(fetch: FetchImpl, domain: string): Promise<DnsObservation> {
  const [txt, dmarc, dkim, mx, ns, cname] = await Promise.all([
    doh(fetch, domain, 'TXT'),
    doh(fetch, `_dmarc.${domain}`, 'TXT'),
    doh(fetch, `default._domainkey.${domain}`, 'TXT'),
    doh(fetch, domain, 'MX'),
    doh(fetch, domain, 'NS'),
    doh(fetch, domain, 'CNAME'),
  ])
  let alias: DnsObservation['cname']
  if (cname.data[0]) {
    const target = cname.data[0].replace(/\.$/, '')
    const a = await doh(fetch, target, 'A').catch(() => ({ data: [], ad: false }))
    alias = { target, resolves: a.data.length > 0 }
  }
  return {
    txt: txt.data,
    dmarc: dmarc.data,
    dkim: dkim.data,
    mx: mx.data,
    ns: ns.data,
    ad: txt.ad,
    cname: alias,
  }
}

/** The TXT records at a domain's apex and at `_sentinel-verify.`. */
export async function verificationTxt(fetch: FetchImpl, domain: string): Promise<string[]> {
  const [apex, label] = await Promise.all([
    doh(fetch, domain, 'TXT'),
    doh(fetch, `_sentinel-verify.${domain}`, 'TXT'),
  ])
  return [...apex.data, ...label.data]
}

/** Certificates naming the domain in the public CT logs (crt.sh). */
export async function ctCertificates(fetch: FetchImpl, domain: string): Promise<CertObservation[]> {
  const r = await fetch(
    `https://crt.sh/?q=${encodeURIComponent(domain)}&output=json&exclude=expired`,
    {
      redirect: 'error',
      signal: AbortSignal.timeout(15000),
    },
  )
  if (!r.ok) throw new Error(`ct_${r.status}`)
  const rows = await readSourceJson(r, CT_RESPONSE_LIMIT, 'ct') as {
    not_after?: string
    issuer_name?: string
    name_value?: string
  }[]
  return rows
    .filter((c) =>
      (c.name_value ?? '').split('\n').some((n) =>
        n.toLowerCase() === domain || n.toLowerCase() === `*.${domain}`
      )
    )
    .map((c) => ({
      notAfter: new Date((c.not_after ?? '') + 'Z').toISOString(),
      issuer: (c.issuer_name ?? '').match(/O=([^,]+)/)?.[1]?.trim() ?? (c.issuer_name ?? ''),
    }))
}
