# Validation 0246: Wellness room-thread keyset paging

## Defect

A Wellness community room read older top-level threads by a timestamp-only
`published_at` cursor. When more than 30 threads shared one timestamp, the
first page ended inside that timestamp group and the strict older-than filter
excluded every remaining thread at the same timestamp. The app therefore
silently omitted visible room history even though the server still held it.

## Reproducible failure

Exact raw-transport regression evidence:
`/home/ubuntu/room-thread-prefix-unit.log`, SHA-256
`53f98c73f58f7b4018be2522520135a9c4667eb82252a399fb17c3af8616769a`, rc101.
The uncorrected remote implementation had no `id.desc` tie-breaker, encoded
the composite cursor as one timestamp-like `published_at=lt` value, and did
not reject malformed composite cursor evidence before the network. Two of
three focused raw-transport regressions failed; the legacy timestamp-only
compatibility control passed.

Disposable PostgreSQL/PostgREST reproduced the defect through the real
migration history, JWT/RLS path and public facade:
`/home/ubuntu/room-paging-live-prefix.log`, SHA-256
`4813772adc456852bdfac6bf5e16873bc5e21c3cadbf199603b3a30904fc7738`, rc1.
The direct first page returned 30 rows. With 31 same-timestamp threads, the
uncorrected public facade's legacy timestamp cursor returned an empty second
page: only 30 distinct threads were visible and `complete:false`.

## Root cause

The room query ordered by pinned state and `published_at` without a unique
tie-breaker and then applied a strict timestamp-only `< published_at` cursor.
A page boundary inside an equal-timestamp group had no representation. The
app also supplied only the timestamp, so even a server-side composite filter
could not have identified the boundary row.

## Correction

At this validation stage, room-thread reads were corrected to order by
pinned state, `published_at` descending and `id` descending. The public
facade accepted a composite `published_at|id` cursor and encoded it as the
backward keyset disjunction: `published_at < cursor_timestamp OR
(published_at = cursor_timestamp AND id < cursor_id)`. Malformed composite
cursor evidence failed before the network as `InvalidPost`. A bare timestamp
remained accepted for legacy callers and kept timestamp-only semantics. The
Wellness room screen passed the last dated thread's composite cursor. No
facade signature changed. Validation 0248 below completes the pinned and
null-timestamp ordering components; the final current cursor format is
documented in `docs/validation/0248-room-cursor-ordering-completion.md` and
the wiki.

## Regression and integration evidence

Focused corrected raw-transport regression evidence:
`/home/ubuntu/room-thread-focused.log`, SHA-256
`a1f23e2df625a36acde54ce2c06c13a61422ec2f4c2635b5ed61e1a4d3d67bd0`, rc0:
all three raw-transport regressions pass. Composite keyset evidence carries the
`id.desc` tie-breaker and encoded equality tie clause; malformed composite
cursor evidence is refused before any network request; a legacy bare timestamp
keeps timestamp-only semantics.

Corrected disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/room-paging-live.log`, SHA-256
`4c941edf05513e057bc388918706a3e27d32c6760fc103c6f5fe3c4803e4f45d`, rc0.
The real public Wellness facade saw all 31 same-timestamp threads across two
pages (`first_count:30`, `second_count:1`, `overlap_count:0`,
`distinct_count:31`, `complete:true`) through the same fixture whose direct
first page returned only 30 rows.

Facade regression evidence:
`/home/ubuntu/room-api-focused.log`, SHA-256
`ace549bc413bafe9f6908a700613a5b7ea39a70d105a170103e713de86c31001`, rc0:
the public facade includes the equal-timestamp older thread for a composite
cursor and rejects malformed composite cursor evidence.

Widget regression evidence:
`/home/ubuntu/room-widget-focused.log`, SHA-256
`e9d2db9a0eebed94e132f05b78567bf60ae20232dfa9fa7b40ae7cf45c3a3a3d`, rc0:
the room screen asks for its older page with the exact composite cursor and
the 31st same-timestamp thread remains reachable through the bounded-list
disclosure.

Mutation evidence:
`/home/ubuntu/room-thread-mutations.log`, SHA-256
`35285b7e12693812324b930d39728533639d77d010b934f9a08ba51a0dbac9ce`, rc0:
4/4 compile-valid product mutations were detected, the corrected Rust and
widget controls passed before and after restoration, and both edited sources
were restored byte-exactly. The mutations separately removed the `id`
ordering tie-breaker, collapsed composite paging to timestamp-only paging,
disabled malformed cursor validation and made the room screen send a
timestamp-only cursor.

Static-contract evidence:
`/home/ubuntu/room-thread-static.log`, SHA-256
`2d35c6cc37a0ee45ff2a638cfff47ca394c584d04e36ab632471b804f680714d`, rc0,
88/88 tests.

Documentation validation:
`/home/ubuntu/room-thread-docs.log`, SHA-256
`d476119bcb1750d8f66e8dbec7180a21d9367c37d0749814aef3d97bacf91798`, rc0:
`check_docs: clean (414 Markdown files)`.

Strict Rust evidence:
`/home/ubuntu/room-thread-rust-strict-final.log`, SHA-256
`949519ce78f3dc5e45409aa449cf07fa7c16a2f6362109bc94d0190adab1829c`:
`fmt_rc:0`, `clippy_rc:0`, `test_rc:0`; 1,301 first-library tests passed and
15 were ignored in the feature-complete composition, with warnings denied.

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
`/home/ubuntu/room-paging-main-final.log`, SHA-256
`9b61582db0e425ab02af1afa1126eaf06961998c89eea1ce38889cf1573b9b9d`, rc0:
disposable PostgreSQL/PostgREST, all 31 equal-timestamp room threads returned
across two pages, no overlap, complete true.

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

This validation covers the equal-`published_at` tie defect in paging of
top-level Wellness room threads. Validation 0248 completes the same ordering
key for pinned-overflow and author-visible unpublished rows; the final
implementation therefore carries `published_at|id|pinned` rather than only
the two-part cursor first introduced here. This validation does not change
thread replies, posting, moderation, feed ranking, following pool reads,
blocking, encryption or server-side constraints; does not deploy a
migration; and does not authorize merge/release. Fixtures are synthetic and disposable.
