# Validation 0226 — thread-list keyset paging

## Defect

Private-note and server-held Mira inboxes read their conversation lists with
one newest-first response and no continuation cursor. A PostgREST row cap
could make that response contain only newer conversations, so an older
server-held conversation was absent from the member's inbox even though
validation 0222 already made the preview scan complete for the threads that
had been listed.

## Root cause

Both thread-list reads treated one bounded collection response as the complete
list. Neither query asked for a deterministic `(created_at desc, id desc)`
keyset page, continued by the last row, nor validated malformed, duplicated or
non-descending pagination evidence. The private-note list also combined both
membership sides in one `or` filter, which made correct keyset composition
needlessly fragile.

## Correction

Private-note thread membership is now read through two explicit complete
keyset scans, one for `member_a` and one for `member_b`, then merged and
ordered locally. Server-held Mira threads are read through one complete
keyset scan. Each scan:

- orders by `created_at desc, id desc` and requests an explicit bounded page;
- continues with the shared quoted `(created_at, id)` PostgREST keyset filter
  until an empty page proves completion;
- validates canonical lowercase UUID and RFC 3339 cursor evidence;
- fails closed as `bad_response` for malformed server key evidence and as
  `bad_pagination` for duplicated or non-descending rows.

This is complete multi-request keyset paging, not snapshot isolation. The
correction is in the core remote transport layer; no app recomputes the rule
and no public facade signature changed.

## Evidence

Exact pre-fix regression, reconstructed in a detached worktree at the
byte-exact pre-fix baseline and driven by the final harness:
`/home/ubuntu/thread-list-prefix-both.log`, SHA-256
`5457d99881aa31a4ec328e279910e572b82b3cd158177b3cd43650d45923c760`, rc1.
The disposable PostgreSQL/PostgREST fixture capped responses at 40 rows.
Direct first responses for both private-note and Mira thread lists were
exactly 40 rows with the oldest target thread absent. The real public Wellness
facade returned `thread_count: 40` instead of 41 and
`target_thread_present: false`; the target note instant and sender state were
absent. The exact server-held Mira probe then failed because its target
conversation was absent (`unwrap` on `None`). Earlier narrower harness
attempts are preserved separately as `/home/ubuntu/thread-list-prefix.log`
and `/home/ubuntu/thread-list-prefix-harness-error.log` and are not final
evidence.

Disposable PostgreSQL/PostgREST integration on the corrected implementation:
`/home/ubuntu/thread-list-live-final.log`, SHA-256
`4343efe0f7d15deab9446e0e720e287c6927f6889444004359a13d3ec125b838`, rc0.
The same capped fixture replayed the Wellness migration history. The public
Wellness facade returned all 41 note threads with the target present, its
latest instant `2026-12-20T01:00:00+00:00`, and
`target_last_from_them: true`. The explicitly ignored server-held Mira probe
returned all 41 conversations with the same instant, exact preview
`Latest in the oldest Mira thread`, and role `mira`. No inference request was
made and hosted inference remains off in production-shaped binaries.

The first corrected-integration attempts exposed a real implementation defect
that focused fake-transport tests could not observe: the private-note thread
URL had been assembled with whitespace inside the query string, so the HTTP
client refused it before a request was sent. Real gateway diagnostics showed
the note-thread request was never made. The query is now one continuous URL
string and the corrected live evidence above passed. Those invalidated
diagnostic logs are not final product evidence.

Mutation evidence on the final implementation:
`/home/ubuntu/thread-list-mutations.log`, SHA-256
`9aef0b7ff6fc5929b4298ea15fb5652bc69a59f04c8e3f595e9494e72deb20e2`, rc0:
6/6 compile-valid product mutations were detected, corrected controls passed,
and both edited Rust files were restored byte-exactly. Two earlier mutation
harness iterations were invalid evidence and are preserved separately: one
used behaviorally redundant malformed-row mutations
(`/home/ubuntu/thread-list-mutations-redundant-invalid.log`) and one used a
compile-failing Mira recording mutation
(`/home/ubuntu/thread-list-mutations-compile-invalid.log`). Neither is counted
as product evidence.

Scratch static-contract evidence:
`/home/ubuntu/thread-list-static-scratch.log`, SHA-256
`6272ae46e4fb5bf7a4c33a400b51efb7912e64190d3dbe6664c1fa819542294a`, rc0,
69/69 tests.

Scratch documentation validation:
`/home/ubuntu/thread-list-docs-scratch-final.log`, SHA-256
`135f63424f9fa23d2b1531f9f681a9d22768ca9603f40ca31a19eeb0e7f1ede9`, rc0,
`check_docs: clean` over 391 Markdown files.

Strict Rust exposed one architectural shape defect in the first attempt: the
expanded inline Mira thread scan exceeded the repository's enforced function-
length lint (`102/100`). The scan was extracted into
`remote_mira_thread_rows` without changing behavior. A later strict attempt
was invalidated by host disk exhaustion while archiving `dutiva-uniffi` and
is preserved as `/home/ubuntu/thread-list-rust-strict-disk-invalid.log`,
SHA-256 `d78cd9830135f88ba40d71706d2aee5e16c23c7e11415b62a0741682891d8121`.
Final scratch strict Rust evidence:
`/home/ubuntu/thread-list-rust-strict-scratch.log`, SHA-256
`c6c44620b6032c38c160164c18fd395696a8a41990d8fcff11ead2ef9d4ad1ed`, rc0:
format check and clippy `-D warnings` passed, and the workspace test suite
passed with 1,236 core tests in the first library result line (11 ignored).

Transferred focused regression evidence:
`/home/ubuntu/thread-list-focused-main.log`, SHA-256
`6953c62233397f898eb87c9a3d5bf4d17d03005b7331a23858a26d9fb17c3523`, rc0, 5/5 capped-note/Mira/thread-list regression selections passed.

Transferred static-contract evidence:
`/home/ubuntu/thread-list-static-main.log`, SHA-256
`e7d612067882fef13807bdf9e2d300cfc139d07e01931d6359b8596a95c24c82`, rc0,
69/69 tests.

Transferred documentation validation:
`/home/ubuntu/thread-list-docs-main.log`, SHA-256
`135f63424f9fa23d2b1531f9f681a9d22768ca9603f40ca31a19eeb0e7f1ede9`, rc0,
`check_docs: clean` over 391 Markdown files.

Canonical full gates: `/home/ubuntu/thread-list-gates-main.log`, SHA-256
`a5836a72e1f0318dc6d2bda82467f08bbaeefc3cc8e5d8559afc3f4a4b39cdf8`, rc0,
`all gates passed`, including the required browser matrices and native Linux
runtime drill.

Controlled pipeline: [3242480561](https://gitlab.com/martin.constantineau/dutiva-platform/-/pipelines/3242480561)
passed 39/39 executable jobs; manual `voice-tuning`/`voice-local` were not
run. Issue evidence is posted at
[issue #3 note 4566088372](https://gitlab.com/martin.constantineau/dutiva-platform/-/issues/3#note_4566088372).

## Boundary

This validation covers complete private-note and server-held Mira thread-list
reads. It does not claim snapshot isolation across requests, does not change
message-preview scanning, does not evaluate whether note-request or blocked-
member reads are intentionally bounded, does not activate hosted AI, does not
deploy a migration, and does not authorize merge or release. Fixtures are
synthetic and disposable.
