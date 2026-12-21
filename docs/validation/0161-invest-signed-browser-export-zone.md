# Validation 0161: signed-in Invest release-browser export zone

Date: 2026-12-21

## Scope

Invest's annual realized-gains export in the signed-in release-WASM browser
build, through disposable loopback PostgreSQL/PostgREST infrastructure and the
browser's own IANA zone database. This closes the specific evidence gap left by
validation 0142 and narrowed by validation 0160: the earlier browser matrix was
real browser evidence, but only over the synthetic offline debug preview.

This validation uses synthetic fixtures only. It is not a Supabase project,
production deployment, production migration, member-data test, installed-PWA
test, physical-browser test or physical assistive-technology test.

## Missing evidence and reproduced harness failures

Validation 0142 explicitly left browser-runtime `Intl` zone behavior as a
separate release-matrix requirement. Validation 0160 proved that path in the
debug-only preview, but its own boundary remained explicit: no signed-in
release-WASM export evidence.

Building the signed-in harness reproduced three harness defects before any
product claim was made:

1. The first persistent HTTP fixture answered `/auth/v1/otp` without consuming
   its JSON body. HTTP/1.1 connection reuse then interpreted the leftover body
   as the beginning of the following verification request, producing a garbled
   method and `501` instead of a session. The fixture now consumes the OTP body
   before answering.
2. Typing the six-digit code in the same input burst as first focus sometimes
   swallowed the first character (`123456` became `23456`). The harness now
   lets Flutter's newly created web input finish its first-focus platform-input
   reconstruction before typing.
3. The first navigation looked for `Share the CSV` on Portfolio without opening
   the Trades card. The signed-in app was healthy; the harness simply had not
   followed the product navigation. It now opens the Trades card through its
   browser-accessible button before looking for the export action.

No product source defect was exposed by the final drill. The correction is the
missing executable evidence itself plus the harness fixes above.

## Implemented regression evidence

- `apps/invest/test/browser_signed_export.py` starts disposable loopback-only
  PostgreSQL 18 and PostgREST v14.1 containers, applies the real Invest
  migration chain over the test shims, and creates one synthetic confirmed
  member with only the client access grant.
- One loopback origin serves the cross-origin-isolated release browser build
  and the Supabase-shaped `/auth/v1`, `/rest/v1` and narrowly required
  `/functions/v1/invest-ai` paths. Authentication answers only the synthetic
  code `123456`; every row read/write and the export RPC still pass through
  PostgREST's real JWT verification, RLS and migrations.
- The browser test drives the real sign-in UI in Chromium, Firefox and WebKit.
  It does not seed client local storage, bypass the UI, mock the core, or use
  the preview feature.
- Before each browser-zone run, the harness asks that browser context for its
  current local year, then replaces the member's synthetic rows with one sale
  at the previous year's `12-31T10:30:00Z`. That instant is inside the
  browser-current year in Pacific/Kiritimati and outside it in
  Pacific/Pago_Pago, so the pair is an exact calendar-boundary control without
  a test-only clock or production build hook.
- In Kiritimati the test asserts exactly one captured share payload and the
  exact CSV bytes: CRLF line endings, fixed decimal text, realized gain
  `30.20`, and the server's exact six-fractional-digit UTC `filled_at` text.
  In Pago Pago it asserts the visible `No sales recorded this year.` outcome
  and no share.
- The same-origin fixture counts calls to
  `/rest/v1/rpc/invest_realized_fills_export`. Every click in every browser
  must produce exactly one RPC call, including the no-sale control, proving
  that the result is a fresh server export rather than a cached local fill or
  a UI-only fixture.
- The harness refuses stale web-core/application artifacts, and requires the
  compiled WASM artifact to carry the same loopback fixture port that the test
  was started with.
- `tool/invest_browser_signed_export_matrix.sh` reserves a loopback port,
  rebuilds the current release web core and application with that fixture
  address, releases the reservation only after compilation, and runs the
  matrix. `bash tool/backend_checks_local.sh invest-browser-export` is the
  runner-independent integration entry point; the heavyweight Docker/browser
  drill is deliberately not part of ordinary full gates.
- `docs/wiki/Invest-App.md`, `docs/wiki/Testing.md` and
  `backends/invest/supabase/tests/README.md` document the exact command and
  boundary in the same slice.

## Executed evidence

- Python syntax compilation passed for
  `apps/invest/test/browser_signed_export.py` and
  `tool/ci_static_contracts_test.py`; Bash syntax validation passed for
  `tool/invest_browser_signed_export_matrix.sh` and
  `tool/backend_checks_local.sh`.
- `python3 tool/ci_static_contracts_test.py` passed 17/17, including the new
  regression that the signed export drill keeps its release-WASM build,
  loopback compiled endpoint, Chromium/Firefox/WebKit zones, export-RPC
  counting and artifact freshness controls.
- `python3 tool/check_acceptance_index.py --matrix-only` returned rc 0:
  359 unique anchors and unchanged status totals, with the ADR-0008 browser
  clause now naming validation 0161 as signed-in release-WASM evidence.
- `dart run tool/check_docs.dart` returned rc 0: clean, 326 Markdown files.
- The final restored-tree integration command
  `bash tool/backend_checks_local.sh invest-browser-export` returned rc 0. It
  rebuilt the release web core/application and completed all six
  browser-zone cases in Chromium, Firefox and WebKit in 46.959 seconds.
- Mutation evidence: replacing only `TimeZone::try_system().ok()` with
  `TimeZone::get("UTC").ok()` in `core/dutiva-core/src/member_zone.rs`, then
  rebuilding through the same integration command, made the exact Kiritimati
  positive control fail in Chromium, Firefox and WebKit with `0 != 1` captured
  share payloads. The run returned rc 1 in 76.308 seconds. The mutation was
  then restored byte-for-byte and disposable containers were absent.

## Boundaries

- The backend is a disposable loopback PostgreSQL/PostgREST fixture. It proves
  the real migration/RLS/RPC/browser transport shape, not a Supabase project,
  production deployment or member-data behavior.
- Browser zone evidence is automated Chromium, Firefox and WebKit on this
  Linux machine. It does not prove physical-device browsers, installed PWAs,
  physical assistive technology, or every supported OS/browser combination.
- The drill intentionally uses one boundary sale and therefore complements,
  rather than replaces, the existing precision, cap, auth, refusal,
  concurrency, malformed-input, localization and snapshot-consistency proof in
  the SQL/PostgREST/Deno suites.
- The disclosure remains device-zone based. Whether Invest exports should
  follow a member-selected tax-home zone or travel zone is a product/tax
  decision outside this validation; this drill proves the currently disclosed
  rule, it does not make that decision.

## Final tree checks

The exact final tree completed canonical non-quick `tool/gates.sh` with rc 0
(`/home/ubuntu/full-gates-0161.log`). The run included
`python3 tool/ci_static_contracts_test.py` at 17/17,
`dart run tool/check_docs.dart` clean over 326 Markdown files, the
production-shaped Library browser matrix at 4/4 in 100.964 seconds, the Invest
debug-preview browser matrix at 2/2 in 54.726 seconds, and ended
`== all gates passed`.

The signed-in release-WASM export drill remains a separate runner-independent
integration command because it requires Docker, PostgreSQL client tools and a
release application build against a disposable backend. Its final clean-tree
evidence is the 46.959-second rc-0 run recorded above, not a claim that it ran
inside ordinary full gates.
