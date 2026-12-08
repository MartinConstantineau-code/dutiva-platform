/* The sweep (ENGINE.md, The sweep; dutiva-platform ADR-0024): passes in
   order, each never-fatal (a failure warns on the run, it can't kill it).
   Every write here is the server's (service role): findings and their
   severities, `resolved`, control states, posture marks, runs and the
   probe log. No model is called during evaluation.

   0. ingest (run-all only): CISA KEV, NVD's recent CVEs, GitHub advisories
   1. expiry: suggestions after 14 days, lapsed or revoked risk-accepts
   2. evaluate: due checks on the assets their scope reaches; tier 1 and 2
      only through the gate, every attempt audited
   3. watch: the watch list against fresh intel
   4. suggestions: coverage gaps (a proven domain with no certificate or
      mail check)
   5. compliance roll: control states from evidence, a person's assessment
      folded in (a gap the evidence shows outranks it)
   6. posture: the day's mark, refreshed
   and the heartbeat: a run row even when nothing was due, and an alert
   finding when the last run is more than 26 hours old. */

import type { Deps } from '../_shared/deps.ts'
import {
  checkTier,
  dedupeKey,
  evalAttestationDue,
  evalDns,
  evalHttp,
  evalHygiene,
  evalPorts,
  evalTls,
  isDue,
  type Miss,
  posture,
  rank,
  scopeAssets,
  type Severity,
  severityFor,
  vulnMatches,
} from '../_shared/engine.ts'
import {
  AddressRefused,
  connectScan,
  fetchSurface,
  gate,
  type GateAsset,
  type Net,
  type Proof,
} from '../_shared/probe.ts'
import {
  ctCertificates,
  dnsLookup,
  ghsaRows,
  type IntelRow,
  kevRows,
  nvdRows,
} from '../_shared/sources.ts'

type Row = Record<string, unknown>

export interface SweepCtx {
  deps: Deps
  net: Net
  now: Date
}

export interface RunOutcome {
  runId: string | null
  checksEvaluated: number
  findingsNew: number
  findingsResolved: number
  warnings: { code: string; detail?: string }[]
}

const SUGGEST_EXPIRY_DAYS = 14
const DISMISS_SUPPRESS_DAYS = 30
const STALE_RUN_MS = 26 * 3_600_000

const days = (n: number) => n * 86_400_000

async function rows(ctx: SweepCtx, table: string, org: string): Promise<Row[]> {
  const { data, error } = await ctx.deps.admin.from(table).select('*').eq('organization_id', org)
  if (error) throw new Error(`${table}: ${error.message}`)
  return (data ?? []) as Row[]
}

// ── 0. Ingest ───────────────────────────────────────────────────────────────

export async function ingest(ctx: SweepCtx): Promise<{ code: string; detail?: string }[]> {
  const warnings: { code: string; detail?: string }[] = []
  const since = new Date(ctx.now.getTime() - days(2)).toISOString().slice(0, 19) + '.000'
  const until = ctx.now.toISOString().slice(0, 19) + '.000'
  const nvdKey = ctx.deps.env('NVD_API_KEY')
  const feeds: [string, string, RequestInit, (j: unknown) => IntelRow[]][] = [
    [
      'kev',
      'https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json',
      {},
      kevRows,
    ],
    [
      'nvd',
      `https://services.nvd.nist.gov/rest/json/cves/2.0?lastModStartDate=${since}&lastModEndDate=${until}&resultsPerPage=2000`,
      nvdKey ? { headers: { apiKey: nvdKey } } : {},
      nvdRows,
    ],
    [
      'ghsa',
      'https://api.github.com/advisories?per_page=100&sort=updated&type=reviewed',
      { headers: { accept: 'application/vnd.github+json' } },
      ghsaRows,
    ],
  ]
  for (const [name, url, init, normalize] of feeds) {
    try {
      const r = await ctx.deps.fetch(url, { ...init, signal: AbortSignal.timeout(30000) })
      if (!r.ok) throw new Error(`http_${r.status}`)
      const items = normalize(await r.json())
      // KEV is a catalogue of thousands: only what was added lately is fresh.
      const fresh = name === 'kev'
        ? items.filter((i) =>
          !i.published_at || Date.parse(i.published_at) > ctx.now.getTime() - days(30)
        )
        : items
      for (const item of fresh.slice(0, 2000)) {
        const { data: have } = await ctx.deps.admin.from('sentinel_intel').select('id')
          .eq('source', item.source).eq('external_id', item.external_id).maybeSingle()
        if (have) {
          await ctx.deps.admin.from('sentinel_intel').update(item).eq('id', (have as Row).id)
        } else {
          await ctx.deps.admin.from('sentinel_intel').insert(item)
        }
      }
    } catch (e) {
      warnings.push({
        code: 'feed_stalled',
        detail: `${name}: ${e instanceof Error ? e.message : 'failed'}`,
      })
    }
  }
  return warnings
}

// ── Findings ────────────────────────────────────────────────────────────────

interface Slot {
  org: string
  kind: string
  assetId: string | null
  checkId: string | null
  intelId?: string | null
  probeRunId?: string | null
}

/** Files a miss in its slot, or touches the open one: never a second row. */
async function file(
  ctx: SweepCtx,
  s: Slot,
  m: Miss,
  severity: Severity,
  existing: Map<string, Row>,
  out: RunOutcome,
) {
  const key = dedupeKey(s.kind, s.assetId, m.signature)
  const now = ctx.now.toISOString()
  const detail = { observed: m.observed, expected: m.expected, lineEn: m.lineEn, lineFr: m.lineFr }
  const row = existing.get(key)
  if (!row) {
    await ctx.deps.admin.from('sentinel_findings').insert({
      organization_id: s.org,
      asset_id: s.assetId,
      check_id: s.checkId,
      intel_id: s.intelId ?? null,
      kind: s.kind,
      severity,
      status: 'new',
      signature: m.signature,
      dedupe_key: key,
      eval_detail: detail,
      title_en: m.titleEn,
      title_fr: m.titleFr,
      probe_run_id: s.probeRunId ?? null,
      first_seen_at: now,
      last_seen_at: now,
    })
    out.findingsNew++
    return
  }
  const touch: Row = {
    last_seen_at: now,
    severity,
    eval_detail: detail,
    title_en: m.titleEn,
    title_fr: m.titleFr,
  }
  if (s.probeRunId) touch.probe_run_id = s.probeRunId
  const status = String(row.status)
  if (status === 'resolved') {
    // A new cycle on the same slot: the estate said this once already.
    Object.assign(touch, {
      status: 'reopened',
      first_seen_at: now,
      resolved_at: null,
      dismissed_at: null,
    })
  } else if (status === 'dismissed') {
    const accept = row.__accept as Row | undefined
    const held = accept && !accept.revoked_at &&
      Date.parse(String(accept.expires_at)) > ctx.now.getTime()
    const quiet = !row.risk_accept_id && row.dismissed_at &&
      ctx.now.getTime() - Date.parse(String(row.dismissed_at)) < days(DISMISS_SUPPRESS_DAYS)
    if (!held && !quiet) {
      Object.assign(touch, { status: 'reopened', risk_accept_id: null, dismissed_at: null })
    }
  }
  await ctx.deps.admin.from('sentinel_findings').update(touch).eq('id', row.id)
}

/** A passing evaluation resolves the slot's open findings it no longer sees. */
async function resolve(
  ctx: SweepCtx,
  s: Slot,
  seen: Set<string>,
  existing: Map<string, Row>,
  out: RunOutcome,
) {
  for (const [key, row] of existing) {
    if (
      row.kind !== s.kind || (row.asset_id ?? null) !== s.assetId ||
      (row.check_id ?? null) !== s.checkId
    ) continue
    if (seen.has(key) || ['resolved'].includes(String(row.status))) continue
    await ctx.deps.admin.from('sentinel_findings').update({
      status: 'resolved',
      resolved_at: ctx.now.toISOString(),
    }).eq('id', row.id)
    row.status = 'resolved'
    out.findingsResolved++
  }
}

// ── One organization's run ──────────────────────────────────────────────────

export async function runOrg(
  ctx: SweepCtx,
  org: Row,
  opts: { forced: boolean; trigger: 'schedule' | 'manual' },
): Promise<RunOutcome> {
  const started = Date.now()
  const orgId = String(org.id)
  const out: RunOutcome = {
    runId: null,
    checksEvaluated: 0,
    findingsNew: 0,
    findingsResolved: 0,
    warnings: [],
  }
  const warn = (code: string, detail?: string) =>
    out.warnings.push(detail ? { code, detail } : { code })
  let landed = true

  let assets: Row[] = [],
    checks: Row[] = [],
    proofs: Row[] = [],
    atts: Row[] = [],
    findings: Row[] = []
  let accepts: Row[] = []
  try {
    ;[assets, checks, proofs, atts, findings, accepts] = await Promise.all([
      rows(ctx, 'sentinel_assets', orgId),
      rows(ctx, 'sentinel_checks', orgId),
      rows(ctx, 'sentinel_address_proofs', orgId),
      rows(ctx, 'sentinel_attestations', orgId),
      rows(ctx, 'sentinel_findings', orgId),
      rows(ctx, 'sentinel_risk_accepts', orgId),
    ])
  } catch (e) {
    warn('read_failed', e instanceof Error ? e.message : undefined)
    landed = false
  }
  const existing = new Map<string, Row>()
  for (const f of findings) {
    const accept = accepts.find((a) => a.id === f.risk_accept_id)
    existing.set(String(f.dedupe_key), accept ? { ...f, __accept: accept } : f)
  }

  // 1. Expiry.
  try {
    const { data: pending } = await ctx.deps.admin.from('sentinel_suggestions').select(
      'id, created_at',
    )
      .eq('organization_id', orgId).eq('status', 'pending')
    for (const s of (pending ?? []) as Row[]) {
      if (ctx.now.getTime() - Date.parse(String(s.created_at)) > days(SUGGEST_EXPIRY_DAYS)) {
        await ctx.deps.admin.from('sentinel_suggestions').update({
          status: 'expired',
          resolved_at: ctx.now.toISOString(),
        }).eq('id', s.id)
      }
    }
  } catch {
    warn('expiry_failed')
  }

  // 2. Evaluate.
  const ceiling = Number(org.scan_max_tier ?? 0)
  const { data: intel } = await ctx.deps.admin.from('sentinel_intel').select('*')
  const intelRows = (intel ?? []) as Row[]
  for (const check of checks) {
    if (
      !isDue(
        check as { cadence: string; enabled: boolean; last_evaluated_at?: string | null },
        ctx.now,
        opts.forced,
      )
    ) continue
    const kind = String(check.kind)
    const params = (check.params ?? {}) as Record<string, unknown>
    const targets = scopeAssets(
      (check.scope ?? {}) as Record<string, string[]>,
      assets as never[],
    ) as Row[]
    if (targets.length === 0) {
      warn('no_targets', String(check.id))
      continue
    }
    let evaluatedAll = true
    for (const asset of targets) {
      const slot: Slot = { org: orgId, kind, assetId: String(asset.id), checkId: String(check.id) }
      let misses: Miss[] | null = null
      const intelFor = new Map<string, Row>()
      try {
        const tier = checkTier(kind)
        if (tier > 0) {
          const { data: budget } = await ctx.deps.admin.rpc('sentinel_probe_budget', {
            p_org: orgId,
            p_asset: asset.id,
            p_tier: tier,
          })
          const b = (budget ?? {}) as { asset_hour?: number; org_day?: number }
          const refused = gate({
            asset: asset as unknown as GateAsset,
            ceiling,
            tier,
            proofs: proofs as unknown as Proof[],
            budget: { assetHour: Number(b.asset_hour ?? 0), orgDay: Number(b.org_day ?? 0) },
            now: ctx.now,
          })
          const t0 = Date.now()
          if (refused) {
            await ctx.deps.admin.from('sentinel_probe_runs').insert({
              organization_id: orgId,
              check_id: check.id,
              asset_id: asset.id,
              tier,
              target: asset.identifier,
              actor: 'sweep',
              status: 'refused',
              reason: refused,
              duration_ms: 0,
            })
            warn('probe_refused', `${asset.identifier}: ${refused}`)
            evaluatedAll = false
            continue
          }
          if (tier === 1) {
            let o: Awaited<ReturnType<typeof fetchSurface>>
            try {
              o = await fetchSurface(
                ctx.net,
                asset as unknown as GateAsset,
                (params.forbiddenPaths ?? []) as string[],
              )
            } catch (e) {
              // The name resolved to a private address around a request.
              if (!(e instanceof AddressRefused)) throw e
              await ctx.deps.admin.from('sentinel_probe_runs').insert({
                organization_id: orgId,
                check_id: check.id,
                asset_id: asset.id,
                tier,
                target: asset.identifier,
                actor: 'sweep',
                status: 'refused',
                reason: e.reason,
                duration_ms: Date.now() - t0,
              })
              warn('probe_refused', `${asset.identifier}: ${e.reason}`)
              evaluatedAll = false
              continue
            }
            const { data: run } = await ctx.deps.admin.from('sentinel_probe_runs').insert({
              organization_id: orgId,
              check_id: check.id,
              asset_id: asset.id,
              tier,
              target: asset.identifier,
              actor: 'sweep',
              status: 'ok',
              detail: { status: o.status, headers: Object.keys(o.headers).length },
              duration_ms: Date.now() - t0,
            }).select('id').single()
            slot.probeRunId = (run as Row | null)?.id as string | undefined
            misses = evalHttp(o, params as never)
          } else {
            const o = await connectScan(
              ctx.net,
              asset as unknown as GateAsset,
              proofs as unknown as Proof[],
              ctx.now,
            )
            const { data: run } = await ctx.deps.admin.from('sentinel_probe_runs').insert({
              organization_id: orgId,
              check_id: check.id,
              asset_id: asset.id,
              tier,
              target: asset.identifier,
              addresses: o.addresses,
              ports: o.ports,
              actor: 'sweep',
              status: o.addresses.length ? 'ok' : 'failed',
              detail: { open: o.open.map((p) => p.port) },
              duration_ms: Date.now() - t0,
            }).select('id').single()
            slot.probeRunId = (run as Row | null)?.id as string | undefined
            if (o.addresses.length === 0) throw new Error('no_proven_address_resolved')
            misses = evalPorts(o.open, (params.allowedPorts ?? []) as number[])
          }
        } else if (kind === 'dns_record') {
          if (asset.kind !== 'domain') continue
          misses = evalDns(
            String(params.assert ?? ''),
            (params.expected ?? []) as string[],
            await dnsLookup(ctx.deps.fetch, String(asset.identifier)),
          )
        } else if (kind === 'tls_cert') {
          if (asset.kind !== 'domain' && asset.kind !== 'service' && asset.kind !== 'deploy') {
            continue
          }
          const name = asset.kind === 'domain'
            ? String(asset.identifier)
            : new URL(String(asset.identifier)).hostname
          misses = evalTls(await ctCertificates(ctx.deps.fetch, name), params as never, ctx.now)
        } else if (kind === 'vuln_match') {
          const stack = (asset.stack ?? []) as {
            ecosystem: string
            name: string
            version?: string
          }[]
          const min = String(params.minSeverity || 'medium')
          misses = []
          for (const i of intelRows) {
            if (params.kevOnly && !i.exploited) continue
            if (rank(String(i.severity)) > rank(min)) continue
            const hit = vulnMatches(stack, (i.affects ?? []) as never)
            if (hit.length === 0) continue
            const m: Miss = {
              signature: `intel:${i.id}`,
              base: (i.exploited ? 'high' : i.severity) as Severity,
              titleEn: `${i.external_id}: ${String(i.title_en).slice(0, 160)}`,
              titleFr: `${i.external_id} : ${String(i.title_fr || i.title_en).slice(0, 160)}`,
              lineEn: `Declared ${
                hit.map((h) => `${h.name} ${h.version}`).join(', ')
              } is in the affected range.`,
              lineFr: `${
                hit.map((h) => `${h.name} ${h.version}`).join(', ')
              }, déclaré, est dans la plage touchée.`,
              observed: hit.map((h) => `${h.ecosystem}:${h.name}@${h.version}`).join(', '),
              expected: 'outside the affected range',
            }
            misses.push(m)
            intelFor.set(m.signature, i)
          }
        } else if (kind === 'hygiene') {
          misses = evalHygiene(
            String(params.assert ?? ''),
            String(asset.id),
            atts as never,
            ctx.now,
          )
        } else if (kind === 'attestation_due') {
          misses = evalAttestationDue(
            (atts as Row[]).filter((a) => a.asset_id === asset.id) as never,
            (params.claims ?? []) as string[],
            Number(params.warnDays ?? 14),
            ctx.now,
          )
        }
      } catch (e) {
        // A failed evaluation writes nothing, and resolves nothing.
        warn(
          'check_failed',
          `${check.id}/${asset.identifier}: ${e instanceof Error ? e.message : 'failed'}`,
        )
        evaluatedAll = false
        continue
      }
      if (misses === null) continue
      const seen = new Set<string>()
      for (const m of misses) {
        const i = intelFor.get(m.signature)
        const severity = severityFor({
          base: m.base,
          criticality: String(asset.criticality ?? 'standard'),
          floor: check.severity as string | null,
          exploited: i ? Boolean(i.exploited) : false,
        })
        seen.add(dedupeKey(kind, slot.assetId, m.signature))
        try {
          await file(ctx, { ...slot, intelId: i ? String(i.id) : null }, m, severity, existing, out)
        } catch {
          landed = false
        }
      }
      await resolve(ctx, slot, seen, existing, out)
    }
    out.checksEvaluated++
    // The clock advances once the writes landed (ENGINE.md, Evaluate).
    if (landed && evaluatedAll) {
      await ctx.deps.admin.from('sentinel_checks').update({
        last_evaluated_at: ctx.now.toISOString(),
      }).eq('id', check.id)
    }
  }

  // 3. Watch items against recent intel.
  try {
    const { data: watch } = await ctx.deps.admin.from('sentinel_watch').select('*').eq(
      'organization_id',
      orgId,
    )
    for (const w of (watch ?? []) as Row[]) {
      if (w.kind === 'domain_lookalike') continue
      const value = String(w.value).toLowerCase()
      for (const i of intelRows) {
        if (!i.published_at || ctx.now.getTime() - Date.parse(String(i.published_at)) > days(30)) {
          continue
        }
        if (rank(String(i.severity)) > rank(String(w.min_severity ?? 'medium'))) continue
        const text = `${i.title_en} ${i.summary} ${JSON.stringify(i.affects ?? [])}`.toLowerCase()
        if (!text.includes(value)) continue
        await file(
          ctx,
          { org: orgId, kind: 'vuln_match', assetId: null, checkId: null, intelId: String(i.id) },
          {
            signature: `watch:${w.id}:${i.id}`,
            base: (i.exploited ? 'high' : i.severity) as Severity,
            titleEn: `${i.external_id} mentions ${w.value}`,
            titleFr: `${i.external_id} mentionne ${w.value}`,
            lineEn: `An advisory names “${w.value}”, which you watch.`,
            lineFr: `Un avis nomme « ${w.value} », que vous surveillez.`,
            observed: String(i.external_id),
            expected: '',
          },
          severityFor({
            base: (i.exploited ? 'high' : i.severity) as Severity,
            exploited: Boolean(i.exploited),
          }),
          existing,
          out,
        )
      }
    }
  } catch {
    warn('watch_failed')
  }

  // 4. Suggestions: a proven domain with no certificate or mail check.
  try {
    for (
      const a of assets.filter((a) =>
        a.kind === 'domain' && a.verification === 'verified' && !a.archived_at
      )
    ) {
      for (const kind of ['tls_cert', 'dns_record']) {
        const covered = checks.some((c) =>
          c.kind === kind && scopeAssets((c.scope ?? {}) as never, [a] as never[]).length > 0
        )
        if (covered) continue
        const key = `check_add:${kind}:${a.id}`
        const { data: prior } = await ctx.deps.admin.from('sentinel_suggestions').select(
          'id, status, resolved_at',
        )
          .eq('organization_id', orgId).eq('dedupe_key', key)
        const quiet = ((prior ?? []) as Row[]).some((p) =>
          p.status === 'pending' ||
          (p.status === 'dismissed' &&
            ctx.now.getTime() - Date.parse(String(p.resolved_at)) < days(DISMISS_SUPPRESS_DAYS))
        )
        if (quiet) continue
        const tls = kind === 'tls_cert'
        await ctx.deps.admin.from('sentinel_suggestions').insert({
          organization_id: orgId,
          kind: 'check_add',
          dedupe_key: key,
          filed_by: 'sweep',
          title_en: tls
            ? `Watch ${a.identifier}’s certificate`
            : `Check ${a.identifier}’s mail records`,
          title_fr: tls
            ? `Surveiller le certificat de ${a.identifier}`
            : `Vérifier les enregistrements de courriel de ${a.identifier}`,
          payload: {
            kind,
            title: tls ? `Certificate: ${a.identifier}` : `DMARC: ${a.identifier}`,
            scope: { assetIds: [a.id] },
            params: tls ? { daysToExpiry: 30 } : { assert: 'dmarc_present' },
            cadence: 'daily',
            reason: 'coverage_gap',
          },
        })
      }
    }
  } catch {
    warn('suggestions_failed')
  }

  // 5. The compliance roll.
  let met = 0, gap = 0, total = 0, unassessed = 0
  try {
    const { data: controls } = await ctx.deps.admin.from('sentinel_controls').select('*')
    const states = await rows(ctx, 'sentinel_control_states', orgId)
    const open = [...existing.values()].filter((f) =>
      ['new', 'acknowledged', 'reopened'].includes(String(f.status))
    )
    for (const c of (controls ?? []) as Row[]) {
      const kinds = (c.evidence_kinds ?? []) as string[]
      if (kinds.length === 0) continue
      total++
      const evidence: Row[] = []
      let have = 0, contradicted = false
      for (const k of kinds) {
        const [type, what] = k.split(':')
        if (type === 'check') {
          const ran = checks.filter((ch) => ch.kind === what && ch.enabled && ch.last_evaluated_at)
          const bad = open.filter((f) => f.kind === what)
          if (bad.length) contradicted = true
          if (ran.length && !bad.length) {
            have++
            evidence.push(...ran.map((ch) => ({ kind: 'check', id: ch.id })))
          }
        } else if (type === 'attestation') {
          const cur = atts.filter((a) =>
            a.claim === what && Date.parse(String(a.attested_until)) > ctx.now.getTime()
          )
          if (cur.length) {
            have++
            evidence.push(...cur.map((a) => ({ kind: 'attestation', id: a.id })))
          }
        }
      }
      const rolled = contradicted
        ? 'gap'
        : have === kinds.length
        ? 'met'
        : have > 0
        ? 'partial'
        : 'unassessed'
      const prior = states.find((s) => s.control_id === c.id)
      const human = prior?.assessed_by === 'user' && prior.assessed_at &&
        ctx.now.getTime() - Date.parse(String(prior.assessed_at)) < days(180)
      // A person's assessment stands until its window lapses, unless the
      // evidence shows a gap.
      const status = human && rolled !== 'gap' ? String(prior!.status) : rolled
      if (status === 'met') met++
      if (status === 'gap') gap++
      if (status === 'unassessed') unassessed++
      const next = {
        status,
        evidence,
        assessed_by: human && rolled !== 'gap' ? 'user' : 'sweep',
        assessed_at: human ? prior!.assessed_at : ctx.now.toISOString(),
      }
      if (prior) {
        if (prior.status !== status && status === 'gap') {
          await file(
            ctx,
            { org: orgId, kind: 'control', assetId: null, checkId: null },
            {
              signature: `control:${c.id}:gap`,
              base: 'medium',
              titleEn: `Control gap: ${c.code} ${c.title_en}`,
              titleFr: `Écart de contrôle : ${c.code} ${c.title_fr}`,
              lineEn: 'An open finding contradicts this control.',
              lineFr: 'Un constat ouvert contredit ce contrôle.',
              observed: 'gap',
              expected: 'met',
            },
            'medium',
            existing,
            out,
          )
        }
        await ctx.deps.admin.from('sentinel_control_states').update(next).eq('id', prior.id)
      } else {
        await ctx.deps.admin.from('sentinel_control_states').insert({
          organization_id: orgId,
          control_id: c.id,
          ...next,
        })
      }
    }
  } catch {
    warn('compliance_failed')
  }

  // 6. Posture.
  try {
    const { data: now } = await ctx.deps.admin.from('sentinel_findings').select(
      'severity, kind, status',
    ).eq('organization_id', orgId)
    const open = ((now ?? []) as Row[]).filter((f) =>
      ['new', 'acknowledged', 'reopened'].includes(String(f.status))
    )
    const expired = atts.filter((a) =>
      Date.parse(String(a.attested_until)) <= ctx.now.getTime()
    ).length
    const mark = posture({
      open: open.map((f) => ({ severity: String(f.severity), kind: String(f.kind) })),
      expiredAttestations: expired,
      unassessedRequired: unassessed,
      controls: { met, gap, total },
    })
    const day = ctx.now.toISOString().slice(0, 10)
    const values = {
      score: mark.score,
      band: mark.band,
      components: mark.components,
      severity_counts: mark.severityCounts,
    }
    const { data: have } = await ctx.deps.admin.from('sentinel_posture_marks').select('id')
      .eq('organization_id', orgId).eq('mark_date', day).maybeSingle()
    if (have) {
      await ctx.deps.admin.from('sentinel_posture_marks').update(values).eq('id', (have as Row).id)
    } else {await ctx.deps.admin.from('sentinel_posture_marks').insert({
        organization_id: orgId,
        mark_date: day,
        ...values,
      })}
  } catch {
    warn('posture_failed')
  }

  // The run, and the heartbeat's alarm.
  try {
    const { data: last } = await ctx.deps.admin.from('sentinel_sweep_runs').select('started_at')
      .eq('organization_id', orgId).order('started_at', { ascending: false }).limit(1)
    const prev = ((last ?? []) as Row[])[0]
    if (prev && ctx.now.getTime() - Date.parse(String(prev.started_at)) > STALE_RUN_MS) {
      await file(
        ctx,
        { org: orgId, kind: 'alert', assetId: null, checkId: null },
        {
          signature: `sweep_overdue:${String(prev.started_at).slice(0, 10)}`,
          base: 'info',
          titleEn: 'The daily sweep was late',
          titleFr: 'La ronde quotidienne était en retard',
          lineEn: 'More than 26 hours passed between two runs.',
          lineFr: 'Plus de 26 heures se sont écoulées entre deux rondes.',
          observed: String(prev.started_at),
          expected: 'a run every day',
        },
        'info',
        existing,
        out,
      )
    }
    const status = !landed
      ? 'failed'
      : out.warnings.some((w) => w.code.endsWith('_failed'))
      ? 'partial'
      : 'ok'
    const { data: run } = await ctx.deps.admin.from('sentinel_sweep_runs').insert({
      organization_id: orgId,
      trigger: opts.trigger,
      started_at: ctx.now.toISOString(),
      checks_evaluated: out.checksEvaluated,
      findings_new: out.findingsNew,
      findings_resolved: out.findingsResolved,
      warning_details: out.warnings,
      duration_ms: Date.now() - started,
      status,
      summary: out.checksEvaluated === 0 ? 'nothing due' : `${out.checksEvaluated} checks`,
    }).select('id').single()
    out.runId = ((run ?? {}) as Row).id as string ?? null
  } catch {
    // The run row is the evidence; without it the next sweep retries.
  }
  return out
}

/** The scheduled sweep: ingest once, then every organization, then the
    heartbeat row and organizations whose deletion came due. */
export async function runAll(ctx: SweepCtx): Promise<{ organizations: number; warnings: number }> {
  const warnings = await ingest(ctx)
  const { data: orgs } = await ctx.deps.admin.from('organizations').select(
    'id, scan_max_tier, deletion_requested_at',
  )
  let n = 0
  for (const org of ((orgs ?? []) as Row[]).filter((o) => !o.deletion_requested_at)) {
    try {
      await runOrg(ctx, org, { forced: false, trigger: 'schedule' })
      n++
    } catch {
      warnings.push({ code: 'org_failed', detail: String(org.id) })
    }
  }
  try {
    await ctx.deps.admin.rpc('sentinel_purge_deleted_orgs', {})
  } catch {
    warnings.push({ code: 'purge_failed' })
  }
  await ctx.deps.admin.from('sentinel_sweep_runs').insert({
    organization_id: null,
    trigger: 'schedule',
    started_at: ctx.now.toISOString(),
    warning_details: warnings,
    status: warnings.length ? 'partial' : 'ok',
    summary: n === 0 ? 'sweep — nothing due' : `sweep — ${n} organizations`,
  })
  return { organizations: n, warnings: warnings.length }
}
