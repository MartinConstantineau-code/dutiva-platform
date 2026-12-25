# Validation 0222 — inbox preview keyset paging

## Defects

Two independent inbox-preview reads could hide a conversation's true latest
activity when PostgREST capped one scan response:

1. The private-note inbox issued one global preview scan over the member's
   note threads, newest first, limited to 500 rows. A server-side row cap
   below 500 could fill that response with rows from one busy thread, so a
   second thread's latest note was never read and its preview/date stayed
   absent or stale.
2. The server-held Mira conversation inbox used the same shape with a
   400-row scan. A cap below 400 could likewise hide another conversation's
   latest message. Hosted inference remains off in production-shaped
   binaries, so this remote branch is not the current production facade
   path; it is still the exact transport branch used when the core's
   server-hosted conversation mode is selected and must be correct.

## Root cause

Both reads treated one bounded collection response as though it were a
complete scan of every thread. Neither continued by a unique keyset cursor,
validated pagination evidence, nor stopped only after every thread had a
latest row or an empty page proved completion.

## Correction

Private-note and server-held Mira inbox previews now scan newest-first by
`(created_at desc, id desc)` and continue with the shared quoted
`(created_at, id)` PostgREST keyset filter. Each scan:

- keeps only the first row seen for each thread, which is that thread's
  latest row under the ordering;
- continues until every thread has been found or an empty page proves the
  scan complete;
- validates canonical lowercase UUID and RFC 3339 cursor evidence;
- fails closed as `bad_response` for malformed server key evidence and as
  `bad_pagination` for duplicated or non-descending rows.

This is complete multi-request keyset paging, not snapshot isolation.

## Evidence

Exact pre-fix private-note regression:
`/home/ubuntu/notes-inbox-prefix.log`, SHA-256
`88e77e7934718946d78c82886c68d65136184144a906aaebef3ae09300cfec33`,
`rc:101`: with 500 newer rows in the first thread and one older target row in
the second, the second thread's `last_at` was `None` instead of
`2026-12-20T01:00:00Z`.

Exact pre-fix server-held Mira regression, reconstructed byte-for-byte and
then restored byte-for-byte: `/home/ubuntu/mira-inbox-prefix.log`, SHA-256
`b02262b102e6c43827b0775aaf2292da0bc021b21bd1ca51363185e435ea7686`,
`rc:101`: the second conversation still carried its thread creation time
`2026-12-19T01:00:00Z` instead of its true latest message time
`2026-12-20T01:00:00Z`.

Final focused regression evidence:
`/home/ubuntu/inbox-preview-focused.log`, SHA-256
`a2a5101ee150a97b83d94cafa23966ab8b06f1d8165b66517b93b257da1cfc72`, rc0:
both capped private-note and server-held Mira inbox regressions pass.

Disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/inbox-preview-live.log`, SHA-256
`4b2f42488044d0b80972e7dc3a182d4b354d6fd4cdf096fd3009e7f8700b38d1`, rc0.
The fixture replayed the Wellness migration history and capped PostgREST at
40 rows. Direct first responses were exactly 40 rows with the target rows
absent for both note and Mira scans. The corrected public Wellness facade
returned both note threads, the target thread's latest instant
`2026-12-20T01:00:00+00:00`, and `target_last_from_them: true`. The
server-held Mira probe returned both conversations, the same target instant,
the exact preview `Latest in second Mira thread`, and role `mira`.

Timestamp comparison is by instant and normalized to `Z` for the harness's
exact expected object; `+00:00` and `Z` are equivalent RFC 3339 transport
representations, not a product difference. The first integration harness
attempts exposed three harness defects, corrected before acceptance: two
note threads cannot share one member pair under the server's uniqueness
constraint, the ignored Rust live probe filter must match the test path, and
timestamp equality must not depend on the offset spelling.

Hosted inference remains off in production-shaped binaries. The live Mira
probe is therefore an explicitly ignored Rust test running in the core's
test-only server-hosted configuration against real PostgreSQL/PostgREST; it
makes no inference request and does not change or weaken the production
hosted-AI posture. Private notes are exercised through the ordinary public
Wellness facade.

Mutation evidence: `/home/ubuntu/inbox-preview-mutations.log`, SHA-256
`ba06336af3f25492fe670c7a9749d3f90b3f1c3233f8c8cdddc9c007be3a5b08`, rc0:
6/6 product mutations were detected and the corrected control passed. The
mutation set covers removed continuation filters, first-page termination and
dropped latest-row recording in both implementations; both edited Rust source
files were restored byte-exactly.

Focused static-contract evidence:
`/home/ubuntu/inbox-preview-static-focused.log`, SHA-256
`2e6d7ddd4435c1de7d55bbffd23b12963d77678d5dc2e26b439d261c11109d27`, rc0.

Transferred focused regression evidence:
`/home/ubuntu/inbox-preview-focused-main.log`, SHA-256
`c9b4c6b372cb2cac8f042373eb53255ad6076520fd5a0fbc343970d584b60ecc`, rc0:
both new capped-inbox regressions pass together with the validation-0221
capped note-thread control.

The first transferred strict-Rust attempt,
`/home/ubuntu/inbox-preview-rust-strict-first-failure.log`, SHA-256
`1d46f556a32f16e635cb0721d4174f27aff20558c3aa10be6775cc72bc26c265`, had fmt
rc0 but clippy rc101: the notes probe accepted the expected target timestamp
used by the outer harness without marking that intentionally unused input.
The probe now marks it `_target_at`; semantic instant equality remains
enforced by the disposable integration harness rather than weakened.

Final strict Rust evidence:
`/home/ubuntu/inbox-preview-rust-strict-main.log`, SHA-256
`f3274d34324143c2ed1920554b03e5864606e1480b624ffbefc5087cffd06742`, with
`cargo fmt --all --check` rc0, `cargo clippy --all-targets -- -D warnings`
rc0 and workspace `cargo test` rc0.

Full static-contract evidence:
`/home/ubuntu/inbox-preview-static-main.log`, SHA-256
`5a4e470e149750bcb7ed23f51431bead2881137a9cc930c9eae6a65c912ee881`, rc0,
66/66 tests.

Documentation validation:
`/home/ubuntu/inbox-preview-docs-main.log`, SHA-256
`13c81ef7189119eb2f7b7759fb9ffa8e164efdebc3d4e7b0ad18099585628c4f`, rc0,
`check_docs: clean`.

Canonical full gates: `/home/ubuntu/inbox-preview-gates-main.log`, SHA-256
`cedd54549dd1a220a83b6e5c3518c25098472875bfa4b7c0d9bbd12f3c505d2d`, rc0,
`all gates passed`, including the required browser matrices and Linux native
runtime drill.

Controlled pipeline and issue evidence remain to be recorded before closure.

## Boundary

This validation covers complete preview scans for already listed inbox
threads. It does not claim that the thread-list reads themselves are
uncapped, does not make the scans snapshot-isolated, does not activate
hosted AI, does not deploy a migration, and does not authorize merge or
release. Fixtures are synthetic and disposable.
