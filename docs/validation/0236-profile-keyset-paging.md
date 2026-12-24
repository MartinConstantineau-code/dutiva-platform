# Validation 0236: Wellness profile keyset paging

## Defect

A Wellness handle profile read its published top-level posts through one
request explicitly bounded at `limit=100`. ADR-0009 says a handle's profile
shows their posts; after 100 shared posts, older published posts were silently
absent from the profile even though they remained visible to the server-side
read path. This was not a deliberate product cap: the public core facade had
no separate "load more" contract or user-facing boundary.

## Reproducible failure

Exact unit regression evidence:
`/home/ubuntu/profile-prefix.log`, SHA-256
`8d309a3239d81c3f26bb95538928caff5058ec0077c1caf73756e1621f6c47f0`, rc101.
The real public Wellness facade returned 100 of 201 server-held profile posts
(`left: 100`, `right: 201`).

Disposable PostgreSQL/PostgREST reproduced the same defect through the real
migration history, JWT/RLS path and public facade:
`/home/ubuntu/profile-live-prefix.log`, SHA-256
`597d1fd495596511a362e895e5e4c66eeceea8f001ccc64f932564b68db6c857`, rc1.
The direct limited fixture returned 100 rows without the oldest post, and the
public core probe returned `post_count:100`, `oldest_present:false` and
`newest_first:true`.

## Root cause

The profile read treated one explicit 100-row response as the complete result.
It had no keyset continuation, no terminal empty-page proof and no validation
of malformed, duplicated or non-ascending pagination evidence.

## Correction

The profile read now scans backward composite `published_at`/`id` keyset
pages, bounded at 200 rows per request, until an empty page proves completion.
Because publication order is the established display order, the continuation
filter uses `published_at`, not `created_at`. Every row must carry valid
lowercase UUID and RFC 3339 key evidence; malformed evidence fails closed as
`bad_response`, while duplicated or non-ascending evidence fails closed as
`bad_pagination`. This is complete multi-request keyset paging, not snapshot isolation.
No public facade signature changed.

The first implementation iteration reused the existing `created_at` backward
filter against a `published_at` ordering. The focused regression immediately
exposed the mismatch as `bad_pagination`; the keyset helper now accepts the
time column explicitly and the regression reruns the corrected shape.

## Regression and integration evidence

Focused corrected regression evidence:
`/home/ubuntu/profile-focused-final.log`, SHA-256
`703bda30b6e87d5cd12f64043ec4f43ba772b97a83b1c7d8a14d321a87625436`, rc0:
the 201-post regression passes with the terminal empty-page read required, and
the malformed/duplicated evidence regressions fail closed. The first focused
run passed the same assertions before a test-fixture-only clippy refactor;
its earlier log remains superseded, not product evidence.

Corrected disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/profile-live.log`, SHA-256
`62b44199d038d74b9836cf1595d8622dc8137ff5e5100b92339165e9a6de4585`, rc0.
The real public Wellness facade returned all 201 profile posts with the oldest
present and newest first through the same fixture whose direct limited read
returned only 100 rows.

Mutation evidence:
`/home/ubuntu/profile-mutations.log`, SHA-256
`7a31752017108b6e20b4aa2cec0d6d4fd0c91dd3bbc4af0a63670097b2b3ae6c`, rc0:
4/4 compile-valid product mutations were detected, the corrected control
passed, and the edited Rust source was restored byte-exactly. The mutations
separately removed the cursor filter, treated the first page as complete,
disabled key validation and disabled duplicate/non-ascending validation. An
earlier duplicate-validation mutation was compile-invalid because it removed
the only type inference use of the `HashSet`; it is preserved as
`/home/ubuntu/profile-mutations-invalid-compile.log`, SHA-256
`3677bd9ccad345f6d79ab4f10361d2d4c2f2fe97be5b0254cc13199c05569754`, and is
not product evidence.

Static-contract evidence:
`/home/ubuntu/profile-static-final.log`, SHA-256
`e226e4070366fe56e4dfc1297537871dce755ff095f1cfa09d6fa8e405cc0e62`, rc0,
79/79 tests. The first static run exposed only exact wording split across a
line in this document; the document was corrected before the final run.

Strict Rust evidence:
`/home/ubuntu/profile-rust-strict.log`, SHA-256
`ee25ae673e38a195d670c4e2a161d2d259bbd797d4036dae97a2dd1eecc8fe13`, rc0:
`fmt_rc:0`, `clippy_rc:0`, `test_rc:0`, with 1,271 first-library tests passed
and 15 ignored. The first strict run exposed only a too-many-lines clippy
defect in the fake server fixture. The fixture was refactored without changing
product assertions; the targeted clippy proof is
`/home/ubuntu/profile-clippy-targeted.log`, SHA-256
`df5bf25680455ddf797122c69a3cec09ebd9cfd329196ea16754c9a1acfce393`, rc0.

Documentation validation:
`/home/ubuntu/profile-docs-final.log`, SHA-256
`17e57a8c5c57d38302c1136a838ee91eab499ea86e2a7088a67036bbdf66d7e6`, rc0:
`check_docs: clean (401 Markdown files)`. An invalid first attempt without the
Dart toolchain on `PATH` is preserved as
`/home/ubuntu/profile-docs-final-invalid-path.log`, SHA-256
`83d5b50aaa2975882b0ad5e79fa3d7677f8fe9947e897a716136de7b8e77c5b4`, rc127, and
is not product evidence.

Transferred focused regression evidence:
`/home/ubuntu/profile-focused-main.log`, SHA-256
`c33ede15866e9bc1a9ebd2191720a38662941a39533d210d61088ba55c929ac2`, rc0: all
three regressions pass in the main tree.

Transferred static-contract evidence:
`/home/ubuntu/profile-static-main.log`, SHA-256
`fbe8129a9463f1a243964810f0c67e29c6063a1c19f77b2f68ba9d23edab58a8`, rc0,
79/79 tests.

Transferred documentation validation:
`/home/ubuntu/profile-docs-main.log`, SHA-256
`17e57a8c5c57d38302c1136a838ee91eab499ea86e2a7088a67036bbdf66d7e6`, rc0,
401 Markdown files clean.

Transferred strict Rust evidence:
`/home/ubuntu/profile-rust-strict-main.log`, SHA-256
`60c0d58c4b5bbe7eeb1de8599a641a9798f73fa0053b478c1900b45aef79b1b4`, rc0:
`fmt_rc:0`, `clippy_rc:0`, `test_rc:0`, with 1,271 first-library tests passed
and 15 ignored.

Canonical full-gates evidence:
`/home/ubuntu/0236-gates-main.log`, SHA-256
`d5ce8c559279ed01bf2ae6bdae3307eb918224e76bc70f9f9f54152f62a8ca74`, rc0,
ending `== all gates passed`.

Controlled pipeline evidence: pipeline `3243683694` succeeded with 39/39
successful executable jobs; manual `voice-tuning` and `voice-local` were not
run. The initial shared-runner attempt failed through runner quota before the
controlled ephemeral-runner retry; the runner was paused/inactive afterward.
Issue evidence is issue #3 note `4568291325`.

## Boundary

This validation covers only the posts read for a Wellness handle profile. It
does not change profile authorization, following, blocking, moderation,
milestones, posting, feeds, encryption or server-side constraints; does not
deploy a migration; and does not authorize merge/release. Fixtures are
synthetic and disposable.
