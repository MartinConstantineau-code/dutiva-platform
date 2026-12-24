# Validation 0245: Wellness thread-reply keyset paging

## Defect

A Wellness community thread read its replies through one request explicitly
bounded at `REPLY_PAGE = 100`. A thread with more than 100 visible replies
therefore silently omitted older replies from the public core facade even
though those replies remained visible to the server-side read path. This was
not a deliberate product cap: the facade had no separate “load older replies”
contract or user-facing boundary.

## Reproducible failure

Exact unit regression evidence:
`/home/ubuntu/community-reply-prefix.log`, SHA-256
`706ef61c6fceeedd062dae8df125b29b54868c0cd1f5fea127c316aaf29e742b`, rc101.
The real public Wellness facade returned 100 of 201 server-held replies
(`left: 100`, `right: 201`).

Disposable PostgreSQL/PostgREST reproduced the same defect through the real
migration history, JWT/RLS path and public facade:
`/home/ubuntu/community-reply-live-prefix.log`, SHA-256
`62f8c794142616298ce4811052360860708b6200c4127fc5066e819e877f1cc3`, rc1.
The direct limited fixture returned 100 rows without the oldest reply, and the
public core probe returned `reply_count:100`, `oldest_present:false` and
`oldest_first:false` while the newest reply remained last in that truncated
page.

## Root cause

The thread read treated one explicit 100-row response as the complete result.
It had no keyset continuation, no terminal empty-page proof and no validation
of malformed, duplicated or non-ascending pagination evidence.

## Correction

The thread reply read now scans backward composite `created_at`/`id` keyset
pages, bounded at 100 rows per request, until an empty page proves completion.
Because reply display order is the established creation order, the
continuation filter uses `created_at`, not `published_at`; `id` is the
tie-breaker for equal timestamps. Every row must carry valid lowercase UUID
and RFC 3339 key evidence; malformed evidence fails closed as
`bad_response`, while duplicated or non-ascending evidence fails closed as
`bad_pagination`. This is complete multi-request keyset paging, not snapshot
isolation. No public facade signature changed.

## Regression and integration evidence

Focused corrected regression evidence:
`/home/ubuntu/thread-reply-focused-final.log`, SHA-256
`6917d3fca352602a37f228ec8e9ba3999a71aa3cd72b71ca3201979330c1377b`, rc0:
all three regressions pass; the 201-reply regression requires the terminal
empty-page read, and malformed/duplicated evidence regressions fail closed.

Corrected disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/community-reply-live.log`, SHA-256
`6d850e51b128f97bc4b5258407e1b51b85c6cff13cb6160bd683e62fc90e1218`, rc0.
The real public Wellness facade returned all 201 replies with the oldest first
and newest last through the same fixture whose direct limited read returned
only 100 rows without the oldest reply.

Transferred disposable PostgreSQL/PostgREST integration in the main tree:
`/home/ubuntu/thread-reply-live-main.log`, SHA-256
`6d850e51b128f97bc4b5258407e1b51b85c6cff13cb6160bd683e62fc90e1218`, rc0.
The byte-identical successful output again shows the direct capped fixture at
100 rows and the repaired public facade returning all 201 replies with the
oldest present and first and the newest last.

Mutation evidence:
`/home/ubuntu/thread-reply-mutations.log`, SHA-256
`78ff8b2e4b4ecba565d2ede725b1a430804f83f24ad471dbce88d512991d3c3b`, rc0:
4/4 compile-valid product mutations were detected, the corrected control
passed, and the edited Rust source was restored byte-exactly. The mutations
separately treated the first page as complete, removed the keyset cursor
filter, disabled duplicate/non-ascending validation and disabled malformed
cursor validation. An earlier first-page mutation targeted the wrong generic
loop and was compile-invalid; it is preserved as
`/home/ubuntu/thread-reply-mutations-invalid-compile.log`, SHA-256
`d9243b131b942fa26c222ea3937ef2770206dcd67b0b3d0df5d971d8de252ad7`, and is
not product evidence.

Static-contract evidence:
`/home/ubuntu/thread-reply-static.log`, SHA-256
`9b7c1626fe3f6aeefb9f3b0e67b377fc596b24defeea6049be45727d26b90154`, rc0,
87/87 tests.

Documentation validation:
`/home/ubuntu/thread-reply-docs.log`, SHA-256
`68b9e03615127037e630ed9af8f503be8abaee0e8870bed03b0da65b7d36d2e2`, rc0:
`check_docs: clean (413 Markdown files)`.

Initial strict Rust evidence:
`/home/ubuntu/thread-reply-rust-strict-initial-clippy.log`, SHA-256
`15210af72862c98523b1d64d3a7bf293cc324a3d8e480ef8b81df894e93ace3b`:
`fmt_rc:0`, `clippy_rc:101`, `test_rc:0`, with 1,296 first-library tests
passed and 15 ignored. The clippy failure was a too-many-lines defect in the
fake community fixture created by the new branch. The fixture was refactored
without changing product assertions; this initial log is failure evidence,
not final strict evidence.

Transferred focused regression evidence:
`/home/ubuntu/thread-reply-focused-main.log`, SHA-256
`08b604e31d84e1e0a0f5fa42dd756dc6369bb2fdce630687bb7e1d45eddd93aa`, rc0:
all three regressions pass in the main tree.

Transferred static-contract evidence:
`/home/ubuntu/thread-reply-static-main-final.log`, SHA-256
`1cdd965866e8a7c2d4378e692969947f8cb05af5dcf2227cb269e2020f12539d`, rc0,
87/87 tests.

Transferred documentation validation:
`/home/ubuntu/thread-reply-docs-main-final.log`, SHA-256
`68b9e03615127037e630ed9af8f503be8abaee0e8870bed03b0da65b7d36d2e2`, rc0,
413 Markdown files clean.

Final strict Rust evidence:
`/home/ubuntu/thread-reply-rust-strict.log`, SHA-256
`2b4d1f55cac2e9b29f53dcedcb9ece02b6a50faef98bf18489fcfee197454931`,
`fmt_rc:0`, `clippy_rc:0`, `test_rc:0`: 1,296 first-library tests passed and
15 ignored in the feature-complete composition, with formatting and clippy
warnings denied. The main tree is byte-identical in the corrected core,
probe, harness and regression fixture; canonical full gates independently
rerun formatting, clippy and the complete Rust suite after transfer.

Canonical full-gates evidence:
`/home/ubuntu/thread-reply-gates.log`, SHA-256
`326b0006aa9ca76452172fd74fe989d3f79d767b848a67fdb0573d3670cfead9`, rc0:
the complete required gate sequence passed on the integrated main tree,
including strict Rust, dependency security, WASM/binding compositions,
Flutter analysis/tests, disposable filesystem/vault drills, browser matrices
and the native Linux runtime drill.

Controlled-pipeline and issue evidence: pending final recording.

## Boundary

This validation covers only replies read for one Wellness community thread.
It does not change thread authorization, posting, moderation, blocking,
profile reads, feeds, encryption or server-side constraints; does not deploy
a migration; and does not authorize merge/release. Fixtures are synthetic and disposable.
