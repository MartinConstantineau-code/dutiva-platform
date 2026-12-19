#!/usr/bin/env node
/**
 * test:db — apply every migration to a scratch Postgres and run the
 * supabase/tests/*.test.sql suites.
 *
 * Two ways to run:
 *   PGHOST/PGPORT/... set — use that server (CI: the postgres service).
 *   initdb/pg_ctl on PATH (PG_BIN) — spin up a throwaway local cluster.
 *
 * On a stock Postgres the runner applies local_shims.sql for the
 * Supabase surface (auth, storage, vault, cron, net, realtime, default
 * privileges) and rewrites the two things plain Postgres cannot supply:
 * the vector extension's `vector(N)` type becomes float8[] (the suites
 * never exercise distance math), and `create extension` lines for
 * vector/pg_cron/pg_net drop out. On the real supabase/postgres image
 * neither is needed and neither happens.
 *
 * Nothing here touches a real project.
 */
import { execFile, execFileSync } from 'node:child_process'
import { promisify } from 'node:util'
import { existsSync, mkdtempSync, readdirSync, readFileSync, writeFileSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const execFileAsync = promisify(execFile)

const repo = fileURLToPath(new URL('..', import.meta.url))
const migrationsDir = join(repo, 'supabase', 'migrations')
const testsDir = join(repo, 'supabase', 'tests')

const PGBIN = process.env.PG_BIN ?? ''
const bin = (name) => join(PGBIN, name)

const env = { ...process.env }
let dataDir = null
const port = env.PGPORT ?? '55433'
let ownServer = false

function run(cmd, args, opts = {}) {
  return execFileSync(cmd, args, { stdio: ['ignore', 'pipe', 'inherit'], env, ...opts })
}

function psql(file) {
  run(bin('psql'), [
    '-h',
    env.PGHOST ?? '127.0.0.1',
    '-p',
    String(port),
    '-U',
    env.PGUSER ?? 'postgres',
    '-v',
    'ON_ERROR_STOP=1',
    '-f',
    file,
  ])
}

function psqlQuiet(sql) {
  return execFileSync(
    bin('psql'),
    [
      '-h',
      env.PGHOST ?? '127.0.0.1',
      '-p',
      String(port),
      '-U',
      env.PGUSER ?? 'postgres',
      '-tAX',
      '-c',
      sql,
    ],
    { env, encoding: 'utf8' },
  ).trim()
}

function psqlFileAsync(file) {
  return execFileAsync(
    bin('psql'),
    [
      '-h',
      env.PGHOST ?? '127.0.0.1',
      '-p',
      String(port),
      '-U',
      env.PGUSER ?? 'postgres',
      '-tAX',
      '-v',
      'ON_ERROR_STOP=1',
      '-f',
      file,
    ],
    { env, encoding: 'utf8', maxBuffer: 1024 * 1024 },
  )
}

function wait(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms))
}

if (!env.PGHOST) {
  dataDir = mkdtempSync(join(tmpdir(), 'dbtest-'))
  run(bin('initdb'), ['-D', dataDir, '-U', 'postgres', '-E', 'UTF8', '--locale=C'], {
    stdio: 'ignore',
  })
  run(bin('pg_ctl'), ['-D', dataDir, '-o', `-p ${port} -k /tmp`, '-w', 'start'], {
    stdio: 'ignore',
  })
  ownServer = true
}

let rewriteDir = null
try {
  const hasAuth = psqlQuiet(
    "select count(*) from information_schema.tables where table_schema='auth' and table_name='users'",
  )
  const local = hasAuth === '0'
  if (local) {
    psql(join(testsDir, 'local_shims.sql'))
  }

  // Where vector/pg_cron/pg_net are real, everything applies as written.
  const localRewrite = (body) =>
    body
      .replaceAll(/create extension if not exists (vector|pg_cron|pg_net)\s*;/gi, '-- $&')
      .replaceAll(/\bvector\s*\(\s*\d+\s*\)/g, 'float8[]')
      .replaceAll(/::\s*vector\b/g, '::float8[]')
      .replaceAll(/using hnsw \((\w+) vector_cosine_ops\)/gi, 'using gin ($1)')
      // Any vector left now is the type itself (bare args, drops,
      // casts); word-boundary keeps tsvector and prose fragments safe
      // enough for a test-only rewrite.
      .replaceAll(/\bvector\b/g, 'float8[]')

  let dir = migrationsDir
  let testDir = testsDir
  if (local) {
    rewriteDir = mkdtempSync(join(tmpdir(), 'dbtest-sql-'))
    for (const f of readdirSync(migrationsDir).filter((f) => f.endsWith('.sql'))) {
      writeFileSync(join(rewriteDir, f), localRewrite(readFileSync(join(migrationsDir, f), 'utf8')))
    }
    dir = rewriteDir
    for (const f of readdirSync(testsDir).filter((f) => f.endsWith('.test.sql'))) {
      writeFileSync(join(rewriteDir, f), localRewrite(readFileSync(join(testsDir, f), 'utf8')))
    }
    testDir = rewriteDir
  }

  for (const f of readdirSync(dir)
    .filter((f) => f.endsWith('.sql') && !f.endsWith('.test.sql'))
    .sort()) {
    const cutoverFixture = join(testsDir, 'memory_consent_cutover_fixture.sql')
    const cutoverVerify = join(testsDir, 'memory_consent_cutover_verify.sql')
    if (f === '20261207000000_portal_memory_consent_v2.sql' && existsSync(cutoverFixture)) {
      process.stdout.write('loading memory consent cutover fixture\n')
      psql(cutoverFixture)
    }
    process.stdout.write(`applying ${f}\n`)
    psql(join(dir, f))
    if (f === '20261207000000_portal_memory_consent_v2.sql' && existsSync(cutoverVerify)) {
      process.stdout.write('running memory consent cutover verification\n')
      psql(cutoverVerify)
    }
  }

  for (const f of readdirSync(testDir)
    .filter((f) => f.endsWith('.test.sql'))
    .sort()) {
    process.stdout.write(`running ${f}\n`)
    psql(join(testDir, f))
  }
  // A writer in another database session commits while erasure is waiting
  // for the journal table lock. The purge must include that row: the race
  // is exactly the old gap between the row purge and the auth-user delete.
  psql(join(testsDir, 'erasure_race_setup.sql'))
  const eraseWriter = psqlFileAsync(join(testsDir, 'erasure_race_writer.sql'))
  await wait(150)
  const eraseResult = psqlFileAsync(join(testsDir, 'erasure_race_erase.sql'))
  await Promise.all([eraseWriter, eraseResult])
  const eraseRemaining = psqlQuiet(
    "select (select count(*) from public.portal_journal_entries " +
      "where user_id = '00000000-0000-4000-8000-00000000e711') || '|' || " +
      "(select count(*) from auth.users where id = '00000000-0000-4000-8000-00000000e711') || '|' || " +
      "(select count(*) from public.portal_erasure_cleanups where erased_user_id = '00000000-0000-4000-8000-00000000e711')",
  )
  if (eraseRemaining !== '0|0|1') {
    throw new Error(`atomic erasure race failed: ${eraseRemaining}`)
  }
  process.stdout.write('atomic erasure concurrency passed\n')

  // Two independent database sessions race the same positive grant. The
  // account/row locks serialize them; the second observes the advanced
  // revision and is recorded stale rather than restoring authorization.
  psql(join(testsDir, 'memory_consent_v2_concurrency_setup.sql'))
  const raceA = psqlFileAsync(join(testsDir, 'memory_consent_v2_race_a.sql'))
  await wait(150)
  const raceB = psqlFileAsync(join(testsDir, 'memory_consent_v2_race_b.sql'))
  const [aOut, bOut] = await Promise.all([raceA, raceB])
  const aResult = aOut.stdout
    .split(/\s+/)
    .find((x) => ['ok', 'stale', 'denied', 'not_found'].includes(x))
  const bResult = bOut.stdout
    .split(/\s+/)
    .find((x) => ['ok', 'stale', 'denied', 'not_found'].includes(x))
  const finalState = psqlQuiet(
    "select assistant_consent_at is not null || '|' || consent_revision " +
      "from public.portal_memory_items where id = '19191919-1919-4919-8919-191919191919'",
  )
  const receiptResults = psqlQuiet(
    "select string_agg(result, ',' order by operation_id) from public.portal_memory_consent_receipts " +
      "where user_id = '99999999-9999-4999-8999-999999999999'",
  )
  if (
    aResult !== 'ok' ||
    bResult !== 'stale' ||
    finalState !== 'true|1' ||
    receiptResults !== 'ok,stale'
  ) {
    throw new Error(
      `memory consent race failed: a=${aResult} b=${bResult} state=${finalState} receipts=${receiptResults}`,
    )
  }
  process.stdout.write('memory consent v2 concurrency passed\n')

  // Two independent database sessions race the same generated-speech
  // permit. The row lock and conditional one-use consumption make exactly
  // one win; the loser reads `replayed`, never a second upstream dispatch.
  psql(join(testsDir, 'voice_permit_race_setup.sql'))
  const voiceA = psqlFileAsync(join(testsDir, 'voice_permit_race_a.sql'))
  await wait(150)
  const voiceB = psqlFileAsync(join(testsDir, 'voice_permit_race_b.sql'))
  const [voiceAOut, voiceBOut] = await Promise.all([voiceA, voiceB])
  const voiceAResult = voiceAOut.stdout
    .split(/\s+/)
    .find((x) =>
      ['ok', 'replayed', 'expired', 'mismatch', 'stale_consent', 'not_entitled'].includes(x),
    )
  const voiceBResult = voiceBOut.stdout
    .split(/\s+/)
    .find((x) =>
      ['ok', 'replayed', 'expired', 'mismatch', 'stale_consent', 'not_entitled'].includes(x),
    )
  const voiceFinal = psqlQuiet(
    "select status from public.portal_voice_permits where id = '78787878-7878-4878-8878-787878787878'",
  )
  if (voiceAResult !== 'ok' || voiceBResult !== 'replayed' || voiceFinal !== 'consumed') {
    throw new Error(
      `voice permit race failed: a=${voiceAResult} b=${voiceBResult} state=${voiceFinal}`,
    )
  }
  process.stdout.write('voice permit concurrency passed\n')

  // Two independent database sessions act as two devices. A test-only pause
  // trigger widens the admission window without changing facts. First they
  // retry exactly the same operation in flight; then distinct edits race with
  // skewed caller stamps; finally a delete races an update. The assertions
  // are ordering-independent but forbid resurrection or a partial tombstone.
  psql(join(testsDir, 'journal_sync_race_setup.sql'))
  const journalA = psqlFileAsync(join(testsDir, 'journal_sync_race_a.sql'))
  const journalB = psqlFileAsync(join(testsDir, 'journal_sync_race_b.sql'))
  const [journalAOut, journalBOut] = await Promise.all([journalA, journalB])

  // Guide operations share the receipt ledger but had no operation lock before
  // exact receipts. Race them as freshly started sessions so receipt lookup and
  // insertion overlap without relying on the preceding journal timing.
  const guideA = psqlFileAsync(join(testsDir, 'guide_receipt_race_a.sql'))
  const guideB = psqlFileAsync(join(testsDir, 'guide_receipt_race_b.sql'))
  await Promise.all([guideA, guideB])

  const sameA = journalAOut.stdout.trim().split(/\n/).find((line) => line.startsWith('{'))
  const sameB = journalBOut.stdout.trim().split(/\n/).find((line) => line.startsWith('{'))
  if (!sameA || sameA !== sameB) {
    throw new Error(`journal same-operation race returned different receipts: ${sameA} vs ${sameB}`)
  }
  const sameState = psqlQuiet(
    "select (select count(*) from public.portal_journal_entries where id = '00000000-0000-4000-8000-000000000311' and body = 'race-same-operation') || '|' || " +
      "(select count(*) from public.portal_member_sync_operations where user_id = '00000000-0000-4000-8000-0000000000c1' and operation_id = '10000000-0000-4000-8000-0000000003a1')",
  )
  if (sameState !== '1|1') {
    throw new Error(`journal same-operation race state failed: ${sameState}`)
  }

  const distinctState = psqlQuiet(
    "select (select body || '|' || sync_revision from public.portal_journal_entries where id = '00000000-0000-4000-8000-000000000312') || '|' || " +
      "(select count(*) from public.portal_member_sync_operations where user_id = '00000000-0000-4000-8000-0000000000c1' and row_id = '00000000-0000-4000-8000-000000000312') || '|' || " +
      "(select max((result->>'revision')::bigint) from public.portal_member_sync_operations where user_id = '00000000-0000-4000-8000-0000000000c1' and row_id = '00000000-0000-4000-8000-000000000312')",
  )
  const distinctMatch = /^(race-device-[ab])\|(\d+)\|2\|(\d+)$/.exec(distinctState)
  if (!distinctMatch || distinctMatch[2] !== distinctMatch[3]) {
    throw new Error(`journal concurrent-device ordering failed: ${distinctState}`)
  }

  const deleteState = psqlQuiet(
    "select (select count(*) from public.portal_journal_entries where id = '00000000-0000-4000-8000-000000000313') || '|' || " +
      "(select count(*) from public.portal_sync_tombstones where user_id = '00000000-0000-4000-8000-0000000000c1' and row_id = '00000000-0000-4000-8000-000000000313') || '|' || " +
      "(select count(*) from public.portal_member_sync_operations where user_id = '00000000-0000-4000-8000-0000000000c1' and operation_id = '10000000-0000-4000-8000-0000000003a3') || '|' || " +
      "(select coalesce(max((result->>'revision')::bigint), 0) from public.portal_member_sync_operations where user_id = '00000000-0000-4000-8000-0000000000c1' and operation_id = '10000000-0000-4000-8000-0000000003a3') || '|' || " +
      "(select coalesce(max((result->>'revision')::bigint), 0) from public.portal_member_sync_operations where user_id = '00000000-0000-4000-8000-0000000000c1' and operation_id = '10000000-0000-4000-8000-0000000003b3')",
  )
  const deleteMatch = /^(\d+)\|(\d+)\|(\d+)\|(\d+)\|(\d+)$/.exec(deleteState)
  if (
    !deleteMatch ||
    deleteMatch[1] !== '0' ||
    deleteMatch[2] !== '1' ||
    deleteMatch[3] !== '1' ||
    BigInt(deleteMatch[4]) <= BigInt(deleteMatch[5])
  ) {
    throw new Error(`journal delete/update atomicity failed: ${deleteState}`)
  }

  const guideReceiptState = psqlQuiet(
    "select (select count(*) from public.portal_member_sync_operations where user_id = '00000000-0000-4000-8000-0000000000c1' and operation_id = '10000000-0000-4000-8000-0000000003c1') || '|' || " +
      "(select count(*) from public.portal_guide_sections where user_id = '00000000-0000-4000-8000-0000000000c1' and section = 's1' and mira_shared_at = '2026-01-01T00:00:00Z'::timestamptz)",
  )
  if (guideReceiptState !== '1|1') {
    throw new Error(`guide same-operation race state failed: ${guideReceiptState}`)
  }
  process.stdout.write('journal and guide server-ordered sync concurrency passed\n')
  process.stdout.write('test:db passed\n')
} finally {
  if (ownServer) {
    try {
      run(bin('pg_ctl'), ['-D', dataDir, '-m', 'immediate', 'stop'], { stdio: 'ignore' })
    } catch {}
    try {
      rmSync(dataDir, { recursive: true, force: true })
    } catch {}
  }
  if (rewriteDir) {
    try {
      rmSync(rewriteDir, { recursive: true, force: true })
    } catch {}
  }
}
