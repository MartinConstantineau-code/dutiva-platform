# Validation 0247: Wellness feed-pool keyset paging

## Defect

Wellness feed-pool reads used a timestamp-only `p_before` cursor. When a
30-post Following page ended inside an equal-`published_at` group, the strict
older-than SQL boundary excluded every remaining post at that timestamp. The
app also chose the first post at the minimum visible timestamp rather than
the last post in posting order, so even a composite cursor could have started
from the wrong boundary row. Visible server-held feed history was silently
omitted.

## Reproducible failure

Exact raw-transport regression evidence:
`/home/ubuntu/feed-pool-prefix-unit.log`, SHA-256
`f0b92d819023b8b8870d5c9aab618d6c19cdcf8ddaadd3fa42cff712f7637389`, rc101.
The uncorrected remote implementation sent the whole composite cursor as the
`timestamptz` `p_before` argument, sent no `p_before_id`, and did not reject
malformed composite cursor evidence before the network. Two of three focused
raw-transport regressions failed; the legacy timestamp-only compatibility
control passed.

Disposable PostgreSQL/PostgREST reproduced the defect through the real
migration history, JWT/RLS path and public facade:
`/home/ubuntu/feed-paging-live-prefix.log`, SHA-256
`177bd80c6d345fc31df5fba10f0073db8de29cd05948c34170ab4e47b24e70bf`, rc1.
The direct first RPC page returned 30 rows. With 31 same-timestamp posts, the
legacy timestamp cursor returned an empty second page: only 30 distinct posts
were visible and `complete:false`.

## Root cause

`for_you_pool` and `following_pool` ordered only by `published_at` and used a
strict timestamp-only `< p_before` boundary. A page boundary inside an
equal-timestamp group had no representation. The client had no `p_before_id`
transport argument. In the Flutter screen, the cursor scan compared only
timestamps and therefore retained the first rather than last post in an
equal-timestamp page.

## Correction

The feed-pool migration now orders by `published_at` descending and `id`
descending. Both pool functions accept an optional trailing `p_before_id`;
equal-timestamp rows strictly behind that id remain visible. A caller that
omits it keeps legacy timestamp-only semantics, so older clients do not gain
a new failure mode. The remote client parses composite `published_at|id`
cursors, sends the timestamp and id in separate RPC arguments, and rejects
malformed composite evidence before the network as `InvalidPost`. The
Following screen now uses the last visible post in posting order and sends
its composite cursor. No facade signature changed.

## Regression and integration evidence

Corrected raw-transport regression evidence:
`/home/ubuntu/feed-pool-focused.log`, SHA-256
`b9fd7cffee015e9d1f3ee4257d74098305f337fb5fef2dfef87f381fb8f32863`, rc0:
all three raw-transport regressions pass for `following_pool`, with the same
composite-argument coverage also exercising `for_you_pool`; malformed
composite cursor evidence is refused before any network request and a legacy
bare timestamp keeps timestamp-only semantics.

Corrected disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/feed-paging-live.log`, SHA-256
`ab1019667c0fa637044a63beec50381371f6accdfc455dbc3e28da1e7512aadd`, rc0.
The real migration chain replayed, including
`20261224000000_feed_pool_composite_cursors.sql`; the real public Wellness
facade saw all 31 same-timestamp posts across two RPC pages
(`first_count:30`, `second_count:1`, `overlap_count:0`, `distinct_count:31`,
`complete:true`).

Facade regression evidence:
`/home/ubuntu/feed-api-focused.log`, SHA-256
`ff6ffb5fc3659ea1037e3f61126492821cf6b4d6ddf3cb030dedd824c9d3ffef`, rc0:
the public facade includes the equal-timestamp older post for a composite
cursor and rejects malformed composite cursor evidence.

Widget regression evidence:
`/home/ubuntu/feed-widget-focused.log`, SHA-256
`50b0e552d2ae885552b626a29208f6294a7a42cf5ad5021e6f28dcbdd01fdd83`, rc0:
Following orders newest first, sends the exact composite cursor for the last
visible boundary post, and the older equal-timestamp post remains reachable.

Migration-contract evidence:
`/home/ubuntu/feed-migration-contract.log`, SHA-256
`9b85d43cfcec6dfcb127231e3bb8604b6db936710f23879f4efbfd39afb425d8`, rc0.

Initial static-contract evidence:
`/home/ubuntu/feed-paging-static-initial.log`, SHA-256
`248e9b6ee21cd9b09084cc996047f63e1b188d7aa8eb3fd5e852e75e9f33ceb0`, rc0,
89/89 tests. Final static-contract evidence will be recorded after the last
documentation update.

Mutation evidence:
`/home/ubuntu/feed-pool-mutations.log`, SHA-256
`c01300d6039699a8bbc9bb9b7e5c6e003350197014011692571a70e9e8dc85d1`, rc0:
4/4 compile-valid or SQL-valid product mutations were detected, corrected
Rust/widget/live controls passed before mutation, edited sources were restored
byte-exactly, and final Rust/widget controls passed. The mutations separately
omitted the cursor id RPC argument, disabled composite cursor validation,
removed both SQL equal-timestamp tie clauses and made the Following screen
send a timestamp-only cursor. An earlier partial SQL mutation removed only
the unused `for_you_pool` clause and survived; it is preserved as invalid
mutation evidence at
`/home/ubuntu/feed-pool-mutations-invalid-partial-sql.log` and is not product
evidence.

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
`/home/ubuntu/feed-paging-main-final.log`, SHA-256
`d6aa307462ad1bd650145377c92eabfb2bacd53bfb1ca78283000137f2d35ccb`, rc0:
disposable PostgreSQL/PostgREST, all 31 equal-timestamp feed posts returned
across two pages, no overlap, complete true, and the legacy timestamp-only
cursor control returned status 200.

Migration-contract evidence:
`/home/ubuntu/room-feed-migration-contract-main.log`, SHA-256
`2dea8477c6dd217e4e6baaf333507a94e1a58ab8e29904233a99b9ad6ce64e98`, rc0.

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

This validation covers only Wellness feed-pool paging and the Following
screen's older-page cursor. It does not change room-thread reads, feed
ranking, posting, moderation, follow/block authorization, encryption or other
server-side constraints; does not deploy a migration; and does not authorize
merge/release. Fixtures are synthetic and disposable.
