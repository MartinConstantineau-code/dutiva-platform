# Validation 0220 — memory change-sequence complete paging

## Reproduced failure

Memory pull used the server-issued monotonic `change_seq` cursor, but treated
any page shorter than the requested 500 rows as completion. The server SQL
itself caps a page at 500, while PostgREST can impose a lower outer response
cap. A 400-row transport cap therefore made the core stop after 400 rows even
when later sequence rows existed.

The focused pre-fix fixture modelled that transport cap with 503 proposed
memories. The uncorrected core retained only 400:

```text
left: 400
right: 503
```

Pre-fix focused log: `/home/ubuntu/memory-prefix.log`, SHA-256
`7d6b78ed1fb17432e794d8274c9f87a07b253498f7579c77731b0f98212b5883`, `rc:101`.

The same uncorrected public core was then run against disposable
PostgreSQL/PostgREST with a real 400-row `PGRST_DB_MAX_ROWS` cap:
`/home/ubuntu/memory-live-prefix.log`, SHA-256
`5a09aa0f9ce1d419524ae523f50898f31a0b48f22949f70454ed0e039f179c75`, `rc:1`.
The direct fixture first response was exactly 400 rows with the final target
absent, and the uncorrected public Wellness core returned
`{"memory_rows": 400, "target_present": false}`.

## Root cause

A short page is not completion when the transport caps the response below the
requested size. Completion requires continuing monotonically increasing
`change_seq` pages until an explicit empty page. Non-increasing or duplicated
sequence evidence must fail closed before any row is applied; otherwise a
malformed server response could repeat cursor state or replace local memory
history with ambiguous partial rows.

## Correction

Memory pull now ends only when a page is empty. Before applying a nonempty
page, the core requires every row's `change_seq` to be strictly greater than
the prior cursor and strictly increasing within the page. A violation fails as
`bad_pagination` before the transaction applies any row. Each valid page is
still applied atomically, and the next pull rereads the durable local cursor.

No public product facade API changed; binding regeneration was not required.

## Evidence

Focused regression log: `/home/ubuntu/memory-focused.log`, SHA-256
`424fad634520fe651097a1212a29af0ef880504fc5f5bf6abe959d81582d11e2`, `rc:0`.
Both regressions pass: complete pull past the 400-row transport cap with a
terminal empty-page request, and duplicated sequence evidence failing closed
without partial application.

Repository-owned disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/memory-live.log`, SHA-256
`ada849c74d6212adf924fb9310b0c2810b8925f512d496301c1f2109e70dd4f8`, `rc:0`.
The fixture replayed the Wellness migration history, capped PostgREST at 400
rows, and proved the direct `portal_memory_v2_changes` first response exactly
400 rows with the final target absent. The real public Wellness core returned
`{"memory_rows": 503, "target_present": true}` through the authenticated
Supabase-shaped transport.

Mutation evidence: `/home/ubuntu/memory-mutations.log`, SHA-256
`7efeefe8904d7bd4f3a345d906b4335c6ed4403e3308f43a15202a6d12dde3dc`, `rc:0`,
2/2 detected, 2/2 controls passed, byte-exact restoration. The detected
mutations restored capped short-page completion and skipped monotonic sequence
validation.


Static contracts: `/home/ubuntu/memory-static.log`, SHA-256
`c7362ac80af1d28932b781d1f261def4b53597382b1adeee72f35a6d1bc6abf9`, 62/62
passed, `rc:0`. The first three transferred static assertions failed because
Markdown line wrapping/capitalization did not match the exact wording probes;
the documentation wording and assertion capitalization were corrected rather
than weakening the product assertions. The failure logs are preserved at
`/home/ubuntu/memory-static-first-failure.log` (SHA-256
`ac8486e3e75e130c3da3b0d7f594780f868de1f80b7f0615d6ebd477b51074f8`),
`/home/ubuntu/memory-static-second-failure.log` (SHA-256
`f3d2a721e1280125b87c6d3762147116596a3daf1f0093070fb207a0adb8a0b4`) and
`/home/ubuntu/memory-static-third-failure.log` (SHA-256
`c7336039514932ef9be6d8b13e23ca268a54212bb1024f654ac113eb0f9f748f`).


Strict Rust evidence: `/home/ubuntu/memory-rust-strict.log`, SHA-256
`5f30b2b86207769a9291088e5c252085b4273af79ad4f377ff0402a802083789`, `rc:0`:
rustfmt, strict all-products clippy and 1,206 library tests passed with 10
ignored. The first strict run exposed a test-only `assert_is_empty` clippy
failure in the new duplicate-evidence regression; the assertion was corrected
rather than weakening the product assertion. The invalidated first log is
`/home/ubuntu/memory-rust-strict-first-failure.log`, SHA-256
`1b66e7d0c0239e541797020440cce3a3e396ca53d8290a9c6769d5a97adb11d1`.

Documentation validation: `/home/ubuntu/memory-docs.log`, SHA-256
`c20a837723b4ccedc54c3d2b75fa8ee6269e5def35c80a1bdbee98f38bd91572`, 383
Markdown files clean, `rc:0`.


Transferred-tree focused evidence: `/home/ubuntu/memory-focused-main.log`,
SHA-256 `55077e9d49673210a92b50c8f08421cc77fe7f2171e6b90294e44318d76cbbc4`;
both regressions passed independently, `rc:0`.

Transferred-tree live PostgreSQL/PostgREST evidence:
`/home/ubuntu/memory-live-main.log`, SHA-256
`ada849c74d6212adf924fb9310b0c2810b8925f512d496301c1f2109e70dd4f8`, `rc:0`.
It repeated the exact 400-row direct cap and the corrected public-core result
`{"memory_rows": 503, "target_present": true}`.

Transferred-tree static contracts: `/home/ubuntu/memory-static-main.log`,
SHA-256 `ebcbfa48905852ce67c0a4dba60198e8a1699bf36845673b97075fd17ce06ff9`,
64/64 passed, `rc:0`.


Transferred-tree strict Rust evidence:
`/home/ubuntu/memory-rust-strict-main.log`, SHA-256
`e116325002f90ae220299f3bee700d1e7006b59f61523142fb183af5e094ea1d`, `rc:0`:
rustfmt, strict all-products clippy and 1,214 library tests passed with 10
ignored.

Transferred-tree documentation validation:
`/home/ubuntu/memory-docs-main.log`, SHA-256
`a1db53f90969c2a88f55cc38eba0a7d3a25b8743eaec118a48c5407fe65b7ae2`, 385
Markdown files clean, `rc:0`.

Canonical full gates: `/home/ubuntu/memory-gates.log`, SHA-256
`fe932955a958a77d47e5fa8e093a1dc307a0e0b81a2159c24bbb67b32d7feea3`, `rc:0`.
The complete ordered gate list passed, including the required browser matrices
and native Linux runtime drill.

Remaining evidence to record before closure: controlled pipeline and issue
evidence.

## Boundary

This validation covers completeness and sequence integrity of memory pulls.
It does not make the multi-request pull one snapshot-isolated transaction,
does not change the memory consent/versioned-write contract, and does not
deploy or migrate a production backend. This is synthetic disposable
PostgreSQL/PostgREST evidence, not hosted Supabase, production deployment or
member-data evidence.
