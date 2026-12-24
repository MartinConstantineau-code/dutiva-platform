# Validation 0164: Invest numeric-input precision and boundaries

Date: 2026-12-21

## Scope

Invest member numeric input from the Flutter form through the core, edge
ledger arithmetic, and the atomic database settlement transaction. This
validation uses synthetic fixtures, dependency-injected edge handlers,
disposable loopback PostgreSQL, Rust unit tests, and Flutter widget tests
only. It is not a Supabase project, production deployment, production
migration, market-data call or member-data test.

## Reproduced defects

1. The edge accepted a quantity above the member/core anti-typo ceiling.
   The pre-fix regression for `quantity=1000000000000.01` returned actual
   HTTP 200 where HTTP 400 was required.
2. The edge let an over-precision quantity reach fixed-decimal ledger math.
   The pre-fix regression for
   `quantity=1.00000000000000000000000000001` returned actual HTTP 500
   rather than the stable member refusal. Its handler log showed
   `decimal outside fixed precision` from the internal scaled-decimal
   conversion.
3. The database trust boundary did not repeat the numeric floor. Before
   migration `0068_fill_numeric_bounds`, disposable PostgreSQL rejected all
   four new over-boundary/over-precision probes only later as `overdraft`:

   ```text
   FAIL settlement refuses price above the member boundary — P0001: overdraft
   FAIL settlement refuses price outside fixed precision — P0001: overdraft
   FAIL settlement refuses quantity above the member boundary — P0001: overdraft
   FAIL settlement refuses quantity outside fixed precision — P0001: overdraft
   rls_enumeration: 270 checks, 4 failed
   ```

   PostgreSQL `numeric` is broader than the client contract; absent explicit
   validation it therefore accepted values the fixed-precision client cache
   cannot necessarily represent.

## Root cause

The core already enforced the member contract: strict locale-aware parsing,
positive values only, a maximum magnitude of 1,000,000,000,000, and the
fixed decimal representation with at most 28 fractional digits. The edge's
ad-hoc regular expressions checked shape but neither magnitude nor complete
fixed precision before calling shared scaled-decimal arithmetic. The atomic
PostgreSQL settlement function trusted the edge-computed numerics and did
not independently repeat those rules, even though callers can reach the RPC
directly.

During implementation, a rounded-value SQL precision comparison was also
shown to be insufficient: numeric equality cannot distinguish fractional
text past 28 digits when the excess digits are zeros. The final migration
uses PostgreSQL's exact scale fact instead, and the regression locks that
case at every layer.

## Implemented corrections and regression evidence

- `positiveMemberDecimalText` in `backends/invest/src/data/fx.ts` is the
  one positive canonical decimal boundary for member-entered quantities,
  prices and split ratios. It rejects raw localized text, exponent text,
  zero, negatives, values above 1,000,000,000,000 and values outside the
  28-fractional-digit fixed representation rather than rounding or coercing
  them.
- `planFillSettlement`, `applyFill` and `applySplit` now use that boundary.
  Invalid member input returns stable `invalid_quantity`, `invalid_price`
  or `invalid_ratio` before any ledger arithmetic. Exact boundary values
  remain accepted.
- `execute-order` maps database-side `invalid_quantity` and
  `invalid_price` races back to the same stable member refusals instead of
  collapsing them into `execution_failed`.
- Migration `0068_fill_numeric_bounds.sql` replaces `invest_execute_fill`
  with the same function carried forward from migration 0067 plus explicit
  positive/non-null magnitude and fixed-precision validation for fill
  quantity/price, plus exact fixed-precision and nonnegative/non-null
  validation for settlement numerics inside the atomic transaction, with
  positive infinity and NaN refused rather than stored through PostgreSQL's
  broader numeric domain. It uses
  PostgreSQL's exact `scale(numeric)` fact for the precision test; rounded
  numeric equality would not distinguish 29 fractional digits ending in zero
  from the representable value.
- The SQL regression now proves both exact accepted boundaries and exact
  refusals: magnitude 1,000,000,000,000 succeeds; a nonzero digit in the
  28th fractional place succeeds; one cent over the magnitude boundary, a
  nonzero 29th fractional digit, a 29th fractional digit even when zero,
  positive infinity and NaN fail closed with the appropriate stable refusal.
- The Flutter form passes typed grouped decimal text unchanged into the
  core. English `1,234.50` and French `1 234,50` widget tests prove the
  thin UI does not reinterpret the text; Rust tests prove the core's strict
  parsing and boundary behavior.
- The existing bilingual `invalid_quantity`, `invalid_price` and
  `invalid_ratio` catalogue entries cover the stable refusal codes; no new
  user-facing copy was needed.
- Backend and Invest-app wiki documentation were updated in the same slice.

## Executed evidence

- Pre-fix edge reproductions: quantity `1000000000000.01` returned HTTP
  200 instead of 400; quantity `1.00000000000000000000000000001` returned
  HTTP 500 instead of 400.
- Post-fix focused edge/bookkeeping regression: 14/14 tests passed,
  including exact accepted magnitude/precision boundaries, nine
  over-boundary/over-precision/localized/zero/non-numeric refusal cases,
  exact split-ratio acceptance/refusals, and stable database numeric-race
  mappings.
- `bash tool/backend_checks_local.sh invest-deno`: 347 passed, 0 failed,
  followed by successful Deno entrypoint type checks.
- Pre-fix disposable SQL reproduction: `rls_enumeration: 270 checks,
  4 failed`, each numeric probe surfacing as `P0001: overdraft`.
- Post-fix `bash tool/backend_checks_local.sh invest-sql`: rc 0;
  `rls_enumeration: 275 checks, 0 failed`, realized-export regression,
  cap/concurrent snapshot regression, row-sync race regression,
  charter/erasure/memory/invite concurrency suites, and `test:rls passed`.
- `cargo test -p dutiva-core --features invest typed_numbers`: both strict
  localized-input and precision/boundary tests passed.
- Mutation evidence in the core: temporarily raising only `MAX_NUMBER` made
  `money_rounds_half_away_from_zero_and_typed_numbers_stay_in_bounds` fail
  with `left: Some(1000000000000.01), right: None`; the source was restored
  byte-for-byte.
- Focused Flutter widget proof: English grouped decimal text and French
  grouped decimal text reach the core unchanged; both tests passed.
- Full `flutter test test/trades_test.dart`: 13/13 passed.
- `python3 tool/invest_migration_contract_test.py` and
  `python3 tool/migration_contract_scanner_test.py`: passed.
- `dart run tool/check_docs.dart`: clean, 329 Markdown files.

## Architectural assessment

Localized input is parsed only in the core/client conversion layer. The
Flutter screen remains a thin pass-through and deliberately does not parse
money. The edge receives canonical decimal text, repeats the boundary for
defense in depth, and maps failures to stable member-facing codes. The
database repeats fill/settlement validation because the RPC is a real trust
boundary and PostgreSQL's `numeric` domain alone is broader than the product
contract. Neither binding facade signature changes: the core methods already
accepted strings and the refusal catalogue already exposed these codes, so
no Flutter bridge or UniFFI regeneration is required for this slice.

## Boundaries and unresolved decisions

- This slice does not change export currency conversion, historical
  fill-currency repair, split-ratio database-side enforcement for direct
  position writes, recurring-contribution amount boundaries, or the
  tax-home/device-zone export-year decision.
- PostgreSQL settlement numerics are validated at the atomic fill boundary;
  the server does not attempt a general domain-validating rewrite of every
  replicated member row in this slice.
- No production migration was applied, no production endpoint or member row
  was touched, and no merge or deployment was performed.

## Final tree checks

- Canonical full `bash tool/gates.sh` on the final implementation tree: rc
  0, ending `== all gates passed` (`/home/ubuntu/check-0164-gates-final.log`).
  This included Rust formatting/clippy/tests/product features/dependency
  security/WASM/JPEG-XL/local voice, all Dart and Flutter package/app checks,
  the real-Chrome voice suite, browser-vault matrices, cross-product browser
  isolation, the production-shaped Library browser matrix, the Invest browser
  preview matrix, documentation and generated-file checks, and the static
  backend/merge contracts.
- After this record was completed, `dart run tool/check_docs.dart` was run
  again as a final record check.
