# Validation 0162: Invest fill currency and export wiring

Date: 2026-12-21

## Scope

Invest order-fill currency/cost-basis correctness, the executable wiring of
the realized-export bearer-token transport proof, and the disposable
PostgreSQL readiness boundary used by the Invest PostgREST integration suites.

This validation uses dependency-injected edge fixtures, synthetic rows and
disposable loopback PostgreSQL/PostgREST only. It is not a Supabase project,
production deployment, production migration, market-data call or member-data
test.

## Reproduced defects

1. `realized_export_postgrest_auth.py` existed and passed standalone, but the
   documented `invest-postgrest` entry point did not execute it. A new static
   regression reproduced that gap before the fix:

   ```text
   AssertionError: 'clean python3 backends/invest/supabase/tests/realized_export_postgrest_auth.py' not found in '  invest-postgrest)\n ...'
   ```

2. The first full `invest-postgrest` run returned rc 1 after the row-sync
   suite because PostgreSQL closed the connection while
   `internal_tier_postgrest.py` was applying `local_shims.sql`:

   ```text
   psql: error: connection to server at "127.0.0.1", port 47277 failed: server closed the connection unexpectedly
   ```

   The readiness loop accepted two successful reads with no interval between
   them. The PostgreSQL image first listens on its temporary initialization
   server, stops that server, and then starts the durable one, so those two
   rapid reads could both pass immediately before the restart.

3. A position whose cost basis was recorded in CAD could still be filled at
   a USD quote. The pre-fix dependency-injected execute-order regression
   returned HTTP 200 where the correction now requires HTTP 400:

   ```text
   AssertionError: Values are not equal.
   -   200
   +   400
   ```

   Price and stored average cost are not tagged per historical fill. Mixing
   those numbers would corrupt cost basis and realized gain.

4. The stable server codes `fx_unavailable` and the new
   `fill_currency_mismatch` had no exact product sentences, so the member
   would receive only the generic fallback rather than a truthful bilingual
   refusal.
5. Invest's ported error catalogue was entirely absent from the French-review
   extraction even though it already mixed ported entries with self-authored
   native-only entries. The new entries did not change the generated count
   (still 6,016), and the pre-existing self-authored `sync_conflict` entry
   was omitted as well.

## Implemented corrections and regression evidence

- `tool/backend_checks_local.sh` now executes
  `realized_export_postgrest_auth.py` in `invest-postgrest` after the row-sync
  and internal-tier proofs. `tool/ci_static_contracts_test.py` keeps that
  wiring executable.
- The shared disposable PostgreSQL readiness loop in
  `backends/invest/supabase/tests/row_sync_postgrest.py` now requires a
  successful read to remain true across a two-second interval. The static
  contract keeps the interval present.
- `execute-order`/`import-fill` now fail closed as `fill_currency_mismatch`
  when the current quote currency differs from the position's stored
  cost-basis currency. Cash settlement still converts one fill through the
  existing exact FX path when quote and account currencies differ; no
  existing cost basis is silently converted or re-denominated.
- The execute-order FX quote lookup is dependency-injected for deterministic
  tests. The currency tests use no external market-data network call.
- New Deno regressions prove exact conversion (`2 × 255.10 USD × 1.36 =
  693.872 CAD`), fail-closed missing conversion, exact sale cost basis
  (`240.00` basis, `30.2` realized gain on two units at `255.10`), weighted
  average cost (`247.55`), and the execute-order wiring of those rules.
- `fx_unavailable` and `fill_currency_mismatch` now have English/French
  product sentences; the French entries are marked `[FR self-authored]` in
  the catalogue. `tool/fr_review.dart` now supports selective extraction from
  the otherwise ported Invest error catalogue, so exactly the marked
  native-only entries reach the reviewer without reclassifying every ported
  error string.
- `docs/wiki/Backend.md`, `docs/wiki/Internationalization.md` and
  `backends/invest/supabase/tests/README.md` document the fail-closed
  currency boundary, selective French-review extraction and executable
  export-auth wiring in the same slice.

## Executed evidence

- `python3 tool/ci_static_contracts_test.py`: 18/18 passed.
- Focused Deno currency/cost-basis tests: 7/7 passed.
- Mutation evidence for the conversion path: replacing the exact converted
  settlement amount with the unconverted foreign-currency notional made the
  exact foreign-currency and missing-conversion tests fail (`2 passed,
  2 failed`, rc 1). The mutation was restored byte-for-byte.
- Final `bash tool/backend_checks_local.sh invest-postgrest`: rc 0. It
  completed the row-sync/concurrency/core round-trip proof, the internal-tier
  proof, and `realized export PostgREST auth passed: valid=200 rows=1
  expired=401 message='JWT expired'`.
- `bash tool/backend_checks_local.sh invest-deno`: 340/340 passed, followed
  by successful Deno entrypoint type checks.
- `packages/dutiva_l10n` Flutter tests: 49/49 passed, including exact
  bilingual mappings for the two server codes.
- `dart format --set-exit-if-changed lib test` in `packages/dutiva_l10n`:
  115 files checked, 0 changed.
- `dart run tool/fr_review.dart --check`: up to date, 6,019 strings,
  including exact review rows for `fx_unavailable`,
  `fill_currency_mismatch` and the pre-existing `sync_conflict`. Mutation
  evidence: removing only the `fill_currency_mismatch` review marker made the
  check fail rc 1 because both generated French-review files were stale; the
  source was restored byte-for-byte.

## Boundaries and unresolved decision

- The execute-order tests use a dependency-injected Supabase-shaped fixture.
  They prove the edge handler's exact decision and RPC parameters, but are
  not themselves PostgREST execution evidence. The disposable
  PostgreSQL/PostgREST export/row-sync evidence remains separate.
- The correction refuses mixed-currency cost basis. It does not decide or
  implement currency conversion, re-denomination, or a per-fill currency
  schema redesign for pre-existing rows.
- The exact unresolved product/data decision remains: how historical fills
  whose execution-time currency was never stored should be represented,
  whether any trustworthy backfill exists, and how exports should label or
  convert currencies. This validation must not invent that decision.
- No production migration was written or applied, no production endpoint was
  touched, and no merge or deployment was performed.

## Final tree checks

- Canonical full `bash tool/gates.sh`: rc 0, ending `== all gates passed`.
  This included Rust formatting/clippy/tests/product features/dependency
  security/WASM/JPEG-XL/local voice, all Dart and Flutter package/app checks,
  the real-Chrome voice suite, browser-vault matrices, cross-product browser
  isolation, the production-shaped Library browser matrix, the Invest browser
  preview matrix, documentation/generated-file/French-review checks, and the
  static backend/merge contracts.
- Immediately before that final run, the selective-extraction documentation
  correction had already been validated with
  `python3 tool/ci_static_contracts_test.py` (18/18),
  `dart run tool/check_docs.dart` (clean, 327 Markdown files),
  `dart run tool/fr_review.dart --check` (up to date, 6,019 strings), and
  `dart run tool/gen_strings.dart --check` (up to date).
