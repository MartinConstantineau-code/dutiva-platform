# Validation 0227 — blocked-member keyset paging

## Defect

The private-note inbox read the member's blocked-member list in one unordered,
unbounded-looking response. PostgREST can still cap that response. Rows past
the cap were silently absent, so the member could not see or unblock every
server-held blocked member even though the server still enforced the block.

## Root cause

The read treated one collection response as complete. It had no deterministic
unique ordering, no keyset continuation, and no validation of malformed,
duplicated or non-ascending server pagination evidence.

## Correction

The core now reads blocked members in ascending `blocked_id` keyset pages,
explicitly bounded at 500 rows per request, until an empty page proves
completion. `blocked_id` is the unique tie-breaking key in the server's
`(blocker_id, blocked_id)` primary key for this owner-filtered read. Each row
must be a canonical lowercase UUID; duplicated or non-ascending evidence fails
closed as `bad_pagination`, and malformed key evidence fails closed as
`bad_response`. This is complete multi-request keyset paging, not snapshot isolation. No public facade signature changed.

## Evidence

Exact pre-fix regression:
`/home/ubuntu/blocked-prefix.log`, SHA-256
`ad9194bd2a97434c0c2b85d7d2a0f8a10400e00ab715219d9b370f5313d9b797`, rc101:
with 151 server-held rows and a 100-row fake-transport cap, the public inbox
returned 100 rows instead of 151.

Focused corrected regression evidence:
`/home/ubuntu/blocked-focused.log`, SHA-256
`f271e5cd93ca78b72038817544aa96e0217e94407dd48bc2ceeed2d611762a66`, rc0: the capped list,
malformed-evidence fail-closed regression and duplicated-evidence fail-closed
regression pass.

Disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/blocked-live.log`, SHA-256
`27285e80f63a3fc91f0b555f2af8ea23327672c0a4c49983eb8bb242376ab753`, rc0.
The fixture replayed the Wellness migration history and capped PostgREST at
40 rows. The direct ascending first page contained exactly 40 rows without
the highest-key target. The real public Wellness facade returned all 41
blocked members, including the target with exact handle `blocked-target`.
The first integration attempt used the wrong Cargo example target spelling
and is preserved as `/home/ubuntu/blocked-live-target-name-invalid.log`; it
is harness evidence only, not product evidence.

Mutation evidence: `/home/ubuntu/blocked-mutations.log`, SHA-256
`022d364160bb75ea0afab4cf564fbd44bb5c051a4d7421dedd90625ba91199e1`, rc0:
3/3 compile-valid product mutations were detected, the corrected control
passed, and the edited Rust source file was restored byte-exactly. The
mutations separately stopped after the first page, disabled the keyset cursor
filter, and dropped every collected row.

Transferred focused regression evidence:
`/home/ubuntu/cumulative-focused-main-final.log`, SHA-256
`f54760973667c49aa79816ed15c00aca9fff7ccb891db13ccab9da9a85b4060f`, rc0.
The grouped final run passes 3 blocked-member, 3 note-request, 10
Press/Ops/HR invitation and 3 Sentinel invitation regressions.

Cumulative strict Rust evidence:
`/home/ubuntu/sentinel-rust-strict-scratch.log`, SHA-256
`fd1d7e2480aa272453e16c832a15bb03b2508d01123c940a95d086b6f312046e`, rc0:
format, clippy with warnings denied and workspace tests passed, including
1,254 first-library tests passed and 12 ignored.

Transferred static-contract evidence:
`/home/ubuntu/cumulative-static-main-final.log`, SHA-256
`86d778923437f60edb360299f08d597ecff680a002ff776d0ce85f38d128f3e5`, rc0,
73/73 tests.

Documentation validation:
`/home/ubuntu/cumulative-docs-main-final.log`, SHA-256
`6dc1eb548182c6709531218001acf4fee73f9cbfdfa285a692082d7ec66316c0`, rc0,
395 Markdown files clean.

Canonical full gates: `/home/ubuntu/cumulative-gates-main.log`, SHA-256
`b33fcc5171d8cd3a939e9541d6baec88f0b1a44cc8fb99a25d1aee9ec22a5dd6`, rc0. The one canonical run covered the batched validations
0227-0231, including the required browser matrices and native Linux runtime
drill.

Controlled pipeline:
[`3242906442`](https://gitlab.com/martin.constantineau/dutiva-platform/-/pipelines/3242906442)
passed 39/39 executable jobs; manual `voice-tuning` and `voice-local` were
not run. Five Deno jobs initially failed before product execution because
Docker Hub rate-limited image pulls, and those exact jobs passed when retried
after the pinned image was locally available. Issue evidence is posted at
[issue #3 note 4566874822](https://gitlab.com/martin.constantineau/dutiva-platform/-/issues/3#note_4566874822).

## Boundary

This validation covers only the blocked-member collection read. It does not
change server-side block enforcement. The note-request collection is
validated independently in validation 0228. Multi-request keyset paging is
complete but not snapshot isolation. This validation does not deploy a
migration or authorize merge/release. Fixtures are synthetic and
disposable.
