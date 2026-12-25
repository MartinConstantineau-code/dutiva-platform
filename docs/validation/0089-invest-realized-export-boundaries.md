# Validation 0089: Invest realized-export boundaries

Date: 2026-12-19. This record covers three correctness defects in Invest's
annual realized-gains export path and its member-facing error copy. It uses
only synthetic rows and disposable PostgreSQL. It does not claim a production
migration, production deployment, live project evidence, or merge.

## Reproduced defects and root causes

1. The annual export RPC itself was unbounded even though the native client
   discarded more than 100,000 returned fills after receiving them. A disposable
   pre-fix replay through migration `0063`, followed by the new cap regression,
   inserted exactly 100,001 matching synthetic fills and failed with
   `100001-fill export was not refused as realized_export_too_large`. Root
   cause: enforcement existed only in the client after the server had already
   scanned, assembled, and sent the whole JSON answer.
2. The core's stable malformed-input and export-ceiling codes
   (`invalid_quantity`, `invalid_price`, `limit_price_required`, and
   `realized_export_too_large`) had no holder-facing catalogue entries. A
   pre-fix mutation of the new regression produced the generic
   `Something went wrong — try again.` for `invalid_quantity`. Root cause: the
   server-error catalogue covered the web's legacy codes but not the native
   core's exact input-validation codes.
3. A year with no realized sales produced a header-only CSV ending in CRLF.
   The Trades screen tested only whether the CSV contained a newline, so the
   header-only answer always looked non-empty and the `gainsNone` path was
   unreachable in production. The fake core had masked that by returning a
   header without the real trailing CRLF. Under a pre-fix mutation, the new
   French widget regression failed because
   `Aucune vente inscrite cette année.` did not appear. Root cause: the UI
   tested transport framing rather than whether a data row existed.

## Implemented correction

- Migration `0064_realized_export_server_cap.sql` changes
  `invest_realized_fills_export` to enforce the established 100,000-fill export
  ceiling inside the database before materializing the JSON export. Its first
  counting pass is itself limited to 100,001 rows; at 100,001 matching fills it
  raises exactly `realized_export_too_large`. The function remains
  security-invoker and stable, so RLS still applies and both passes use the
  calling query's snapshot. The output shape, exact decimal text, RFC 3339 UTC
  timestamp text, ordering, grant boundary, and snapshot contract are unchanged.
- The client-side ceiling remains as defence in depth. A Rust regression now
  proves the database/PostgREST error shape maps to the stable
  `Rejected("realized_export_too_large")` rather than a generic server failure.
- Invest's bilingual error catalogue now gives actionable holder-facing
  sentences for malformed quantity, malformed price, a missing limit price and
  the export ceiling. New French strings are marked `[FR self-authored]`.
- The Trades screen now trims the export's terminal record separator before
  deciding whether any data row exists. A header-only year says there is
  nothing to export instead of opening the share sheet. The fake core now
  reproduces the real core's trailing CRLF.
- The wiki now documents the server ceiling, no-partial-export boundary and
  corrected header-only behaviour.

## Regression and integration evidence

Commands ran locally on 2026-12-19 unless noted:

- Pre-fix server reproduction: disposable PostgreSQL 18 replayed migrations
  through `0063`, passed the existing export regression, then failed the new
  100,001-fill assertion with `100001-fill export was not refused as
  realized_export_too_large`.
- Post-fix `bash tool/backend_checks_local.sh invest-sql` passed. It applied
  migration `0064`, passed `rls_enumeration: 263 checks, 0 failed`, the existing
  2,002-row boundary/order/exact-text/member-scope export regression, the new
  exact-cap regression, check-answer concurrency, charter lifecycle/receipt
  suites, atomic-erasure concurrency, memory-consent concurrency, invite-claim
  concurrency, charter-confirm concurrency, and ended `test:rls passed`.
- The exact-cap SQL regression proves 100,000 matching rows export as 100,000
  rows and 100,001 matching rows are refused with exactly
  `realized_export_too_large`.
- Pre-fix malformed-copy mutation: the focused l10n regression failed because
  `invalid_quantity` mapped to the generic message. Post-fix
  `flutter test test/invest_test.dart` in `packages/dutiva_l10n` passed 15/15,
  and the full package passed 49/49.
- Pre-fix empty-export mutation: the focused French widget regression failed
  because the no-sales sentence did not appear. Post-fix
  `flutter test test/trades_test.dart` in `apps/invest` passed 9/9, and the
  full Invest app suite passed 181/181.
- `cargo test -q -p dutiva-core --features trades
  realized_export_server_cap_is_a_stable_refusal` passed 1/1.
- `flutter analyze` in `apps/invest` reported no issues.
- `python3 tool/invest_migration_contract_test.py` and
  `python3 tool/migration_contract_scanner_test.py` passed.
- `dart run tool/fr_review.dart --check` passed with the generated list up to
  date.
- `dart format --set-exit-if-changed` over the edited Dart files and
  `git diff --check` passed.

Final `tool/gates.sh` completed with `== all gates passed`. In that run the
workspace Rust suite passed 1087/1087 counted tests with the 6 existing
external-input/measurement fixtures explicitly ignored and not counted; the
additional UniFFI/Kotlin-facing test binary passed 17/17 with 1 ignored; the
JPEG-XL composition passed 218/218 with 6 ignored; documentation validation was
clean across 254 Markdown files; the browser speech regression ran in real
Chrome; and formatting, Clippy/feature matrices, cargo-deny, every app/package
analysis/test, backend/static contracts, generated token/string/pronunciation
checks, PWA/voice-build and binding-pool checks all passed in the same pass.

## Boundary

The 100,000-fill ceiling is an abuse/resource bound established by the existing
client contract and now enforced at the server boundary; it is not a statement
that larger exports are undesirable as a product matter. This slice does not
implement multi-file export, streaming export, production deployment, production
migration evidence, live project evidence, physical-device evidence, or merge.
Concurrency correctness of the export snapshot relies on PostgreSQL's stable
function semantics; no production data was accessed.
