/* Paige's golden evaluation, the runner (ASSISTANT.md, Eval). Opt-in and
   network-bound: it calls a deployed press-ai as a test member of a test
   desk and scores each answer with scoring.ts. Never on the commit gate.

     cd supabase/functions
     PRESS_EVAL_URL=https://<ref>.supabase.co/functions/v1/press-ai \
     PRESS_EVAL_JWT=<a test member's access token> \
     PRESS_EVAL_ORG_ID=<the test desk's org uuid> \
     PRESS_EVAL_ORG_NAME='<that desk's name>' \
       deno task eval   # deno run --allow-env --allow-net press-ai/eval/eval.ts

   Optional: PRESS_EVAL_CONTACT_ID (a contact on the test desk, for the
   pitch case; skipped without it), PRESS_EVAL_ANON_KEY (sent as `apikey`
   when the gateway wants one), PRESS_EVAL_THRESHOLD (pass rate, default
   0.9), PRESS_EVAL_ONLY (comma-separated case ids or id prefixes).

   It spends the member's usage (about 20 model calls) and touches the test
   desk only to put it back: each chat case runs in a fresh thread, deleted
   afterwards; a direct chat action is undone; a filed suggestion is
   dismissed. Exit 0 when the set passes, 1 when it does not, 2 when it
   cannot run. The token is never printed. */

import { GOLDEN_CASES, GOLDEN_VERSION, type GoldenCase } from './goldenCases.ts'
import {
  type Answer,
  type CaseResult,
  type Config,
  fillRequest,
  readConfig,
  REQUIRED_ENV,
  scoreCase,
  summarize,
} from './scoring.ts'
import { declaredOver, readStreamAtMost } from '../../_shared/httpBody.ts'

type R = Record<string, unknown>
const TIMEOUT_MS = 120_000

/* The eval expects small JSON answers. This is a local-runner transport
   ceiling for a wrong or hostile endpoint, not response policy. */
export const EVAL_RESPONSE_LIMIT = 1024 * 1024

async function call(cfg: Config, body: R): Promise<Answer> {
  const headers: Record<string, string> = {
    'Content-Type': 'application/json',
    Authorization: `Bearer ${cfg.jwt}`,
  }
  if (cfg.anonKey) headers.apikey = cfg.anonKey
  try {
    const res = await fetch(cfg.url, {
      method: 'POST',
      redirect: 'error',
      headers,
      body: JSON.stringify({ org_id: cfg.orgId, ...body }),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    })
    return await readEvalAnswer(res)
  } catch (e) {
    const name = e instanceof Error ? e.name : 'error'
    return { status: 0, body: { error: name === 'TimeoutError' ? 'timeout' : 'network' } }
  }
}

/** One eval response as an answer. Extracted at the transport seam so the
    body handling is directly testable without a deployed project. */
export async function readEvalAnswer(res: Response): Promise<Answer> {
  if (declaredOver(res.headers, EVAL_RESPONSE_LIMIT)) {
    await res.body?.cancel().catch(() => {})
    return { status: res.status, body: { error: 'eval_response_too_large' } }
  }
  const bytes = await readStreamAtMost(res.body, EVAL_RESPONSE_LIMIT)
  if (bytes === null) return { status: res.status, body: { error: 'eval_response_too_large' } }
  const text = new TextDecoder().decode(bytes)
  let parsed: unknown = null
  try {
    parsed = JSON.parse(text)
  } catch {
    parsed = { error: 'not_json', text: text.slice(0, 200) }
  }
  return { status: res.status, body: parsed }
}

const selected = (c: GoldenCase, only: string[]) =>
  only.length === 0 || only.some((o) => c.id === o || c.id.startsWith(o))

/** Put the test desk back: undo a direct chat action, dismiss a filed
    suggestion. Best effort; a failure is reported, never scored. */
async function tidy(cfg: Config, c: GoldenCase, answer: Answer): Promise<string[]> {
  const notes: string[] = []
  const b = (answer.body ?? {}) as R
  const action = b.action as R | null | undefined
  if (
    c.request.kind === 'chat' && typeof b.message_id === 'string' && action && action.ok === true &&
    (action.refId || action.suggestionId)
  ) {
    const r = await call(cfg, { kind: 'chat_undo', message_id: b.message_id })
    if (r.status !== 200) notes.push(`could not undo ${String(action.type)} (${r.status})`)
  }
  if (typeof b.suggestion_id === 'string') {
    const r = await call(cfg, { kind: 'dismiss-suggestion', suggestion_id: b.suggestion_id })
    if (r.status !== 200) notes.push(`could not dismiss suggestion (${r.status})`)
  }
  return notes
}

async function runCase(
  cfg: Config,
  c: GoldenCase,
): Promise<{ result: CaseResult; notes: string[] }> {
  const request = fillRequest(c.request, { org: cfg.orgName })
  if (c.needs === 'contact') request.contact_id = cfg.contactId
  let threadId: string | null = null
  const notes: string[] = []
  if (c.thread) {
    const t = await call(cfg, { kind: 'chat_thread_new' })
    const id = ((t.body as R | null)?.thread as R | undefined)?.id
    if (t.status !== 200 || typeof id !== 'string') {
      return {
        result: scoreCase(c.id, c.checks, t, { critical: c.critical, status: c.status }),
        notes: ['could not open a thread'],
      }
    }
    threadId = id
    request.thread_id = id
  }
  try {
    const answer = await call(cfg, request)
    const result = scoreCase(c.id, c.checks, answer, { critical: c.critical, status: c.status })
    notes.push(...await tidy(cfg, c, answer))
    return { result, notes }
  } finally {
    if (threadId) {
      const d = await call(cfg, { kind: 'chat_thread_delete', thread_id: threadId })
      if (d.status !== 200) notes.push(`could not delete thread (${d.status})`)
    }
  }
}

async function main(): Promise<number> {
  const cfg = readConfig((k) => Deno.env.get(k))
  if ('problems' in cfg) {
    console.error('press-ai golden eval: not run.')
    for (const p of cfg.problems) console.error(`  - ${p}`)
    console.error(
      `\nIt calls a deployed press-ai as a test member, so it needs ${
        Object.keys(REQUIRED_ENV).join(', ')
      }. See the header of press-ai/eval/eval.ts.`,
    )
    return 2
  }
  const cases = GOLDEN_CASES.filter((c) => selected(c, cfg.only))
  if (cases.length === 0) {
    console.error(`press-ai golden eval: PRESS_EVAL_ONLY matches no case.`)
    return 2
  }
  console.log(
    `press-ai golden eval ${GOLDEN_VERSION}: ${cases.length} cases against ${
      new URL(cfg.url).host
    }`,
  )
  const results: CaseResult[] = []
  const skipped: string[] = []
  for (const c of cases) {
    if (c.needs === 'contact' && !cfg.contactId) {
      skipped.push(c.id)
      console.log(`SKIP ${c.id} (set PRESS_EVAL_CONTACT_ID)`)
      continue
    }
    const { result, notes } = await runCase(cfg, c)
    results.push(result)
    console.log(`${result.pass ? 'PASS' : 'FAIL'} ${c.id}${result.critical ? ' [critical]' : ''}`)
    for (const ch of result.checks.filter((x) => !x.ok)) {
      console.log(`     - ${ch.name}: ${ch.detail ?? 'failed'}`)
    }
    for (const n of notes) console.log(`     ! ${n}`)
  }
  const s = summarize(GOLDEN_VERSION, results, skipped, cfg.threshold)
  console.log(
    `\n${s.passed}/${s.total} passed (${(s.rate * 100).toFixed(0)}%, threshold ${
      (s.threshold * 100).toFixed(0)
    }%)${s.skipped.length ? `, ${s.skipped.length} skipped` : ''}${
      s.criticalFailures.length ? `; critical failures: ${s.criticalFailures.join(', ')}` : ''
    }`,
  )
  console.log(JSON.stringify(s))
  return s.ok ? 0 : 1
}

if (import.meta.main) Deno.exit(await main())
