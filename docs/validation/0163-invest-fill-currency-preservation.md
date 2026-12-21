# Validation 0163: Invest fill currency preservation and export

Date: 2026-12-21

## Scope

Invest order-fill currency preservation from settlement through sync and the
annual realized-gains CSV. This validation uses synthetic rows,
dependency-injected edge fixtures, disposable loopback
PostgreSQL/PostgREST, and rebuilt browser applications only. It is not a
Supabase project, production deployment, production migration, market-data
call or member-data test.

## Reproduced defects

1. The core exported money numerics with no currency fact. The pre-fix
   focused export regression printed:

   ```text
   order_id,quantity,price,avg_cost_at_fill,realized_pnl,filled_at
   10000000-0000-4000-8000-000000000002,1,3,1,2.00,2026-03-01T10:00:00Z
   ```

2. The server schema had no place to keep that fact even though
   `invest_execute_fill` already received `p_quote_currency`. A pre-fix
   disposable-SQL insert with the corrected shape failed exactly as:

   ```text
   ERROR: column "currency" of relation "invest_order_fills" does not exist
   ```

3. While adding mutation evidence, the export SQL test itself was shown to
   be insensitive to a missing JSON key in its first-row exact-decimal
   assertion: `first_row->>'currency' <> 'USD'` is null, not true, when the
   key is absent. The explicit legacy-null key assertion still caught the
   mutation, but the exact-row assertion now uses `is distinct from` so a
   missing key cannot pass silently.
4. Copies of the disposable PostgreSQL readiness race remained in the
   export-auth, internal-tier and signed-browser harnesses after the
   row-sync harness was hardened in validation 0162. A rapid successful
   probe can still belong to the image's temporary initialization server.
   Those Invest harness copies now require a successful SQL read to remain
   true across a two-second interval, and the static merge contract keeps
   that shape in all four Invest PostgreSQL/PostgREST harnesses.
5. `execute-order` substituted the position currency, or for a first
   position the account currency, when the quote snapshot carried no
   currency. That contradicted the UI rule that an unknown feed currency is
   never guessed and would have permanently persisted an invented currency
   on new fills. Restoring that fallback as mutation evidence makes the new
   regression return actual HTTP 200 where HTTP 400 is required.

## Implemented corrections and regression evidence

- Server migration `0067_fill_currency.sql` adds nullable
  `invest_order_fills.currency`, rejects blank values, and documents that
  null means only a pre-0067 row whose execution-time currency was never
  stored. No trustworthy automatic backfill is invented.
- `invest_execute_fill` now requires a nonempty quote currency for every
  settlement, preserves it on the inserted fill, uses it for a first
  position, and rejects an existing-position currency mismatch at the
  database transaction boundary as `fill_currency_mismatch`.
- The realized-export RPC carries `currency` in every JSON row. For a
  pre-0067-shaped row the key is present explicitly as null rather than
  omitted or guessed.
- The edge settlement-error mapping now surfaces a database-side
  `fill_currency_mismatch` race with the same stable refusal code already
  shown to the member.
- `execute-order` now fails closed as `fill_currency_unknown` when the
  quote snapshot has no usable currency fact. The snapshot code is trimmed
  and uppercased before use; neither position nor account currency is a
  substitute. The refusal has exact English/French product copy, with the
  French entry marked `[FR self-authored]`.
- Core sync's fill read carries the currency through `ServerFill` into the
  encrypted local cache. Local store migration 68 is additive and preserves
  existing device rows with null rather than inventing a currency.
- Annual CSV export appends `currency` after `filled_at`. Missing or blank
  currency fails closed as `bad_realized_fill` before any share; no partial
  or unlabeled CSV is produced. `price`, `avg_cost_at_fill` and
  `realized_pnl` remain in the fill currency; no conversion is invented.
- The TypeScript data boundary carries the nullable currency fact instead
  of describing the instrument as the source of fill P&L currency.
- Browser preview and signed-in browser fixtures now assert the appended
  currency column. The signed-in release-WASM matrix still proves the
  Kiritimati/Pago Pago calendar boundary in Chromium, Firefox and WebKit.
- A disposable SQL integration fixture executes a sale through
  `invest_execute_fill` as `service_role` and then reads it back through
  the member-scoped export as `authenticated`, proving that the currency
  accepted at settlement is the same fact exported to the member.
- Wiki and backend-test documentation were updated in the same slice.

## Executed evidence

- `bash tool/backend_checks_local.sh invest-sql`: rc 0;
  `rls_enumeration: 266 checks, 0 failed`, realized-export regression,
  100,000/100,001 cap and concurrent-snapshot regression, row-sync race
  regression, charter/erasure/memory/invite concurrency suites, and
  `test:rls passed`.
- `cargo test -p dutiva-core --features invest`: 207 passed, 0 failed,
  1 ignored.
- `bash tool/backend_checks_local.sh invest-deno`: 343 passed, 0 failed,
  followed by successful Deno entrypoint type checks.
- Final `bash tool/backend_checks_local.sh invest-postgrest`: rc 0,
  including row-sync exact retry/races/real-core round trip, internal-tier
  confirmed/stale-identity evidence, and
  `realized export PostgREST auth passed: valid=200 rows=1 currency='USD'
  expired=401 message='JWT expired'`.
- Final `bash tool/backend_checks_local.sh invest-browser-export`: rc 0;
  the signed-in release-WASM Chromium/Firefox/WebKit matrix passed after
  rebuilding the current core/application. Each export shared the exact CSV
  row ending in `,USD` where included by the browser zone.
- `python3 tool/ci_static_contracts_test.py`: 18/18 passed, including the
  executable export-auth wiring and stable-readiness harness shape.
- `python3 tool/invest_migration_contract_test.py`,
  `python3 tool/migration_contract_scanner_test.py` and
  `python3 tool/ci_static_contracts_test.py`: all passed.
- `packages/dutiva_l10n` Flutter tests: 49/49 passed, including the exact
  `fill_currency_unknown` catalogue mapping.
- `dart run tool/fr_review.dart --check`: up to date, 6,020 strings, with
  exact review rows for `fill_currency_mismatch` and
  `fill_currency_unknown`. The pre-generation check correctly failed stale
  before the files were regenerated.
- `dart run tool/gen_strings.dart --check`: up to date.
- `dart format --set-exit-if-changed lib test` in `packages/dutiva_l10n`:
  115 files checked, 0 changed.
- `dart run tool/check_docs.dart`: clean, 328 Markdown files with this
  validation record present.
- The `fill_currency_unknown` correction is pre-RPC settlement validation
  plus product copy. It does not alter the SQL export schema, core sync/read
  shape or CSV writer exercised by the final disposable SQL, PostgREST and
  signed-browser evidence above; those results therefore remain applicable.
  The edge suite, localization checks and full platform gates were rerun
  after that correction.

## Mutation evidence

- Removing only the appended currency value from the core CSV row made the
  focused export regression fail rc 101 with the old unlabeled row. The
  source was restored byte-for-byte.
- Removing only `'currency', f.currency` from the server export object made
  disposable SQL fail rc 1 with
  `legacy-null currency export omitted the currency key`. The migration was
  restored byte-for-byte.
- Replacing only the inserted `p_quote_currency` with null inside
  `invest_execute_fill` made disposable SQL fail rc 1:
  `FAIL atomic fill preserves its execution currency — <null>` and
  `rls_enumeration: 266 checks, 1 failed`. The migration was restored
  byte-for-byte.
- Restoring the old position/account fallback for an unknown quote currency
  made the new edge regression fail rc 1 with actual HTTP 200 versus
  expected HTTP 400. The handler was restored byte-for-byte.

## Binding and rollout assessment

`ServerFill` is the sync-row shape inside the public `trades` module, but
it is not itself exposed through either product binding facade. The binding
methods remain `realizedCsv(now) -> String` with unchanged signatures, so
no generated Flutter bridge or UniFFI API change exists in this slice. The
behavioral contract of that returned CSV did change and is validated through
both browser matrices.

The server schema migration is additive for old clients. New clients expect
the migrated server column when syncing fills, so rollout ordering remains
backend-first; this validation does not implement or claim a production
rollout.

## Boundaries and unresolved decisions

- Historical fills whose execution-time currency was never stored remain
  explicit null. Exporting a year containing one fails closed rather than
  omitting that row or inventing a label. Whether any trustworthy historical
  backfill exists remains a product/data decision outside this validation.
- This slice does not decide or implement export currency conversion,
  cost-basis re-denomination, historical fill-currency repair, a member
  price-currency input for quotes whose currency is unknown, or a tax-home
  versus device/travel-zone export-year rule.
- The generic bilingual server-error sentence is shown for
  `bad_realized_fill`; no separate product copy or recovery policy is
  invented for legacy-null fills.
- Related disposable PostgreSQL readiness hardening outside the four Invest
  harnesses named above is not claimed here.
- No production migration was applied, no production endpoint or member row
  was touched, and no merge or deployment was performed.

## Final tree checks

- Canonical full `bash tool/gates.sh` after the final fail-closed and
  canonicalization correction: rc 0, ending `== all gates passed`
  (`/home/ubuntu/check-0163-gates-final2.log`). This included Rust
  formatting/clippy/tests/product features/dependency
  security/WASM/JPEG-XL/local voice, all Dart and Flutter package/app checks,
  the real-Chrome voice suite, browser-vault matrices, cross-product browser
  isolation, the production-shaped Library browser matrix, the Invest browser
  preview matrix with the updated currency-bearing CSV, documentation and
  generated-file checks, and the static backend/merge contracts.
- After this record was completed, `dart run tool/check_docs.dart`,
  `python3 tool/ci_static_contracts_test.py`,
  `python3 tool/invest_migration_contract_test.py`, and
  `dart run tool/fr_review.dart --check` were run again as final record
  checks.
