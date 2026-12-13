/* The engine's deterministic rules (ENGINE.md, as dutiva-platform ADR-0024
   amends it): severity, the posture score, dedupe keys, a check's scope and
   cadence, version ranges, and each check kind's evaluation over what was
   observed. Pure: no network, no database, no model. The sweep
   (sentinel-bot) applies them and writes the verdicts; the native core holds
   the same scope, tier and band rules for its screens. */

export const SEVERITIES = ['critical', 'high', 'medium', 'low', 'info'] as const
export type Severity = typeof SEVERITIES[number]

export const rank = (s: string): number => {
  const i = SEVERITIES.indexOf(s as Severity)
  return i < 0 ? 5 : i
}

const worse = (a: Severity, b: Severity): Severity => (rank(a) <= rank(b) ? a : b)
const lift = (s: Severity): Severity => SEVERITIES[Math.max(0, rank(s) - 1)]

/** A check kind's probe tier: its floor, which params can't lower. */
export function checkTier(kind: string): 0 | 1 | 2 {
  return kind === 'http_surface' ? 1 : kind === 'port_surface' ? 2 : 0
}

/** CVSS to the house ramp: ≥9 critical, ≥7 high, ≥4 medium, else low. */
export function cvssSeverity(cvss: number | null | undefined): Severity {
  if (cvss == null || Number.isNaN(cvss)) return 'medium'
  if (cvss >= 9) return 'critical'
  if (cvss >= 7) return 'high'
  if (cvss >= 4) return 'medium'
  return 'low'
}

/** A finding's severity: the evaluator's base, raised to high when the
    intel is known exploited, lifted a band on a crown jewel, and never
    below the check's declared floor. */
export function severityFor(opts: {
  base: Severity
  criticality?: string
  floor?: string | null
  exploited?: boolean
}): Severity {
  let s = opts.base
  if (opts.exploited) s = worse(s, 'high')
  if (opts.criticality === 'crown_jewel') s = lift(s)
  if (opts.floor && rank(opts.floor) < 5) s = worse(s, opts.floor as Severity)
  return s
}

export const WEIGHTS: Record<Severity, number> = {
  critical: 40,
  high: 15,
  medium: 5,
  low: 1,
  info: 0,
}

export function band(score: number): 'strong' | 'guarded' | 'exposed' | 'critical' {
  if (score >= 85) return 'strong'
  if (score >= 65) return 'guarded'
  if (score >= 40) return 'exposed'
  return 'critical'
}

const COMPONENT: Record<string, 'exposure' | 'vulnerabilities' | 'hygiene'> = {
  dns_record: 'exposure',
  tls_cert: 'exposure',
  http_surface: 'exposure',
  port_surface: 'exposure',
  import: 'exposure',
  vuln_match: 'vulnerabilities',
  hygiene: 'hygiene',
  attestation_due: 'hygiene',
}

export interface PostureInput {
  open: { severity: string; kind: string }[]
  expiredAttestations: number
  unassessedRequired: number
  controls: { met: number; gap: number; total: number }
}

/** The day's mark (ENGINE.md, Severity and posture): 100 minus the open
    findings' weights and the decay penalties, clamped; components by the
    same recipe over their slice; compliance from met and gap controls. */
export function posture(input: PostureInput) {
  const counts: Record<Severity, number> = { critical: 0, high: 0, medium: 0, low: 0, info: 0 }
  const slice = { exposure: 0, vulnerabilities: 0, hygiene: 0 }
  for (const f of input.open) {
    const s = (rank(f.severity) < 5 ? f.severity : 'info') as Severity
    counts[s]++
    const c = COMPONENT[f.kind]
    if (c) slice[c] += WEIGHTS[s]
  }
  slice.hygiene += input.expiredAttestations * WEIGHTS.low
  counts.low += input.expiredAttestations
  const weight = SEVERITIES.reduce((n, s) => n + counts[s] * WEIGHTS[s], 0)
  const penalty = Math.min(10, input.unassessedRequired)
  const clamp = (n: number) => Math.max(0, Math.min(100, Math.round(n)))
  const score = clamp(100 - weight - penalty)
  const { met, gap, total } = input.controls
  const compliance = total === 0 ? 100 : clamp((100 * (met + 0.5 * (total - met - gap))) / total)
  return {
    score,
    band: band(score),
    components: {
      exposure: clamp(100 - slice.exposure),
      vulnerabilities: clamp(100 - slice.vulnerabilities),
      hygiene: clamp(100 - slice.hygiene),
      compliance,
    },
    severityCounts: counts,
  }
}

/** The dedupe slot: `{kind}:{assetId|org}:{signature}`, never a title. */
export const dedupeKey = (kind: string, assetId: string | null, signature: string): string =>
  `${kind}:${assetId ?? 'org'}:${signature}`

export interface Scope {
  assetIds?: string[]
  kinds?: string[]
  tags?: string[]
}

export interface AssetRow {
  id: string
  kind: string
  identifier: string
  tags?: string[]
  archived_at?: string | null
}

/** The assets a check's scope reaches: by id, kind or tag, none archived. */
export function scopeAssets<T extends AssetRow>(scope: Scope, assets: T[]): T[] {
  const list = (v: unknown): string[] =>
    Array.isArray(v) ? v.filter((x): x is string => typeof x === 'string') : []
  const row = scope && typeof scope === 'object' ? scope as Record<string, unknown> : {}
  const ids = new Set(list(row.assetIds))
  const kinds = new Set(list(row.kinds))
  const tags = new Set(list(row.tags))
  return assets.filter((a) =>
    !a.archived_at &&
    (ids.has(a.id) || kinds.has(a.kind) || (a.tags ?? []).some((t) => tags.has(t)))
  )
}

/** Due on a scheduled run: daily every run, weekly after 7 days, manual
    never (a member's forced run takes every enabled check). */
export function isDue(
  check: { cadence: string; enabled: boolean; last_evaluated_at?: string | null },
  now: Date,
  forced = false,
): boolean {
  if (!check.enabled) return false
  if (forced) return true
  if (check.cadence === 'manual') return false
  if (check.cadence === 'daily' || !check.last_evaluated_at) return true
  return now.getTime() - Date.parse(check.last_evaluated_at) >= 7 * 86_400_000 - 60_000
}

// ── Versions ────────────────────────────────────────────────────────────────

/** Compares dotted versions numerically part by part (`1.10` > `1.9`); a
    non-numeric part compares as text. A leading `v` is ignored. */
export function compareVersions(a: string, b: string): number {
  const parts = (v: string) => v.trim().replace(/^v/i, '').split(/[.+-]/)
  const pa = parts(a), pb = parts(b)
  for (let i = 0; i < Math.max(pa.length, pb.length); i++) {
    const x = pa[i] ?? '0', y = pb[i] ?? '0'
    const nx = Number(x), ny = Number(y)
    const c = Number.isFinite(nx) && Number.isFinite(ny) ? nx - ny : x.localeCompare(y)
    if (c !== 0) return Math.sign(c)
  }
  return 0
}

export interface Range {
  introduced?: string
  fixed?: string
  lastAffected?: string
}

/** Whether a version falls in a range: at or after `introduced`, before
    `fixed`, at or before `lastAffected`. No version declared: not matched
    (the engine never guesses one). */
export function inRange(version: string | null | undefined, r: Range): boolean {
  if (!version) return false
  if (r.introduced && r.introduced !== '0' && compareVersions(version, r.introduced) < 0) {
    return false
  }
  if (r.fixed && compareVersions(version, r.fixed) >= 0) return false
  if (r.lastAffected && compareVersions(version, r.lastAffected) > 0) return false
  return true
}

export interface StackItem {
  ecosystem: string
  name: string
  version?: string | null
}

export interface Affects {
  ecosystem: string
  name: string
  ranges?: Range[]
}

/** The stack items an intel row's `affects` reaches: ecosystem and name
    (case-blind), then the declared version inside one of its ranges. */
export function vulnMatches(stack: StackItem[], affects: Affects[]): StackItem[] {
  return stack.filter((s) =>
    affects.some((a) =>
      a.ecosystem.toLowerCase() === s.ecosystem.toLowerCase() &&
      a.name.toLowerCase() === s.name.toLowerCase() &&
      (a.ranges ?? []).some((r) => inRange(s.version, r))
    )
  )
}

// ── Evaluation: observations in, failures out ───────────────────────────────

/** One failed expectation: the finding the sweep files or touches. */
export interface Miss {
  signature: string
  base: Severity
  titleEn: string
  titleFr: string
  lineEn: string
  lineFr: string
  observed: string
  expected: string
}

export interface DnsObservation {
  /** TXT at the apex. */
  txt: string[]
  /** TXT at `_dmarc.`. */
  dmarc: string[]
  /** TXT at `default._domainkey.` (the selector Sentinel can look up). */
  dkim: string[]
  mx: string[]
  ns: string[]
  /** Whether the resolver validated the answer (DNSSEC's AD bit). */
  ad: boolean
  /** A CNAME at the apex and whether its target answers. */
  cname?: { target: string; resolves: boolean }
}

const host = (h: string) => h.toLowerCase().replace(/\.$/, '')

export function evalDns(assert: string, expected: string[], o: DnsObservation): Miss[] {
  const miss = (
    sig: string,
    base: Severity,
    en: string,
    fr: string,
    le: string,
    lf: string,
    obs: string,
    exp: string,
  ): Miss[] => [
    {
      signature: sig,
      base,
      titleEn: en,
      titleFr: fr,
      lineEn: le,
      lineFr: lf,
      observed: obs,
      expected: exp,
    },
  ]
  switch (assert) {
    case 'spf_present':
      return o.txt.some((t) => t.toLowerCase().startsWith('v=spf1')) ? [] : miss(
        'spf_missing',
        'medium',
        'No SPF record',
        'Aucun enregistrement SPF',
        'The domain publishes no v=spf1 TXT record.',
        'Le domaine ne publie aucun enregistrement TXT v=spf1.',
        '',
        'v=spf1 …',
      )
    case 'dmarc_present':
      return o.dmarc.some((t) => t.toLowerCase().startsWith('v=dmarc1')) ? [] : miss(
        'dmarc_missing',
        'medium',
        'No DMARC record',
        'Aucun enregistrement DMARC',
        'Nothing at _dmarc. starts with v=DMARC1.',
        'Rien à _dmarc. ne commence par v=DMARC1.',
        '',
        'v=DMARC1; p=…',
      )
    case 'dkim_present':
      return o.dkim.some((t) => t.toLowerCase().includes('p=')) ? [] : miss(
        'dkim_missing',
        'low',
        'No DKIM key found',
        'Aucune clé DKIM trouvée',
        'No key at default._domainkey. Other selectors are not visible from outside.',
        'Aucune clé à default._domainkey. Les autres sélecteurs ne sont pas visibles de l’extérieur.',
        '',
        'v=DKIM1; p=…',
      )
    case 'dnssec':
      return o.ad ? [] : miss(
        'dnssec_off',
        'low',
        'DNSSEC is not validated',
        'DNSSEC n’est pas validé',
        'The resolver did not validate the answer.',
        'Le résolveur n’a pas validé la réponse.',
        'unsigned',
        'signed',
      )
    case 'expected_mx':
    case 'expected_ns': {
      const got = (assert === 'expected_mx' ? o.mx : o.ns).map(host).sort()
      const want = expected.map(host).sort()
      const missing = want.filter((w) => !got.includes(w))
      const extra = got.filter((g) => !want.includes(g))
      if (missing.length === 0 && extra.length === 0) return []
      const what = assert === 'expected_mx'
        ? ['Mail servers', 'Serveurs de courriel']
        : ['Name servers', 'Serveurs de noms']
      return miss(
        `${assert}:${[...missing, ...extra.map((e) => '+' + e)].join(',')}`,
        'medium',
        `${what[0]} differ from what was declared`,
        `${what[1]} différents de ce qui a été déclaré`,
        `Missing: ${missing.join(', ') || 'none'}. Unexpected: ${extra.join(', ') || 'none'}.`,
        `Manquants : ${missing.join(', ') || 'aucun'}. Inattendus : ${
          extra.join(', ') || 'aucun'
        }.`,
        got.join(', '),
        want.join(', '),
      )
    }
    case 'no_dangling_cname':
      return !o.cname || o.cname.resolves ? [] : miss(
        `dangling:${host(o.cname.target)}`,
        'high',
        'An alias points at nothing',
        'Un alias pointe vers rien',
        `The CNAME target ${o.cname.target} does not resolve: it could be claimed by someone else.`,
        `La cible CNAME ${o.cname.target} ne se résout pas : quelqu’un d’autre pourrait la réclamer.`,
        o.cname.target,
        'a target that resolves',
      )
    default:
      return []
  }
}

export interface CertObservation {
  notAfter: string
  issuer: string
}

/** From certificate transparency: the newest certificate's expiry, and a
    change of issuer from the one before. */
export function evalTls(
  certs: CertObservation[],
  p: { daysToExpiry?: number; issuerChanged?: boolean },
  now: Date,
): Miss[] {
  if (certs.length === 0) return []
  const sorted = [...certs].sort((a, b) => Date.parse(b.notAfter) - Date.parse(a.notAfter))
  const newest = sorted[0]
  const days = Math.floor((Date.parse(newest.notAfter) - now.getTime()) / 86_400_000)
  const out: Miss[] = []
  const warn = p.daysToExpiry ?? 30
  if (days < warn) {
    out.push({
      signature: 'expiring',
      base: days < 7 ? 'high' : 'medium',
      titleEn: days < 0 ? 'The certificate has expired' : 'The certificate expires soon',
      titleFr: days < 0 ? 'Le certificat est échu' : 'Le certificat échoit bientôt',
      lineEn: `The newest certificate in the public logs ends in ${days} days.`,
      lineFr: `Le certificat le plus récent des registres publics prend fin dans ${days} jours.`,
      observed: newest.notAfter,
      expected: `more than ${warn} days`,
    })
  }
  if (p.issuerChanged && sorted.length > 1 && sorted[1].issuer !== newest.issuer) {
    out.push({
      signature: `issuer:${newest.issuer}`,
      base: 'low',
      titleEn: 'A new certificate issuer',
      titleFr: 'Un nouvel émetteur de certificat',
      lineEn: `The newest certificate comes from ${newest.issuer}, not ${sorted[1].issuer}.`,
      lineFr: `Le certificat le plus récent vient de ${newest.issuer}, et non de ${
        sorted[1].issuer
      }.`,
      observed: newest.issuer,
      expected: sorted[1].issuer,
    })
  }
  return out
}

export interface HttpObservation {
  headers: Record<string, string>
  /** Plain HTTP answered with a redirect to https. */
  redirectsToHttps: boolean | null
  /** Each forbidden path's status. */
  paths: { path: string; status: number }[]
}

export function evalHttp(
  o: HttpObservation,
  p: { requireHeaders?: string[]; httpsRedirect?: boolean; noServerLeak?: boolean },
): Miss[] {
  const h = Object.fromEntries(Object.entries(o.headers).map(([k, v]) => [k.toLowerCase(), v]))
  const out: Miss[] = []
  for (const want of p.requireHeaders ?? []) {
    const present = want === 'frame-ancestors'
      ? /frame-ancestors/i.test(h['content-security-policy'] ?? '') || 'x-frame-options' in h
      : want in h
    if (!present) {
      out.push({
        signature: `header:${want}`,
        base: want === 'strict-transport-security' ? 'medium' : 'low',
        titleEn: `Missing header: ${want}`,
        titleFr: `En-tête absent : ${want}`,
        lineEn: `The response does not send ${want}.`,
        lineFr: `La réponse n’envoie pas ${want}.`,
        observed: '',
        expected: want,
      })
    }
  }
  if (p.httpsRedirect && o.redirectsToHttps === false) {
    out.push({
      signature: 'no_https_redirect',
      base: 'medium',
      titleEn: 'Plain HTTP does not go to HTTPS',
      titleFr: 'Le HTTP simple ne mène pas au HTTPS',
      lineEn: 'A request over http:// was not redirected to https://.',
      lineFr: 'Une requête en http:// n’a pas été redirigée vers https://.',
      observed: 'http answered',
      expected: 'redirect to https',
    })
  }
  if (p.noServerLeak && /\d/.test(h['server'] ?? '')) {
    out.push({
      signature: 'server_leak',
      base: 'low',
      titleEn: 'The server names its software version',
      titleFr: 'Le serveur nomme la version de son logiciel',
      lineEn: `The Server header says “${h['server']}”.`,
      lineFr: `L’en-tête Server indique « ${h['server']} ».`,
      observed: h['server'] ?? '',
      expected: 'no version',
    })
  }
  for (const { path, status } of o.paths) {
    if (status >= 200 && status < 300) {
      out.push({
        signature: `path:${path}`,
        base: 'high',
        titleEn: `A path that should not answer does: ${path}`,
        titleFr: `Un chemin qui ne devrait pas répondre répond : ${path}`,
        lineEn: `${path} answered ${status}.`,
        lineFr: `${path} a répondu ${status}.`,
        observed: String(status),
        expected: '404 or 403',
      })
    }
  }
  return out
}

/** Services that should rarely face the internet: a hit lands high. */
export const DENY_PORTS: Record<number, string> = {
  21: 'ftp',
  23: 'telnet',
  445: 'smb',
  3389: 'rdp',
  3306: 'mysql',
  5432: 'postgres',
  1433: 'mssql',
  27017: 'mongodb',
  6379: 'redis',
  9200: 'elasticsearch',
  11211: 'memcached',
}

export function evalPorts(open: { port: number; banner?: string }[], allowed: number[]): Miss[] {
  return open.filter((o) => !allowed.includes(o.port)).map((o) => {
    const svc = DENY_PORTS[o.port]
    return {
      signature: `open:${o.port}`,
      base: svc ? 'high' : 'medium',
      titleEn: `Port ${o.port} answers${svc ? ` (${svc})` : ''}`,
      titleFr: `Le port ${o.port} répond${svc ? ` (${svc})` : ''}`,
      lineEn: `TCP ${o.port} accepted a connection and is not among the ports meant to answer.`,
      lineFr:
        `Le port TCP ${o.port} a accepté une connexion et ne fait pas partie des ports censés répondre.`,
      observed: o.banner ? `open: ${o.banner.slice(0, 80)}` : 'open',
      expected: 'closed',
    }
  })
}

export interface Attestation {
  asset_id?: string | null
  subject: string
  claim: string
  attested_until: string
}

/** A hygiene claim on an asset holds while a current attestation says so. */
export function evalHygiene(
  assert: string,
  assetId: string,
  atts: Attestation[],
  now: Date,
): Miss[] {
  const claim = assert === 'patch_window' ? 'patch_current' : assert
  const holds = atts.some((a) =>
    a.asset_id === assetId && a.claim === claim && Date.parse(a.attested_until) > now.getTime()
  )
  return holds ? [] : [{
    signature: `hygiene:${claim}`,
    base: assert === 'mfa' ? 'high' : 'medium',
    titleEn: `Not attested: ${claim.replaceAll('_', ' ')}`,
    titleFr: `Non attesté : ${claim.replaceAll('_', ' ')}`,
    lineEn: 'No current attestation says this holds.',
    lineFr: 'Aucune attestation à jour ne dit que c’est le cas.',
    observed: '',
    expected: claim,
  }]
}

/** A claim the organization keeps current lapses or nears its end. */
export function evalAttestationDue(
  atts: Attestation[],
  claims: string[],
  warnDays: number,
  now: Date,
): Miss[] {
  const out: Miss[] = []
  for (const claim of claims) {
    const best = atts.filter((a) =>
      a.claim === claim
    ).map((a) => Date.parse(a.attested_until)).sort((a, b) => b - a)[0]
    const days = best == null ? -1 : Math.floor((best - now.getTime()) / 86_400_000)
    if (days >= warnDays) {
      continue
    }
    out.push({
      signature: `due:${claim}`,
      base: days < 0 ? 'low' : 'info',
      titleEn: days < 0
        ? `Attestation lapsed: ${claim.replaceAll('_', ' ')}`
        : `Attestation due soon: ${claim.replaceAll('_', ' ')}`,
      titleFr: days < 0
        ? `Attestation échue : ${claim.replaceAll('_', ' ')}`
        : `Attestation à renouveler : ${claim.replaceAll('_', ' ')}`,
      lineEn: days < 0
        ? 'No current attestation holds this claim.'
        : `The latest one ends in ${days} days.`,
      lineFr: days < 0
        ? 'Aucune attestation à jour ne soutient cette déclaration.'
        : `La dernière prend fin dans ${days} jours.`,
      observed: best == null ? '' : new Date(best).toISOString(),
      expected: `more than ${warnDays} days`,
    })
  }
  return out
}
