# Validation 0234: Wellness shared-checkin keyset paging

## Defect

`shared_checkins()` read the 24-hour shared check-in row through one
PostgREST request ordered by creation time with `limit=100` and no
continuation cursor. More than 100 fresh visible check-ins silently omitted
older server-published rows. The method then read hold flags through one
unbounded `checkin_id=in(...)` list; beyond the explicit cap, that read could
also exceed server collection or request-path boundaries. Missing rows were
not represented as pending, conflicted or otherwise incomplete evidence.

## Reproducible failure

The regression fixture seeds 101 fresh published check-ins visible to the
member. Before the correction, the real public Wellness core returned 100
rows instead of 101:
`/home/ubuntu/shared-checkins-prefix.log`, SHA-256
`c9f5403fd2d8b1b30f980aad6c32700c671ee88c0ef4524c8fa734353c4bd71b`, rc101.

Disposable PostgreSQL/PostgREST reproduced the same defect through Auth,
JWT/RLS and the migrated Wellness schema. The direct original query returned
100 rows with the oldest fresh check-in absent, and the real public Wellness
core returned 100 check-ins instead of 101 with the oldest row absent:
`/home/ubuntu/shared-checkins-live-prefix.log`, SHA-256
`36aebbe08add659e0ddfa4f29e131f6a47d8325c38d28ba0a566e03744bffe35`, rc1.

## Root cause

The shared-row read treated an explicitly limited ordered response as the
complete collection. It had no continuation key, no terminal empty-page proof,
and no malformed, duplicate or nonascending pagination validation.
`created_at` is not unique, so creation time alone is not a sufficient cursor;
the scan needs the same composite `(created_at, id)` backward key shape as
other conversation-row reads. The dependent hold-flag read also treated one
`in` list as safe at any size.

## Correction

`shared_checkins()` now reads visible fresh check-ins in backward composite
`created_at`/`id` keyset pages limited to 200 rows, applying a keyset cursor
until an empty terminal page. It validates RFC 3339 timestamps and canonical
lowercase UUID ids, fails closed on malformed, duplicated or nonascending
pagination evidence, and only then applies the existing local member-first
presentation ordering. Hold flags are read in bounded 100-id batches, with
malformed, uppercase or out-of-batch evidence rejected. The correction does
not change sharing, moderation, the 24-hour read window, opened rings,
blocking, authorization or privacy boundaries.

## Regression and integration evidence

Focused corrected regression evidence:
`/home/ubuntu/shared-checkins-focused-main.log`, SHA-256
`cd88baea1bcda68a3cbf8f06d61d622ec0a612b2d7cca299ef88b3539c2df62b`, rc0:
the capped shared-row regression, malformed-evidence fail-closed regression
and duplicated-evidence fail-closed regression pass. The capped regression
also requires the terminal empty-page read after the oldest scan key and two
bounded hold-evidence reads for 101 ids.

Corrected disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/shared-checkins-live.log`, SHA-256
`864c8fe17aa44db3bc3bcbe9e53094d6e5d24f6b1b008121605fcdade836e99a`, rc0.
The real public Wellness core returned all 101 fresh check-ins, including the
oldest row omitted before the correction, with the newest row first and hold
flags retained on both boundary rows.

Mutation evidence:
`/home/ubuntu/shared-checkins-mutations.log`, SHA-256
`2967eacad29c8b9cac145001ce067e9c0fa0b11693010662180182c09d2d8725`, rc0:
4/4 compile-valid product mutations were detected, corrected controls passed,
and the edited Rust source file was restored byte-exactly. The mutations
separately disabled the keyset cursor filter, kept only the first page,
accepted malformed cursor evidence across both cursor-validation layers and
made the hold-evidence read unbounded.

Static-contract evidence:
`/home/ubuntu/shared-checkins-static-main.log`, SHA-256
`cc5b8ecc899859ce26092f8cced50e8989de7ae709ad47bc09966ba6c6f49b2b`, rc0,
77/77 tests on the transferred main tree.

Documentation validation:
`/home/ubuntu/shared-checkins-docs-main.log`, SHA-256
`620acc215a969e8522bdc172a20f8544dd40e309cfae0e536f013c062aee0beb`, rc0,
399 Markdown files clean.

Strict Rust evidence:
`/home/ubuntu/shared-checkins-rust-strict-main.log`, SHA-256
`030eb414511038cbaac1c8e2511b3f7059ef14e5e44064fd3a949399db70dda2`, rc0:
`cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D warnings`
and `cargo test --workspace` pass; 1,266 first-library tests pass and 14 are
ignored environment/live drills. The first strict run exposed only test-harness
Clippy defects in the fake transport helpers; those fixture defects were
corrected without weakening product assertions, and the final strict run passed.

Canonical full-gates evidence:
`/home/ubuntu/0234-gates-main.log`, SHA-256
`127c3b25c124bae6b026414d8c8b9733504572549656019308142da9c52b166d`, rc0,
ending `== all gates passed`, including the required browser matrices and
native Linux runtime drill.

Controlled pipeline:
[`3243321121`](https://gitlab.com/martin.constantineau/dutiva-platform/-/pipelines/3243321121)
passed 39/39 executable jobs; manual `voice-tuning` and `voice-local` were not
run. The ephemeral runner is paused/inactive. Issue evidence is posted at
[issue #3 note 4567609021](https://gitlab.com/martin.constantineau/dutiva-platform/-/issues/3#note_4567609021).

## Boundary

This validation covers only the Wellness shared-checkin collection read and
its dependent hold-evidence reads. It does not change posting, sharing,
holding, moderation, blocking, note requests, authorization, encryption or
server-side constraints; does not deploy a migration; and does not authorize
merge/release. Multi-request keyset paging is complete but not snapshot isolation. Fixtures are synthetic and disposable.
