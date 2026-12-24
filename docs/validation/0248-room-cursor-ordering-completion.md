# Validation 0248: Wellness room cursor ordering completion

## Defect

The first room-thread keyset correction still did not represent the whole
server ordering. Room threads sort by pinned state first, then
`published_at` with null values last, then `id`. The cursor carried only
`published_at` and `id`, and the continuation request forced `pinned=false`.
If more than one page of threads was pinned, every pinned thread behind the
first page boundary was silently unreachable. Author-visible unpublished
rows also have no `published_at`; they could not be represented in the
cursor at all.

## Reproducible failure

Disposable PostgreSQL/PostgREST reproduced the pinned-overflow defect through
the real migration history, JWT/RLS path and public facade:
`/home/ubuntu/pinned-room-live-prefix.log`, SHA-256
`e7d0f2eb56627d14df9b704b5717729d8117ab8333fce52db54abc27ef6d310f`, rc1.
With 31 same-timestamp pinned threads, the direct first page returned 30
rows but the public facade's composite two-part cursor returned an empty
second page: only 30 distinct threads were visible and `complete:false`.

## Root cause

The cursor was not a key for the actual ordering. It omitted the leading
pinned ordering component and had no representation for null `published_at`
values. Forcing `pinned=false` was correct only after an unpinned boundary;
it was wrong when the boundary itself was pinned.

## Correction

Room-thread cursors now carry `published_at|id|pinned`. An empty
`published_at` represents an unpublished author-visible row. The PostgREST
filter follows the complete ordering: rows in a lower pinned group, rows
behind the timestamp in the same pinned group, null timestamps after
non-null timestamps, and the `id` tie-breaker inside equal keys. A legacy
two-part composite cursor remains accepted as an unpinned boundary, and a
bare timestamp keeps timestamp-only semantics for older callers. The room
screen and validation probe use the last visible thread in posting order,
including its pinned state and null timestamp state. No facade signature
changed.

## Regression and integration evidence

Focused corrected raw-transport and facade regression evidence:
`/home/ubuntu/pinned-room-focused.log`, SHA-256
`3f645269ec0e0ab218240720cd107c45ad7b266aa1a4f0692e2273bf01a61132`, rc0:
10 focused regressions pass, including complete pinned ordering, legacy
two-part compatibility, null-timestamp ordering, malformed pinned evidence,
pinned overflow and unpublished-row overflow.

Corrected disposable PostgreSQL/PostgREST pinned-overflow integration:
`/home/ubuntu/pinned-room-live.log`, SHA-256
`1fdd1491b661016c45b0ad57fa6279b8529f661f2139ef71c63f682f438e4537`, rc0.
The real public facade saw all 31 same-timestamp pinned threads across two
pages with no overlap.

Corrected disposable PostgreSQL/PostgREST unpublished-overflow integration:
`/home/ubuntu/held-room-live.log`, SHA-256
`c55445123e6dfdfdc21dd19bf00fcf4491f03d6c3272f37fb6c0b0af57f4c2a6`, rc0.
The real public facade saw all 31 author-visible held threads across two
pages with no overlap; their null `published_at` state was represented in the
cursor.

Widget regression evidence:
`/home/ubuntu/pinned-room-widget.log`, SHA-256
`5253f652463b8c9493b76ceb67c4ee9fb3ce408178a86d7a0efcb7a8c0f39a02`, rc0:
the room screen sends exact unpinned, pinned and null-timestamp composite
cursors for the last visible boundary thread.

Static-contract evidence:
`/home/ubuntu/room-ordering-static.log`, SHA-256
`02306a1d59cb3c23bc927155fecf93923fcfa23c9b49249bbe0649aacbdacc12`, rc0,
90/90 tests.

Documentation validation:
`/home/ubuntu/room-ordering-docs.log`, SHA-256
`5f2702d924d8d8ff72f62c36c8dfa1fa1a354f4027f782e6b1178fd3788b60fd`, rc0:
`check_docs: clean (416 Markdown files)`.

Mutation evidence:
`/home/ubuntu/pinned-room-mutations.log`, SHA-256
`8c4f62514e69ae8414187eb979345f7cdfa89ae5940547c856b2c5dcd3717d9f`, rc0:
5/5 compile-valid product mutations were detected. Corrected Rust, widget and
pinned/unpublished live controls passed before mutation; edited sources were
restored byte-exactly; final Rust and widget controls passed. The mutations
separately reintroduced pinned-overflow exclusion, removed null-timestamp
ordering, disabled pinned cursor validation, omitted the pinned cursor
component in the room screen, and made the room screen use only dated
boundary rows.

Cumulative strict-Rust evidence (validations 0246-0248, transferred tree):
`/home/ubuntu/room-feed-final-strict.log`, SHA-256
`89ffeeb7893471d1a4a0fcd0f0654f0dda08b2129cd6d76aa57fcbed8b84fa03`:
`fmt_rc:0`, `clippy_rc:0`, `test_rc:0`; 1,310 first-library tests passed and
15 were ignored in the feature-complete composition, with warnings denied.

Transferred widget evidence:
`/home/ubuntu/room-feed-widget-main-final.log`, SHA-256
`6f50d7bebf3ea1f9c3d00a6c03c4aa64ce94927e25be1fdd746e6e0821e65d91`, rc0 for
all four room/feed cursor tests in the transferred tree.

Transferred live integration evidence:
`/home/ubuntu/pinned-room-main-final.log`, SHA-256
`1fdd1491b661016c45b0ad57fa6279b8529f661f2139ef71c63f682f438e4537`, rc0,
all 31 pinned rows returned with no overlap; and
`/home/ubuntu/held-room-main-final.log`, SHA-256
`c55445123e6dfdfdc21dd19bf00fcf4491f03d6c3272f37fb6c0b0af57f4c2a6`, rc0,
all 31 author-visible unpublished rows returned with no overlap, both in
disposable PostgreSQL/PostgREST.

Final static-contract evidence:
`/home/ubuntu/room-feed-static-final.log`, SHA-256
`a3632c64c2d858a3cad9bf7a342476e8f5dd6f2dcd9d961f66345d67b362cd50`, rc0,
90/90 tests.

Final documentation validation:
`/home/ubuntu/room-feed-docs-final.log`, SHA-256
`5f2702d924d8d8ff72f62c36c8dfa1fa1a354f4027f782e6b1178fd3788b60fd`, rc0:
`check_docs: clean (416 Markdown files)`.

Canonical full-gates evidence:
`/home/ubuntu/room-feed-gates.log`, SHA-256
`8076bbdac94b2671ffe96f2671b4d3aedd77e6ab3746e4316dc39a7dd19991b2`, rc0:
`== all gates passed`, including strict Rust, the WASM compositions, JPEG XL
and speech compositions, Flutter analysis/tests, binding checks, migration
contracts, static contracts, generated-artifact checks, browser matrices and
the native Linux runtime drill.

Controlled-pipeline and issue evidence: pipeline
[3244841341](https://gitlab.com/martin.constantineau/dutiva-platform/-/pipelines/3244841341)
passed 39/39 executable jobs on commit
`6d423e24812200ed31655d33cbe91d6f7f984ddf` (manual voice jobs not run);
the ephemeral runner was paused/inactive afterwards. Issue #3 evidence note:
`4570507387`.


## Boundary

This validation covers only the ordering representation used to page
top-level Wellness room threads. It does not change thread authorization,
posting, moderation state, pinned status, feed ranking, reply paging,
encryption or server-side constraints; does not deploy a migration; and does
not authorize merge/release. Fixtures are synthetic and disposable.
