#!/usr/bin/env node
/**
 * test:rls — apply every migration to a scratch Postgres and run the
 * RLS enumeration suite (supabase/tests/rls_enumeration.sql).
 *
 * Two ways to run:
 *   PGHOST/PGPORT/... set — use that server (CI: the supabase/postgres
 *     service; the auth schema is real there, so local_shims.sql is
 *     skipped when `auth.users` already exists).
 *   initdb/pg_ctl on PATH (PG_BIN) — spin up a throwaway local cluster.
 *
 * Nothing here touches a real project.
 */
import { execFile, execFileSync, spawn } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, readdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";

const execFileAsync = promisify(execFile);

const repo = fileURLToPath(new URL("..", import.meta.url));
const migrationsDir = join(repo, "supabase", "migrations");
const testsDir = join(repo, "supabase", "tests");

const PGBIN = process.env.PG_BIN ?? "";
const bin = (name) => (PGBIN ? join(PGBIN, name) : name);

const env = { ...process.env };
let dataDir = null;
let port = env.PGPORT ?? "55433";
let ownServer = false;

function run(cmd, args, opts = {}) {
  return execFileSync(cmd, args, { stdio: ["ignore", "pipe", "inherit"], env, ...opts });
}

function psql(file) {
  run(bin("psql"), [
    "-h",
    env.PGHOST ?? "127.0.0.1",
    "-p",
    String(port),
    "-U",
    env.PGUSER ?? "postgres",
    "-v",
    "ON_ERROR_STOP=1",
    "-f",
    file,
  ]);
}

function psqlQuiet(sql) {
  return execFileSync(
    bin("psql"),
    [
      "-h",
      env.PGHOST ?? "127.0.0.1",
      "-p",
      String(port),
      "-U",
      env.PGUSER ?? "postgres",
      "-tAX",
      "-c",
      sql,
    ],
    { env, encoding: "utf8" },
  ).trim();
}

function psqlFileAsync(file) {
  return execFileAsync(
    bin("psql"),
    [
      "-h",
      env.PGHOST ?? "127.0.0.1",
      "-p",
      String(port),
      "-U",
      env.PGUSER ?? "postgres",
      "-tAX",
      "-v",
      "ON_ERROR_STOP=1",
      "-f",
      file,
    ],
    { env, encoding: "utf8", maxBuffer: 1024 * 1024 },
  );
}

function psqlDeferred(file) {
  const child = spawn(
    bin("psql"),
    [
      "-h",
      env.PGHOST ?? "127.0.0.1",
      "-p",
      String(port),
      "-U",
      env.PGUSER ?? "postgres",
      "-tAX",
      "-v",
      "ON_ERROR_STOP=1",
    ],
    { env, stdio: ["pipe", "pipe", "inherit"] },
  );
  let stdout = "";
  child.stdout.setEncoding("utf8");
  child.stdout.on("data", (part) => {
    stdout += part;
  });
  const done = new Promise((resolve, reject) => {
    child.on("error", reject);
    child.on("close", (code) => {
      if (code === 0) resolve({ stdout });
      else reject(new Error(`deferred psql exited ${code}: ${file}`));
    });
  });
  return {
    run() {
      child.stdin.write(readFileSync(file, "utf8"));
      child.stdin.end();
      return done;
    },
    stop() {
      child.stdin.destroy();
      child.kill("SIGTERM");
    },
  };
}

function wait(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

// 1. A database to work against.
if (!env.PGHOST) {
  dataDir = mkdtempSync(join(tmpdir(), "rlstest-"));
  run(bin("initdb"), ["-D", dataDir, "-U", "postgres", "-E", "UTF8", "--locale=C"], {
    stdio: "ignore",
  });
  run(bin("pg_ctl"), ["-D", dataDir, "-o", `-p ${port} -k ${dataDir}`, "-w", "start"], {
    stdio: "ignore",
  });
  ownServer = true;
}

try {
  // 2. A CI service can still be starting when the job shell begins.
  for (let attempt = 0; attempt < 30; attempt++) {
    try {
      psqlQuiet("select 1");
      break;
    } catch (e) {
      if (attempt === 29) throw e;
      Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 1000);
    }
  }

  // 3. Shims only where the auth schema is not real (local stock Postgres).
  const hasAuth = psqlQuiet(
    "select count(*) from information_schema.tables where table_schema='auth' and table_name='users'",
  );
  if (hasAuth === "0") {
    psql(join(testsDir, "local_shims.sql"));
  }

  // 4. Every migration, in order. Memory consent v2 is also verified
  // against rows that existed before that migration, not only an empty schema.
  for (const f of readdirSync(migrationsDir)
    .filter((f) => f.endsWith(".sql"))
    .sort()) {
    const cutoverFixture = join(testsDir, "memory_consent_cutover_fixture.sql");
    const cutoverVerify = join(testsDir, "memory_consent_cutover_verify.sql");
    if (f === "0041_memory_consent_v2.sql" && existsSync(cutoverFixture)) {
      process.stdout.write("loading memory consent cutover fixture\n");
      psql(cutoverFixture);
    }
    const cashFixture = join(testsDir, "cash_amount_cutover_fixture.sql");
    const cashVerify = join(testsDir, "cash_amount_cutover_verify.sql");
    const positionFixture = join(testsDir, "position_numeric_cutover_fixture.sql");
    const positionVerify = join(testsDir, "position_numeric_cutover_verify.sql");
    if (f === "0072_member_cash_amount_bounds.sql" && existsSync(cashFixture)) {
      process.stdout.write("loading cash amount cutover fixture\n");
      psql(cashFixture);
    }
    if (f === "0073_split_position_bounds.sql" && existsSync(positionFixture)) {
      process.stdout.write("loading position numeric cutover fixture\n");
      psql(positionFixture);
    }
    process.stdout.write(`applying ${f}\n`);
    psql(join(migrationsDir, f));
    if (f === "0041_memory_consent_v2.sql" && existsSync(cutoverVerify)) {
      process.stdout.write("running memory consent cutover verification\n");
      psql(cutoverVerify);
    }
    if (f === "0072_member_cash_amount_bounds.sql" && existsSync(cashVerify)) {
      process.stdout.write("running cash amount cutover verification\n");
      psql(cashVerify);
    }
    if (f === "0073_split_position_bounds.sql" && existsSync(positionVerify)) {
      process.stdout.write("running position numeric cutover verification\n");
      psql(positionVerify);
    }
  }

  // 5. The enumeration suite.
  psql(join(testsDir, "rls_enumeration.sql"));

  // 5a. Internal-tier calls/ideas require the current confirmed server
  // identity, never only a stale bearer email claim.
  psql(join(testsDir, "internal_tier_confirmation_test.sql"));

  // 6. The annual export RPC: complete beyond the old page size,
  // member-scoped under RLS, exact at the client boundary.
  psql(join(testsDir, "realized_export_test.sql"));
  process.stdout.write("realized export regression passed\n");

  // 6a. The same RPC refuses the 100,001st matching fill inside the database
  // while exactly 100,000 rows still export. Between those boundary checks a
  // concurrent writer commits only after a second export is active. Because
  // the function is stable, both of its internal passes must keep the calling
  // query's snapshot: the active export returns exactly the original 100,000
  // rows even though the committed write is visible to later queries.
  psql(join(testsDir, "realized_export_cap_setup.sql"));
  psql(join(testsDir, "realized_export_cap_boundary.sql"));
  const deferredWriter = psqlDeferred(
    join(testsDir, "realized_export_snapshot_writer.sql"),
  );
  const exportQuery = psqlFileAsync(
    join(testsDir, "realized_export_snapshot_query.sql"),
  );
  let exportActive = "0";
  for (let attempt = 0; attempt < 100 && exportActive !== "1"; attempt++) {
    exportActive = psqlQuiet(
      "select case when count(*) > 0 then 1 else 0 end from pg_stat_activity " +
        "where pid <> pg_backend_pid() and state = 'active' " +
        "and query ilike '%invest_realized_fills_export%'",
    );
    if (exportActive !== "1") await wait(25);
  }
  if (exportActive !== "1") {
    deferredWriter.stop();
    throw new Error("realized export snapshot query did not start");
  }
  const writerDone = deferredWriter.run();
  const [exportResult] = await Promise.all([exportQuery, writerDone]);
  const exportCounts = exportResult.stdout
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => /^\d+$/.test(line));
  if (exportCounts.length !== 1 || exportCounts[0] !== "100000") {
    throw new Error(
      `concurrent realized export was not snapshot-consistent: ${exportResult.stdout}`,
    );
  }
  psql(join(testsDir, "realized_export_cap_refusal.sql"));
  process.stdout.write("realized export cap/snapshot concurrency regression passed\n");

  // 7. Server-ordered row replication: replay, atomic tombstones, caller-clock
  // rejection, malformed-write atomicity, tenant isolation and access gates.
  psql(join(testsDir, "row_sync_server_order_test.sql"));

  // Independent delete and upsert operations for one row must serialize into
  // one server admission order. The test trigger only stretches the moment
  // after the upsert locks a pre-existing tombstone for retirement; it never
  // changes either write's facts.
  psql(join(testsDir, "row_sync_delete_upsert_race_setup.sql"));
  const rowUpsert = psqlFileAsync(join(testsDir, "row_sync_delete_upsert_race_upsert.sql"));
  let rowUpsertPaused = "0";
  for (let attempt = 0; attempt < 100 && rowUpsertPaused !== "1"; attempt++) {
    rowUpsertPaused = psqlQuiet(
      "select case when count(*) > 0 then 1 else 0 end from pg_stat_activity " +
        "where pid <> pg_backend_pid() and wait_event_type = 'Timeout' " +
        "and query like '%88888888-0000-4000-8000-0000000000a1%'",
    );
    if (rowUpsertPaused !== "1") await wait(10);
  }
  if (rowUpsertPaused !== "1") {
    throw new Error("row sync delete/upsert race upsert did not reach its timed overlap");
  }
  const rowDelete = psqlFileAsync(join(testsDir, "row_sync_delete_upsert_race_delete.sql"));
  await Promise.all([rowUpsert, rowDelete]);

  const directInsert = psqlFileAsync(join(testsDir, "row_sync_delete_upsert_race_direct_insert.sql"));
  let directInsertPaused = "0";
  for (let attempt = 0; attempt < 100 && directInsertPaused !== "1"; attempt++) {
    directInsertPaused = psqlQuiet(
      "select case when count(*) > 0 then 1 else 0 end from pg_stat_activity " +
        "where pid <> pg_backend_pid() and wait_event_type = 'Timeout' " +
        "and query like '%79797979-7979-4979-8979-797979797979%'",
    );
    if (directInsertPaused !== "1") await wait(10);
  }
  if (directInsertPaused !== "1") {
    throw new Error("row sync direct-insert/delete race insert did not reach its timed overlap");
  }
  const directDelete = psqlFileAsync(join(testsDir, "row_sync_delete_upsert_race_delete_direct.sql"));
  await Promise.all([directInsert, directDelete]);

  const legacyDelete = psqlFileAsync(join(testsDir, "row_sync_delete_upsert_race_direct_delete_existing.sql"));
  let legacyDeletePaused = "0";
  for (let attempt = 0; attempt < 100 && legacyDeletePaused !== "1"; attempt++) {
    legacyDeletePaused = psqlQuiet(
      "select case when count(*) > 0 then 1 else 0 end from pg_stat_activity " +
        "where pid <> pg_backend_pid() and wait_event_type = 'Timeout' " +
        "and query like '%7a7a7a7a-7a7a-47a7-8a7a-7a7a7a7a7a7a%'",
    );
    if (legacyDeletePaused !== "1") await wait(10);
  }
  if (legacyDeletePaused !== "1") {
    throw new Error("row sync legacy delete/merge-upsert race delete did not reach its timed overlap");
  }
  const legacyUpsert = psqlFileAsync(join(testsDir, "row_sync_delete_upsert_race_direct_merge_upsert.sql"));
  await Promise.all([legacyDelete, legacyUpsert]);
  psql(join(testsDir, "row_sync_delete_upsert_race_verify.sql"));
  process.stdout.write("row sync delete/upsert concurrency passed\n");

  // Concurrent exact split retries serialize on the server-owned account/
  // position locks. The first commit's operation key makes the second a
  // receipt; it never applies the ratio a second time. The test trigger only
  // stretches the committed update's critical section.
  psql(join(testsDir, "split_retry_race_setup.sql"));
  const splitFirst = psqlFileAsync(join(testsDir, "split_retry_race_first.sql"));
  let splitPaused = "0";
  for (let attempt = 0; attempt < 100 && splitPaused !== "1"; attempt++) {
    splitPaused = psqlQuiet(
      "select case when count(*) > 0 then 1 else 0 end from pg_stat_activity " +
        "where pid <> pg_backend_pid() and wait_event_type = 'Timeout' " +
        "and query like '%abababab-0000-4000-8000-000000000060%'",
    );
    if (splitPaused !== "1") await wait(10);
  }
  if (splitPaused !== "1") {
    throw new Error("split retry race first write did not reach its timed overlap");
  }
  const splitSecond = psqlFileAsync(join(testsDir, "split_retry_race_second.sql"));
  const [splitFirstResult, splitSecondResult] = await Promise.all([splitFirst, splitSecond]);
  const splitOutputs = [splitFirstResult.stdout.trim(), splitSecondResult.stdout.trim()].sort();
  if (splitOutputs.join(",") !== "20|50|f,20|50|t") {
    throw new Error(`split concurrent exact retry was not one write plus one receipt: ${splitOutputs}`);
  }
  const splitRaceQuantity = psqlQuiet(
    "select quantity::text from public.invest_positions " +
      "where account_id = 'aaaaaaaa-7777-4777-8777-777777777777' and symbol = 'SPLITRACE.TO'",
  );
  if (splitRaceQuantity !== "20.0000000000000000000000000000") {
    throw new Error(`split concurrent exact retry changed quantity twice: ${splitRaceQuantity}`);
  }
  process.stdout.write("split retry concurrency passed\n");

  // 7a. A lost answer-check response can be retried without duplicating the
  // answer or its audit event; changed answers and later readings remain.
  psql(join(testsDir, "check_answer_dedupe_test.sql"));

  psql(join(testsDir, "check_answer_race_setup.sql"));
  const answerHold = psqlFileAsync(join(testsDir, "check_answer_race_hold.sql"));
  let answerLockReady = "0";
  for (let attempt = 0; attempt < 50 && answerLockReady !== "1"; attempt++) {
    answerLockReady = psqlQuiet("select count(*) from public.check_answer_race_sync where id = 1");
    if (answerLockReady !== "1") await wait(50);
  }
  if (answerLockReady !== "1") throw new Error("check answer race lock holder did not start");
  const answerA = psqlFileAsync(join(testsDir, "check_answer_race_a.sql"));
  const answerB = psqlFileAsync(join(testsDir, "check_answer_race_b.sql"));
  await Promise.all([answerHold, answerA, answerB]);
  const answerRace = psqlQuiet(
    "select (select count(*) from public.invest_check_answers " +
      "where thesis_id = '62626262-0000-4000-8000-000000000062' and check_id = 'c3') || '|' || " +
      "(select count(*) from public.invest_thesis_events " +
      "where thesis_id = '62626262-0000-4000-8000-000000000062' and kind = 'answered' " +
      "and detail ->> 'checkId' = 'c3')",
  );
  if (answerRace !== "1|1") {
    throw new Error(`check answer concurrent retry duplicated history: ${answerRace}`);
  }
  process.stdout.write("check answer retry concurrency passed\n");

  // 7b. External inference cannot be routed without member-facing consent,
  // whether the provider is cloud or a Canadian Bedrock row.
  psql(join(testsDir, "external_ai_consent_test.sql"));

  // 7c. The one Charter draft is compare-written, exactly replayed and
  // closed to direct member mutation.
  psql(join(testsDir, "charter_draft_sync_test.sql"));

  // 7d. Signing that draft is serialized with saves and commits its
  // supersede/sign/review lifecycle atomically.
  psql(join(testsDir, "charter_sign_commit_test.sql"));

  // 7e. Confirming a waiting stress edit is state-checked and commits with
  // the prior version's supersede.
  psql(join(testsDir, "charter_confirm_commit_test.sql"));
  psql(join(testsDir, "charter_lifecycle_receipts_test.sql"));

  // 8. Atomic erasure removes the auth identity and every member-keyed row,
  // leaves a minimal storage-cleanup receipt, and refuses unknown user_id
  // schema drift rather than producing a partial delete.
  psql(join(testsDir, "erasure_atomic_test.sql"));

  // 9. A writer in another database session commits while erasure is waiting
  // for the table lock. The purge must include that row: the race is exactly
  // the gap between a non-atomic row purge and the auth-user delete.
  psql(join(testsDir, "erasure_race_setup.sql"));
  const eraseWriter = psqlFileAsync(join(testsDir, "erasure_race_writer.sql"));
  await wait(150);
  const eraseResult = psqlFileAsync(join(testsDir, "erasure_race_erase.sql"));
  const [eraseWriterOut, eraseOut] = await Promise.all([eraseWriter, eraseResult]);
  if (!eraseOut.stdout.includes('"ok": true')) {
    throw new Error(`erasure race delete failed: ${eraseOut.stdout}`);
  }
  const raceRemaining = psqlQuiet(
    "select (select count(*) from public.invest_watchlist " +
      "where user_id = '7e170021-7e17-47e1-87e1-7e1700210001') || '|' || " +
      "(select count(*) from auth.users where id = '7e170021-7e17-47e1-87e1-7e1700210001')",
  );
  if (raceRemaining !== "0|0") {
    throw new Error(
      `erasure race left rows behind: ${raceRemaining}; writer=${eraseWriterOut.stdout}`,
    );
  }
  process.stdout.write("atomic erasure concurrency passed\n");

  // 10. Two independent database sessions race the same positive grant.
  // The account/row locks serialize them; the second observes the advanced
  // revision and is recorded stale rather than restoring authorization.
  psql(join(testsDir, "memory_consent_v2_concurrency_setup.sql"));
  const raceA = psqlFileAsync(join(testsDir, "memory_consent_v2_race_a.sql"));
  await wait(150);
  const raceB = psqlFileAsync(join(testsDir, "memory_consent_v2_race_b.sql"));
  const [aOut, bOut] = await Promise.all([raceA, raceB]);
  const aResult = aOut.stdout
    .split(/\s+/)
    .find((x) => ["ok", "stale", "denied", "not_found"].includes(x));
  const bResult = bOut.stdout
    .split(/\s+/)
    .find((x) => ["ok", "stale", "denied", "not_found"].includes(x));
  const finalState = psqlQuiet(
    "select assistant_consent_at is not null || '|' || consent_revision " +
      "from public.invest_memory_items where id = '19191919-1919-4919-8919-191919191919'",
  );
  const receiptResults = psqlQuiet(
    "select string_agg(result, ',' order by operation_id) from public.invest_memory_consent_receipts " +
      "where user_id = '99999999-9999-4999-8999-999999999999'",
  );
  if (
    aResult !== "ok" ||
    bResult !== "stale" ||
    finalState !== "true|1" ||
    receiptResults !== "ok,stale"
  ) {
    throw new Error(
      `memory consent race failed: a=${aResult} b=${bResult} state=${finalState} receipts=${receiptResults}`,
    );
  }
  process.stdout.write("memory consent v2 concurrency passed\n");

  // Two independent sessions race the same source under a cap with exactly
  // one slot left. The advisory lock serializes count+insert, so exactly one
  // is admitted and exactly one is limited.
  psql(join(testsDir, "invite_claim_race_setup.sql"));
  const inviteHold = psqlFileAsync(join(testsDir, "invite_claim_race_hold.sql"));
  let lockReady = "0";
  for (let attempt = 0; attempt < 50 && lockReady !== "1"; attempt++) {
    lockReady = psqlQuiet("select count(*) from public.invite_claim_race_sync where id = 1");
    if (lockReady !== "1") await wait(50);
  }
  if (lockReady !== "1") throw new Error("invite claim race lock holder did not start");
  const inviteA = psqlFileAsync(join(testsDir, "invite_claim_race_a.sql"));
  const inviteB = psqlFileAsync(join(testsDir, "invite_claim_race_b.sql"));
  const [, inviteAOut, inviteBOut] = await Promise.all([inviteHold, inviteA, inviteB]);
  const inviteAResult = inviteAOut.stdout.split(/\s+/).find((x) => ["ok", "limited"].includes(x));
  const inviteBResult = inviteBOut.stdout.split(/\s+/).find((x) => ["ok", "limited"].includes(x));
  const inviteRows = psqlQuiet(
    "select count(*) from public.invest_invite_requests where ip_hash = 'race-source'",
  );
  const inviteOutcomes = [inviteAResult, inviteBResult].sort().join(",");
  if (inviteOutcomes !== "limited,ok" || inviteRows !== "2") {
    throw new Error(
      `invite claim race failed: a=${inviteAResult} b=${inviteBResult} rows=${inviteRows}`,
    );
  }
  process.stdout.write("invite claim concurrency passed\n");

  // A withdraw and confirm race in independent sessions. Withdraw holds the
  // row lock first; confirm must queue, then fail closed rather than confirm
  // the withdrawn edit or supersede the version in force.
  psql(join(testsDir, "charter_confirm_race_setup.sql"));
  const confirmHold = psqlFileAsync(join(testsDir, "charter_confirm_race_hold.sql"));
  let confirmLockReady = "0";
  for (let attempt = 0; attempt < 50 && confirmLockReady !== "1"; attempt++) {
    confirmLockReady = psqlQuiet(
      "select count(*) from pg_locks " +
        "where pid = (select pid from public.charter_confirm_race_sync) " +
        "and locktype = 'relation' and relation = 'public.invest_charters'::regclass " +
        "and mode = 'RowExclusiveLock'",
    );
    if (confirmLockReady !== "1") await wait(50);
  }
  if (confirmLockReady !== "1") throw new Error("charter confirm race lock holder did not start");
  const confirmRace = psqlFileAsync(join(testsDir, "charter_confirm_race_confirm.sql"));
  const [, confirmRaceOut] = await Promise.all([confirmHold, confirmRace]);
  const confirmText = `${confirmRaceOut.stdout}\n${confirmRaceOut.stderr}`;
  const confirmResult = confirmText
    .split(/\s+/)
    .find((x) => ["ok", "nothing_waiting", "sync_conflict"].includes(x));
  const confirmFinal = psqlQuiet(
    "select (select status || ':' || (confirmed_at is null) from public.invest_charters " +
      "where id = '20202020-0000-4000-8000-0000000000d2') || '|' || " +
      "(select status from public.invest_charters where id = '20202020-0000-4000-8000-0000000000a1')",
  );
  if (confirmResult !== "nothing_waiting" || confirmFinal !== "superseded:true|signed") {
    throw new Error(
      `charter confirm race failed: result=${confirmResult} state=${confirmFinal} output=${confirmText}`,
    );
  }
  process.stdout.write("charter confirm concurrency passed\n");

  // 11. The portable sweep dispatcher admits only its configured HTTPS
  // endpoint or the explicitly enabled internal compatibility gateway. The
  // disposable harness records the request; it never opens a network connection.
  psql(join(testsDir, "invest_portable_sweep_test.sql"));
  process.stdout.write("test:rls passed\n");
} finally {
  if (ownServer) {
    try {
      run(bin("pg_ctl"), ["-D", dataDir, "-m", "immediate", "stop"], { stdio: "ignore" });
    } catch {}
    try {
      rmSync(dataDir, { recursive: true, force: true });
    } catch {}
  }
}
