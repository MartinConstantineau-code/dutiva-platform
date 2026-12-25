# Validation 0155: Library encrypted metadata-byte measurement

Date: 2026-12-21

## Scope

This validation covers exact measurement and reporting of the sealed
item/collection record bytes Library stores for one member. It includes the
database rollup, migration backfill, member-readable usage row, ciphertext
export metadata, edge validation, core type/transport, both binding surfaces,
and the bilingual hosted-storage presentation.

This validation deliberately does **not** decide whether encrypted
item/collection metadata bytes count toward the fixed decimal 5 GB allowance.
The implemented measurement is reporting evidence only: it is not added to
`stored_bytes`, does not authorize or refuse an upload, and does not invent the
commercial/product policy decision. It is local disposable evidence, not
production deployment, real Backblaze account/lifecycle/cost evidence,
physical-device evidence, or real member-data evidence.

## Reproduction and root cause

The regression was written before the implementation. It applied the initial
Library schema, inserted exact 40-byte item ciphertext and 45-byte collection
ciphertext rows, then applied the new migration shape and required an exact
85-byte measurement. Before the implementation the reproduction failed exactly
because no such measurement existed:

```text
psql:/repo/backends/library/supabase/tests/library_metadata_usage_test.sql:47: ERROR:  column "metadata_bytes" does not exist
```

(`/home/ubuntu/library-metadata-reproduction-0155.log`)

The root cause was a missing architectural layer rather than a UI formatting
problem: `shelf_usage` measured only deduplicated chunk bytes, item/collection
ciphertext rows had no server-maintained byte rollup, the export and usage
transport did not carry such a measurement, and neither binding surface could
represent it.

## Implemented correction

Validation also exposed a separate executable harness defect: the documented
Kotlin command's relative `DUTIVA_LIB_DIR=../../target/debug` was passed through
to the test worker unchanged, where it no longer resolved to the repository's
native library. The pre-fix documented invocation made all 33 JVM binding tests
fail with `libdutiva_uniffi.so` not found
(`/home/ubuntu/kotlin-relative-libdir-0155.log`). The Gradle test harness now
resolves a relative `DUTIVA_LIB_DIR` against the root project before passing it
to JNA. This is a harness correction only; no test assertion was weakened.

Migration `20261221000000_library_metadata_usage.sql` adds a non-negative
server-maintained `shelf_usage.metadata_bytes` column. The migration backfills
existing rows as the exact sum of `octet_length(ciphertext)` over that member's
item and collection records. Insert, replacement and delete triggers maintain
only the byte delta. A row cannot be moved to another member identity; retained
tombstone ciphertext counts while physically stored, and erasure/deletion
subtracts it. Chunk `stored_bytes` and quota accounting are unchanged.

`shelf_export_metadata` now reports the same measurement as `metadataBytes`.
The Library sync edge validates it as a non-negative safe integer and fails
closed on malformed metadata. The authenticated member-visible `shelf_usage`
read carries `metadata_bytes` under the existing RLS boundary; members still
cannot write the rollup directly.

`LibraryHostedUsage` now carries `metadataBytes` through `dutiva-types`, the
Supabase core transport, the Flutter bridge, and the UniFFI adapter. Generated
Dart, Kotlin and Swift binding code was regenerated in the same change. The
hosted Library screen keeps the allowance gauge distinct and adds a separate
bilingual factual line for encrypted records measured separately.

## Regression evidence

The focused SQL regression now passes in a disposable PostgreSQL 18 container
(`/home/ubuntu/library-metadata-fixed-0155.log`). It proves:

- exact 85-byte migration backfill for pre-existing item/collection ciphertext;
- exact positive and negative deltas for replacement, insertion and deletion;
- owner isolation between two member accounts;
- refusal of an attempted metadata-owner move without changing either
  measurement;
- owner read access through the existing usage RLS row;
- member inability to write the server-maintained rollup;
- no change to chunk `stored_bytes` or allowance consumption.

The canonical Library SQL suite passed on the final tree
(`/home/ubuntu/library-sql-metadata-0155.log`), including
`LIBRARY METADATA USAGE PASSED`, `LIBRARY METADATA USAGE RACE PASSED`,
`LIBRARY MIGRATION ROLLBACK PASSED` and the pre-existing Library SQL suites.
The concurrent race drill runs five writers inserting and replacing metadata
rows against the same usage row and retains the exact expected totals
(1,025 bytes after insertion and 1,045 bytes after replacement), with no lost
or duplicated delta. The shared-runner Library SQL job now executes both the
focused measurement regression and the race drill, and the executable CI static
contract suite proves that wiring rather than relying on documentation
(`python3 tool/ci_static_contracts_test.py`, 13/13).

Mutation evidence was run against the final assertions:

- Changing the SQL trigger's byte addition into subtraction made the focused
  regression fail at the first replacement assertion (`got 81, want 89`).
  (`/home/ubuntu/library-metadata-mutation-sql-0155.log`)
- Removing the edge `metadataBytes` shape validation made the malformed-export
  regression fail because the invalid negative measurement returned HTTP 200
  instead of 503. (`/home/ubuntu/library-metadata-mutation-edge-0155.log`)

Both mutations were restored immediately; the restored files are byte-identical
to the validated versions.

## Disposable integration evidence

The disposable PostgreSQL/PostgREST/object-store/edge integration passed on
the final tree (`/home/ubuntu/library-live-metadata-0155.log`), including
`LIBRARY LIVE METADATA USAGE PASSED` and `LIBRARY LIVE EXPORT ERASURE PASSED`.
It compares the authenticated member-visible `shelf_usage.metadata_bytes` value
and export `metadataBytes` with an independent SQL sum of stored item and
collection ciphertext lengths, rather than trusting the rollup implementation
as its own oracle.

The pinned local Supabase end-to-end drill also passed on the final tree
(`/home/ubuntu/library-supabase-metadata-0155.log`), including
`LIBRARY SUPABASE EXPORT PASSED`, `LIBRARY SUPABASE END TO END PASSED` and
`LIBRARY HOSTED OBJECT CLIENT PASSED`. The real-core hosted client validation
inside that drill proves that an initial hosted account has zero metadata
bytes, then after real metadata sync the public core's
`library_hosted_usage().metadata_bytes` exactly equals both the server rollup
and the independent SQL ciphertext-length sum.

The Library edge Deno suite passed 79/79
(`/home/ubuntu/library-deno-metadata-0155.log`), including exact export
transport of `metadataBytes` and fail-closed handling for a negative
measurement.

## Core, binding and product evidence

Focused core evidence passed:

```text
cargo test -p dutiva-core --features shelf hosted_usage --no-fail-fast
test result: ok. 2 passed
```

(`/home/ubuntu/core-hosted-usage-metadata-0155.log`)

It covers exact fake-server transport of allowance/stored/metadata/timestamp,
expired-token renewal, and fail-closed cardinality handling for the usage row.
Focused Library clippy passed with warnings denied
(`/home/ubuntu/library-core-clippy-final-0155.log`).

The generated Kotlin binding compiled and its real-core JVM suite passed 33/33
with zero failures/errors after the harness correction, using the documented
relative `DUTIVA_LIB_DIR` form (`/home/ubuntu/kotlin-relative-libdir-fixed-0155.log`,
JUnit XML `/home/ubuntu/kotlin-core-check-0155.xml`). Swift generated source was
regenerated, but no Swift compile claim is made because a Swift toolchain is not
installed on this VM.

The focused English/French widget regression passed after the final bilingual
copy (`/home/ubuntu/library-flutter-metadata-focused-0155.log`). It proves the
hosted screen shows the allowance gauge and the separate exact metadata-byte
line without conflating them, and that the value refreshes after manual sync.
The complete hosted app-test suite passed 126/126 after the measurement line
(`/home/ubuntu/library-widget-final-0155.log`). The first full-suite run exposed
that the taller usage tile can place device-management rows outside the initial
phone viewport; the affected tests now explicitly scroll those rows into view
before asserting or using them, preserving the same user-facing requirements
instead of weakening them.

Migration transaction-contract and SQL-aware migration scanner checks passed
(`/home/ubuntu/library-migration-contract-metadata-0155.log`,
`/home/ubuntu/migration-scanner-metadata-0155.log`). Documentation validation
was clean before this validation record was added
(`/home/ubuntu/check-docs-prefix-0155.log`). The ADR acceptance matrix now
records validation 0155 under ADR-0028-L312 while keeping the metadata charging
decision and commercial/cost evidence outstanding; matrix-only acceptance-index
validation and its mutation tests passed
(`/home/ubuntu/acceptance-index-matrix-0155.log`,
`/home/ubuntu/acceptance-test-0155.log`). A full current-ADR source-excerpt
check is not claimed here because that snapshot is intentionally historical;
the enforced gate is matrix-only.

## Final tree checks

A first final-tree attempt reached the generated French-review gate and
correctly failed because the new bilingual string had not yet been regenerated
into the review catalogue (`/home/ubuntu/gates-0155-final.log`). The catalogue
was regenerated with `dart run tool/fr_review.dart`; this is required generated
evidence, not a bypass. A second attempt then ran through most Library widget
coverage and exposed the viewport/lazy-list test issue described above
(`/home/ubuntu/gates-0155-final2.log`). During the next run, review of the
final merge-gate surface exposed that the new SQL regressions were not yet in
the shared-runner Library SQL job; that run was intentionally stopped, the CI
wiring and executable static contract were added. The final corrected tree
then completed `tool/gates.sh` successfully end to end, including Rust format,
clippy, tests, feature composition, dependency advisory/ban/source checks,
WASM/JPEG-XL/local-voice gates where their inputs are present, documentation
and acceptance-index checks, backend/migration/static contracts, generated
catalogues, Flutter format/analyze/tests across every app and package, the real
Chrome browser-speech suite, and cross-product browser isolation. The Library
portion passed 131/131 tests across its test files, and the run ended with
`== all gates passed` (`/home/ubuntu/gates-0155-final4.log`).

## Boundaries

No production deployment, production migration, real member data, hosted AI
provider, real Backblaze account, release authorization, or merge occurred.
The allowance/commercial policy decision remains open. In particular, this
validation does not decide whether metadata bytes count toward the fixed
5 GB allowance, whether tombstone retention policy should change, or what
provider cost/model follows from the measurement.
