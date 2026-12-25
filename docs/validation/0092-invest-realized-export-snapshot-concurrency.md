# Validation 0092: Invest realized-export snapshot concurrency

Date: 2026-12-19
Status: disposable-database validation; no production data, migration, deployment or merge

## Scope and evidence gap

Issue #4 requires concurrent-write evidence for the annual realized-gains
export, not only a review of PostgreSQL's documented `stable` function
semantics. Validation 0089 correctly bounded the server-cap slice by saying
that this concurrency proof remained dependent on those semantics. This slice
closes that evidence gap with a real two-session disposable PostgreSQL race and
completes the explicit small-count export matrix. No product runtime code is
changed.

## Race-harness reproduction

The first race harness was itself insensitive: it started a new `psql` writer
only after the long export became active, so process startup could delay the
concurrent commit until both inner export queries had already taken their
snapshots. A mutation rehearsal with `invest_realized_fills_export` changed
from `stable` to `volatile` still passed that first harness, proving that the
harness did not establish the required interleaving.

The corrected harness keeps the writer's `psql` process connected before the
export starts and feeds it the committed insert only after `pg_stat_activity`
shows the export active. Under the same `volatile` mutation, the corrected
harness failed as intended:

```text
Error: concurrent realized export was not snapshot-consistent: SET
100001
RESET
```

That output is the exact inconsistency the acceptance boundary forbids: the
counting pass did not refuse at 100,000 rows, while the materializing pass saw
the concurrent 100,001st row. Root cause in the mutated implementation was use
of fresh volatile-function snapshots rather than the calling query's stable
snapshot.

## Implemented verification

`backends/invest/scripts/test-rls.mjs` now orchestrates the boundary fixture
as separate database sessions:

1. insert exactly 100,000 matching synthetic fills;
2. verify that exactly 100,000 rows export;
3. start a long-running export in one session;
4. wait until that exact export is active in `pg_stat_activity`;
5. commit the 100,001st row from an already-connected second session;
6. require the active export to return exactly `100000`, never `100001`;
7. verify the next export refuses exactly `realized_export_too_large`.

`realized_export_test.sql` now also proves exact exported counts of 0, 1, 500
and 1,000 rows. Together with the existing 2,002-row regression and the
100,000/100,001 boundary race, this covers the issue's small-count, historical
page-size, beyond-page and server-ceiling matrix with synthetic rows.

## Evidence

- Volatile mutation rehearsal: corrected race harness failed with the exported
  count `100001`, demonstrating sensitivity to loss of the stable snapshot.
- Restored implementation: `bash tool/backend_checks_local.sh invest-sql`
  passed in disposable PostgreSQL 18, including:
  - `rls_enumeration: 263 checks, 0 failed`;
  - the exact 0/1/500/1000 matrix and existing 2,002-row ordering/boundary/
    exact-decimal/member-scope regression;
  - `realized export cap/snapshot concurrency regression passed`;
  - check-answer, atomic-erasure, memory-consent, invite-claim and
    charter-confirm concurrency suites;
  - final `test:rls passed`.

## Full-tree verification

The final tree passed the complete `tool/gates.sh` sequence, ending `== all
gates passed`. Relevant evidence inside that run:

- workspace Rust: 1094/1094 counted tests, 6 pre-existing ignored;
- Invest Flutter: 181/181;
- documentation validation: clean across 257 Markdown files;
- browser speech in real Chrome: 5/5;
- dependency security (`cargo deny advisories bans sources`), feature
  composition, workspace Clippy, WASM Clippy, generated catalogues, backend
  static contracts and the remaining configured application/backend gates all
  passed before the final success line.

This is validation-harness evidence only. It does not weaken or bypass the
existing product/runtime tests.

## Boundaries

This is synthetic disposable-database evidence. It proves the implemented
stable-function snapshot behavior under a real concurrent commit; it does not
prove PostgREST token expiry, production infrastructure, live project behavior,
physical devices, deployment or merge readiness. The 100,000 ceiling remains a
resource boundary, not a product decision about larger multi-file exports.
