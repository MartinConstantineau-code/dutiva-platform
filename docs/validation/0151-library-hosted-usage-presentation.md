# Validation 0151: Library server-backed hosted usage presentation

Date: 2026-12-20

## Scope

This validation covers the member-facing presentation of Library's existing
server-maintained hosted storage gauge: the fixed decimal 5 GB synced allowance
and the deduplicated sealed bytes already counted by `shelf_usage`.

This is local and disposable PostgreSQL/PostgREST/edge/object-store evidence
plus widget/binding evidence. It is not production deployment evidence, real
Backblaze account or lifecycle evidence, physical-device evidence, an
unlimited-device-scale proof, a commercial plan decision, or a decision about
whether encrypted item/collection metadata bytes count toward the allowance.
The presentation is not upload authorization: quota reservation and ledger
enforcement remain server-side.

## Reproduction and root cause

The pre-fix hosted screen had no current server gauge at all, even though the
backend already maintained the row and its RLS policy already let the owner
read it. The regression was written before the presentation-layer correction,
while the missing core/binding surface was being added. With the public
`LibraryHostedUsage` surface present but the UI tile temporarily absent, the
English widget regression failed exactly as expected:

```text
Expected: exactly one matching candidate
Actual: _KeyWidgetFinder:<Found 0 widgets with key [<'hosted-usage'>]: []>
```

(`/home/ubuntu/library-hosted-usage-prefix-0151.log`)

The root cause was a missing product layer, not a server-accounting defect:
the core had no public method for this owner-readable gauge, neither binding
surface exposed it, and the workspace/screen had no current-versus-unavailable
state. A UI-only implementation would have violated the product boundary, so
the correction starts in the shared core.

## Implemented correction

`dutiva-types` now defines `LibraryHostedUsage` with the allowance, stored
bytes and the server ledger's RFC 3339 update timestamp. `LibraryCore` exposes
`library_hosted_usage()` for the Library product facade only. The Supabase
adapter reads exactly one owner-visible `shelf_accounts.allowance_bytes` row
and exactly one owner-visible `shelf_usage` row through authenticated
PostgREST/RLS. Zero or multiple rows fail closed as `bad_response`; an expired
access token is renewed once and the exact read retried, matching the other
hosted reads. The display remains a snapshot and never permits an upload.

The Flutter bridge and UniFFI adapters expose the same method and type in the
same change, with generated Dart/Kotlin/Swift code regenerated. Library's
`CorePort` follows that surface.

The workspace refreshes the gauge after each serialized hosted pass, including
manual Sync now. It treats the value as current only after a successful read.
A failed read clears the old value and shows an unavailable state instead of
presenting stale bytes as current. Sign-out, loss of active device evidence
and post-commit erasure clear the gauge. The active hosted screen shows the
sealed synced-byte gauge bilingually as used bytes against allowance; a failed
read uses bilingual unavailable copy. Settings' separate Storage tile remains
device-local usage and is not conflated with the hosted quota.

## Regression evidence

The focused core regression passed on the final implementation:

```text
cargo test -p dutiva-core --no-default-features --features library \
  hosted_usage_reads_the_server_gauge -- --nocapture
test shelf::tests::hosted_usage_reads_the_server_gauge_and_renews_an_expired_token ... ok
```

(`/home/ubuntu/library-hosted-usage-rust-final-0151.log`)

It proves the exact allowance/stored/timestamp snapshot and that one forced
`SignedOut` answer causes renewal before the successful second read
(`access`, then `renewed`). A second focused regression proves empty or
multiple PostgREST rows fail closed rather than being interpreted as a gauge:

```text
cargo test -q -p dutiva-core --no-default-features --features library \
  hosted_usage_rows_fail_closed -- --nocapture
test result: ok. 1 passed
```

(`/home/ubuntu/library-hosted-usage-shape-rust-final-0151.log`)

Focused Library widget evidence passed in English and French. It proves the
active hosted screen renders the exact formatted gauge, a manual sync replaces
43 with 44 bytes, a later failed read removes the previously successful gauge
rather than leaving it stale, recovery displays the newer 44-byte value, and
sign-out/erasure clear workspace gauge state. The final stale-read regression
passed independently (`/home/ubuntu/library-hosted-usage-stale-0151.log`).

While running the complete suite, the added tile exposed an invalid assumption
in the pre-existing device-list render matrix: it expected the devices heading
to be built without scrolling inside a scrollable page. The page had no
overflow exception; the heading was simply below the lazy viewport in French
phone layouts. The matrix now scrolls to that heading and then applies the
same render, long-label, revoked-state and `takeException` assertions. This is
a harness correction, not removal of a product assertion.

Mutation evidence was run against the final assertions:

- Removing the workspace's stale-gauge clear made the focused stale-read
  regression fail with exit 1 because `hosted-usage` remained visible.
  (`/home/ubuntu/library-hosted-usage-mutation-stale-0151.log`)
- Replacing the transport's exactly-one-row condition with unconditional
  acceptance made the shape regression fail with exit 101.
  (`/home/ubuntu/library-hosted-usage-mutation-shape-0151.log`)

Both mutations were restored immediately; the restored shape regression and
focused `cargo clippy -p dutiva-core --no-default-features --features library
--all-targets -- -D warnings` then passed
(`/home/ubuntu/library-core-clippy-final-0151.log`).

## Disposable live evidence

The real-core hosted object validation passed against the disposable Library
Supabase/PostgreSQL/PostgREST/edge/object-store stack on the final client
implementation:

```text
python3 backends/library/supabase/tests/library_hosted_object_client.py
LIBRARY HOSTED OBJECT CLIENT PASSED
```

(`/home/ubuntu/library-hosted-object-client-final-0151.log`)

Within that real authenticated flow, the public core proved:

- immediately after device registration the allowance is exactly
  5,000,000,000 decimal bytes, stored bytes are zero, and the server timestamp
  is non-empty;
- after every chunk of the synthetic item is uploaded and committed, stored
  bytes equal the exact sum of the sealed chunk byte lengths held by the test
  fixture, with the server timestamp no older than the initial reading;
- after hosted-copy removal and object cleanup, stored bytes return to zero;
- the pre-existing recompaction, second-device receive, revocation and erasure
  assertions in that live drill still pass.

The live validation does not use production infrastructure or real member
data.

## Binding, localization and documentation checks

The generated Kotlin binding compiled and its real-core JVM suite passed
33/33 with zero failures/errors
(`/home/ubuntu/kotlin-core-check-0151.xml`;
Gradle output `/home/ubuntu/kotlin-core-check-0151.log`). Expected SQLCipher
wrong-key stderr appears in that log because the suite intentionally tests
wrong-key refusal.

Root Flutter analysis passed with no issues in 8.7 s
(`/home/ubuntu/flutter-analyze-0151.log`). Dart formatting passed over every
changed Dart file with zero changes (`/home/ubuntu/dart-format-0151.log`).
The French review catalogue regenerated and `--check` is up to date at 6,015
strings (`/home/ubuntu/fr-gen-hosted-usage-0151.log`,
`/home/ubuntu/fr-check-hosted-usage-0151.log`). Documentation validation was
clean before this validation record was added
(`/home/ubuntu/docs-check-hosted-usage-0151.log`); the post-record result is in
the final checks below. The acceptance matrix/index checks passed after
updating ADR-0028-L312 (`/home/ubuntu/acceptance-matrix-0151.log`,
`/home/ubuntu/acceptance-test-0151.log`).

## Final tree checks

A complete platform gate run passed on the implementation tree
(`/home/ubuntu/gates-0151-final.log`, exit 0, final marker `== all gates
passed`). That run covers the Rust workspace, feature composition, dependency
security, WASM clippy, JPEG XL, local voice, documentation/static/generated
checks, every Flutter app/package, real-Chrome browser speech tests and the
cross-product browser-isolation regression. Within it, Library's final widget
suite passed 131/131.

The validation record itself was added after that run. Final post-record
checks passed:

```text
dart run tool/check_docs.dart
check_docs: clean (316 Markdown files)

python3 tool/check_acceptance_index.py --matrix-only
exit 0

python3 tool/test_acceptance_index.py
Ran 11 tests; OK

dart run tool/fr_review.dart --check
fr_review: up to date (6015 strings)

dart format --set-exit-if-changed (every changed Dart file)
Formatted 10 files (0 changed)
```

(Logs `/home/ubuntu/docs-check-final-0151.log`,
`/home/ubuntu/acceptance-matrix-final-0151.log`,
`/home/ubuntu/acceptance-test-final-0151.log`,
`/home/ubuntu/fr-check-final-0151.log` and
`/home/ubuntu/dart-format-final-0151.log`.)


## Documentation and acceptance state

`docs/wiki/Library-App.md` now documents when the workspace reads the gauge,
the owner-only RLS boundary, current-versus-unavailable presentation, and the
fact that this display never authorizes upload. `docs/wiki/Core.md` documents
the facade method and its fail-closed response-shape boundary.
`docs/wiki/Backend.md` records the same server-enforcement boundary.
ADR-0028-L312 remains partial, but its outstanding evidence no longer treats
member-facing usage presentation as entirely absent: this validation supplies
exact disposable server-gauge proof plus local bilingual/unavailable
presentation evidence. Release or physical-device usage presentation,
unlimited-on-device scale, production deployment, metadata-byte policy, and
commercial/cost/plan evidence remain outstanding.

No production deployment, production migration, merge, release authorization,
real member data access, real Backblaze account use or hosted-provider
activation occurred.
