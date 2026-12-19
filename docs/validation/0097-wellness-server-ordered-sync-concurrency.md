# Validation 0097: Wellness server-ordered sync concurrency

Date: 2026-12-19
Status: disposable PostgreSQL validation; no production migration, deployment or merge

## Scope and reproduced validation gap

Issue #3 requires server-issued ordering, durable idempotent delete/tombstone
transactions, old-client compatibility, concurrent-device evidence and
clock-skew evidence. The branch already carried the server-ordered Wellness
admission functions and sequential SQL/core regressions, but the SQL suite had
no real concurrent-device proof for the journal delete/tombstone boundary.
A sequential retry test cannot prove that an in-flight admission and its retry
serialize correctly.

No product implementation defect was exposed by the final concurrency
rehearsal. The gap closed here was missing evidence; the validation harness
itself is new regression coverage.

## Implemented regression coverage

`backends/wellness/scripts/test-db.mjs` now runs three real two-session
journal races after the sequential suites:

1. the same operation admission is attempted concurrently by two independent
   database sessions;
2. two different device operations race on one new row while carrying skewed
   caller-supplied creation stamps (`2999` on one side and `2001` on the
   other);
3. a delete races an update on a pre-existing row.

`journal_sync_race_setup.sql` adds test-only timing instrumentation: a pause
trigger widens the admission window without changing any write facts. The
runner asserts ordering-independent invariants rather than assuming which
device commits first:

- the in-flight exact retry returns the same JSON receipt in both sessions,
  writes one row and leaves exactly one durable receipt;
- the concurrent-device race leaves two receipts, and the surviving row's
  server revision is exactly the greatest admitted receipt revision, proving
  that caller-controlled clocks did not supply ordering authority;
- the delete/update race leaves no live row, exactly one tombstone and one
  delete receipt, and any admitted update revision is older than the delete
  revision. Resurrection and a partial row-without-tombstone state both fail.

## Evidence

- Corrected harness: canonical `bash tool/backend_checks_local.sh wellness-sql`
  ended `test:db passed`, including `journal server-ordered sync concurrency
  passed` after the existing atomic-erasure, memory-consent and voice-permit
  concurrency proofs.
- Mutation sensitivity: with the journal admission advisory lock temporarily
  removed, the same harness failed. The losing session hit the durable
  receipt key (`portal_member_sync_operations_pkey`) instead of serializing
  the retry, so the overlap was real and the test is sensitive to the locking
  defect it guards. The migration was restored immediately after the
  rehearsal.
- The corrected non-mutated migration is the version used for the passing
  result.
- `dart run tool/check_docs.dart` was clean across 262 Markdown files and
  `git diff --check` passed.
- Full-tree `tool/gates.sh` ended `== all gates passed`, including Rust
  format/Clippy/tests, dependency-security scanning, WASM Clippy,
  product-feature composition, Flutter analysis/tests, real-Chrome browser
  speech checks, generated-catalogue checks, static backend contracts and
  documentation validation.

## Boundaries

This is disposable PostgreSQL evidence through the real migration chain and
independent database sessions. It is not a production-migration rehearsal,
a PostgREST deployment proof, or a physical multi-device test. It covers the
journal/tombstone concurrency boundary directly; the other Wellness surfaces
remain covered by their sequential SQL suites and core lost-response/device
regressions. No production data, migration, deployment or merge was used.
