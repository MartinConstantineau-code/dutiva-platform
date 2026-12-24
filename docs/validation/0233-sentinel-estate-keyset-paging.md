# Validation 0233: Sentinel estate keyset paging

## Defect

Sentinel estate synchronization read every replacement collection through one
PostgREST request. Several reads also carried explicit display ordering and
caps (for example findings at 2,000 rows, verifications at 200 and sweep runs
at 20), but PostgREST can additionally cap a response below the requested
limit. None of the reads had a continuation cursor or terminal empty-page
proof. Because `sentinel_apply()` replaces the clean local rows for a kind
with what was read, an incomplete response could silently discard server-held
estate evidence from the device rather than merely omit it from one display.

## Reproducible failure

The regression fixture seeds 501 server-held findings for one organization
behind a faithful 500-row fake-server collection cap. Before the correction,
the real core stored 500 rows instead of 501:
`/home/ubuntu/sentinel-estate-prefix.log`, SHA-256
`95fcae64bfe85fff344accd3ce056954e9811214175d0fe84d4be7b8dc46d741`, rc101.

Disposable PostgreSQL/PostgREST reproduced the same defect through Auth,
JWT/RLS and the migrated Sentinel schema with `PGRST_DB_MAX_ROWS=500`. The
direct pre-shaped ordered query returned 500 rows with the oldest finding
absent; the real public Sentinel core then returned 500 findings instead of
501, with the same oldest finding absent:
`/home/ubuntu/sentinel-estate-live-prefix.log`, SHA-256
`6ae613d8f19c0514f34672cd3650c5a86afecc7320716f50fdfe928f0bf96b41`, rc1.

## Root cause

The replacement reads treated one bounded, display-ordered response as the
complete server collection. The scan key was display state rather than an
immutable unique row key, no continuation read was attempted, and malformed,
duplicated or nonascending paging evidence was not distinguished from a valid
collection. The local replacement write then amplified the read truncation by
deleting clean local rows that the capped response had not returned.

## Correction

Every Sentinel estate replacement read now uses complete ascending UUID `id`
keyset pages of at most 500 rows. Organization-scoped tables retain their
organization filter; suggestions retain their semantic `status=eq.pending`
filter; the shared intel feed and control catalogue remain shared reads.
Display ordering is not part of the scan contract. The core follows
`id=gt.<cursor>` until an empty terminal page, validates canonical lowercase
UUID cursor keys, fails closed on malformed, duplicated or nonascending
pagination evidence, and only then applies the complete collection to the
local replacement cache. The correction does not change write admission,
roles, triage, verification, managed-device authority, authorization or
privacy boundaries.

## Regression and integration evidence

Focused corrected regression evidence:
`/home/ubuntu/sentinel-estate-focused.log`, SHA-256
`12d6516f39e0c95bf8f5385582d40ac8f93e1a54a2389e964b360d854d5e5ee8`, rc0:
the capped estate regression, malformed-evidence fail-closed regression and
duplicated-evidence fail-closed regression pass. The capped regression also
requires the terminal empty-page read after the highest scan key.

Corrected disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/sentinel-estate-live.log`, SHA-256
`8b36d1402182f585d4a0d1e00c84555f2eeaab6656a00431a80b59c16f657bf4`, rc0.
The real public Sentinel core returned all 501 findings, including the oldest
finding omitted before the correction, in newest-first display order.

Mutation evidence:
`/home/ubuntu/sentinel-estate-mutations.log`, SHA-256
`d3010bf1b6a9e27fee496f479aa98289c0967820831770172e0e8aee8e669f2c`, rc0:
4/4 compile-valid product mutations were detected, corrected controls passed,
and the edited Rust source file was restored byte-exactly. The mutations
separately disabled the keyset cursor, kept only the first page, accepted
uppercase cursor evidence and disabled pagination-evidence validation.

Static-contract evidence:
`/home/ubuntu/sentinel-estate-static-main.log`, SHA-256
`c421704738f90f191badfaeb1569df618319733dbf4fa7d73e7ac473444393b0`, rc0,
76/76 tests on the transferred main tree.

Documentation validation:
`/home/ubuntu/sentinel-estate-docs-main.log`, SHA-256
`a1716a85e4dd733fb20164a85f6302d5c375768763ed0582e6dba8015fa7987f`, rc0,
398 Markdown files clean.

Transferred focused regression confirmation:
`/home/ubuntu/sentinel-estate-focused-main.log`, SHA-256
`df48926e9deb88dfe372e078fd8ccdc9e0ccdbe5f30d0e4277047f357c4a2cd6`, rc0,
3/3 Sentinel estate regressions.

Strict Rust evidence:
`/home/ubuntu/sentinel-estate-rust-strict-final.log`, SHA-256
`763972c649bf9ecb9abefb5e76a2ac50024dd51ce8ccbe423be76e970d705dc0`, rc0:
`cargo fmt --check`, `cargo clippy --workspace --all-targets -- -D warnings`
and `cargo test --workspace` pass; 1,263 first-library tests pass and 14 are
ignored environment/live drills. The first strict run exposed fixture-fidelity
defects in the fake server (missing generated control-state UUID ids and one
non-UUID intel id) plus two test-helper Clippy ordering defects; those fixture
defects were corrected without weakening product assertions, and the final
strict run passed.

Canonical full-gates evidence:
`/home/ubuntu/0232-0233-gates-main.log`, SHA-256
`4ad2c35e8f26e355813fc91c054702f5c7b73355f01b9736e859dcee7fa86fb8`, rc0. The one canonical run covered the batched validations
0232-0233, including the required browser matrices and native Linux runtime
drill.

Controlled pipeline:
[`3243066999`](https://gitlab.com/martin.constantineau/dutiva-platform/-/pipelines/3243066999)
passed 39/39 executable jobs; manual `voice-tuning` and `voice-local` were
not run. Docker Hub rate-limited image pulls after local cache pruning;
the exact pinned images were restored through the immutable mirror digests
and only those infrastructure-failed jobs were retried. Issue evidence is posted as issue #3 note
`4567188504`.

## Boundary

This validation covers only Sentinel estate replacement collection reads. It
does not change server schema, write admission, verification, managed-device
execution, Vigil, authorization, encryption, retention or privacy boundaries;
does not deploy a migration; and does not authorize merge/release.
Multi-request keyset paging is complete but not snapshot isolation. Fixtures
are synthetic and disposable.
