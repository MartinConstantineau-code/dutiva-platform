# Validation 0208: Invest collection pagination

Date: 2026-12-23
Status: locally validated; controlled CI pending

## Scope

This validation covers the real public Invest core's online reads of the
member-owned collections whose server answers are cached whole on the device:
positions, the watchlist, recurring contributions, and saved stress scenarios.
It does not redesign market-price fan-out, account reads, check-ups, charters,
news, orders, fills, export semantics, or member-facing Invest copy.

## Reproducible failures

PostgREST was configured explicitly with `PGRST_DB_MAX_ROWS=1000` in disposable
loopback fixtures. Each fixture placed one target row after a capped first
page. Direct reads proved each first response was capped at 1,000 rows. The
real public Invest core still presented each partial answer as complete.

For the watchlist, recurring contributions, and saved scenarios:

```text
RuntimeError: capped Invest trades collection omitted server-held rows: watchlist_rows=1000 want=1001 result={'recurring_rows': 1000, 'recurring_target_present': False, 'scenario_rows': 1000, 'scenario_target_present': False, 'watch_target_present': False, 'watchlist_rows': 1000}
```

The failing evidence is `/home/ubuntu/invest-trades-prefix.log`, SHA-256
`5c168c9232005655c69574abaf471a192944d20adf889904d49553caaa186d04`, final
`rc:1`.

For positions:

```text
RuntimeError: capped Invest positions collection omitted server-held rows: result={'position_rows': 1000, 'target_present': False}
```

The failing evidence is `/home/ubuntu/invest-positions-prefix.log`, SHA-256
`627453ad1464cb23d913bf415b9b32643798327df0d1eeeaf991bb3becf04be0`, final
`rc:1`. Both drills used synthetic data in disposable loopback containers.

## Root cause

`fetch_trades` read the watchlist, recurring contributions, and saved scenarios
as single responses ordered by `created_at`. `fetch_portfolio` read positions
the same way. PostgREST can cap each response independently of the client's
intent. Because Invest replaces the device's whole cached copies with those
read results, rows held on the server could disappear from the device without
an error.

## Correction

The Supabase adapter now reads all four collections in ascending
`(created_at, id)` keyset pages. Completion is only an empty page; a smaller
non-empty page is never assumed to be the end because a server-side cap can be
below any client constant. The composite cursor preserves the collections'
documented creation order without depending on UUID generation order, including
rows that share a transaction timestamp.

Position, recurring-contribution, and scenario reads now select `created_at`
solely so server ordering and cursors can be validated; the public view types
do not change. A malformed id/timestamp or duplicated page row fails closed
with a server/pagination error rather than replacing the device's cache with
partial or repeated data. The public API, bindings, Flutter UI, orders/fills
limits, market-price read, server schema, and portfolio calculations do not
change.

The repository-owned PostgreSQL/PostgREST harness now configures the same
1,000-row cap, stages all four capped fixtures, and proves that the real
public core returns every 1,001st row and each target row.

## Regression evidence

The repository-owned real PostgreSQL/PostgREST row harness passed with the
exact capped collection evidence:

```text
invest core trades pagination probe: {"direct_rows": {"recurring": 1000, "scenarios": 1000, "watchlist": 1000}, "recurring_rows": 1001, "recurring_target_present": true, "scenario_rows": 1001, "scenario_target_present": true, "watch_target_present": true, "watchlist_rows": 1001}
invest core positions pagination probe: {"direct_rows": 1000, "position_rows": 1001, "target_present": true}
```

It also re-ran the existing row-sync concurrency, exact-retry, legacy
compatibility, tombstone, real-core lost-response, and internal-tier export
evidence. The final integration log is `/home/ubuntu/invest-collection-live.log`,
SHA-256 `16d25037a19d7c95bd5697ec0783624347bb71d25d83bcfd7ca19b783dc78611`,
final `rc:0`.

Focused loopback transport regressions prove that all four collections advance
the composite `(created_at, id)` keyset in creation order; the trades
regressions also prove duplicate rows and malformed creation timestamps fail
closed. The final focused evidence is
`/home/ubuntu/invest-collection-rust-focused.log`, SHA-256
`75544b690764426fb26e9850dcc94e6554e2e28f73f55574b77396f652e14fa0`; 3/3
trades tests and 1/1 positions test passed, `rc:0`.

## Mutation evidence

`/home/ubuntu/invest-collection-mutations.log`, SHA-256
`22f75e070e0aba8e621625c0a2f8c803c79741f3629fe0b98edb99e387ce0a8c`, ends
`detected:5/5`, `restored control rc:0` and `rc:0`. The injected defects were:

- treating the first capped watchlist page as complete;
- treating the first capped recurring-contribution page as complete;
- treating the first capped saved-scenario page as complete;
- treating the first capped position page as complete;
- accepting a duplicated page row instead of failing closed.

`supabase.rs` was restored byte-for-byte after the mutations; the printed
restored and original SHA-256 values are both
`bb27ed217bf745fbfb1327e1c1da6ac54919bae38992039224843308fa621ba4`.

## Static, Rust and documentation evidence

- Static contracts: `/home/ubuntu/invest-collection-static-main.log`, SHA-256
  `bbf7607ac71930e28a76ac984e43cb429443653ffdbe251d14c3344b80481c3a`;
  52/52 passed, `rc:0`. The first draft of one static assertion looked for a
  documentation sentence across a Markdown line wrap; the assertion was
  corrected to the stable wording and rerun without weakening the static
  contract.
- Documentation validation with this validation record present:
  `/home/ubuntu/invest-collection-docs-final.log`, SHA-256
  `e62cf27eb3f1bd2898895e882c0e9259105374a2ec716fbc7a9ade1335a41b9b`; 373
  Markdown files clean, `rc:0`.

- Strict Rust evidence: `/home/ubuntu/invest-collection-rust-strict.log`,
  SHA-256 `ce4bd74486f305758e14194281b74a945ba70c587aea86fa128eae9ba7211041`;
  `cargo fmt --all --check`, strict all-products Clippy, and 1,194 core tests
  passed with 10 ignored, `rc:0`. The SQLCipher decrypt error lines are the
  expected negative-test output for opening a vault with a wrong key.

Canonical full gates: `/home/ubuntu/gates-0208.log`, SHA-256
`48ec064577bd7cd2ee7a9f3329607391df1cbed5795e7230b3c27c55f1c8bc26`;
`== all gates passed`, `rc:0`.

## Boundaries

This is real-public-core, disposable PostgreSQL/PostgREST evidence with
synthetic rows. It is not hosted Supabase evidence, production deployment
evidence, a production migration, physical-device evidence or access to real
member data. It does not claim complete paging for accounts, check-ups,
charters, news, Mira threads, or other collections. Orders and fills remain
deliberately bounded recent-history reads. Market-price fan-out for very large
position sets remains a separate scalability concern. No merge or deployment is
authorized.
