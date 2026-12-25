# Validation 0238: malformed collection shape fails closed

## Defect

Several replacement-cache collection readers treated any non-array response as
an empty array. A malformed object therefore looked exactly like a terminal
empty page or an empty filtered collection. Because these sync reads replace
clean local rows, one malformed response could silently discard server-backed
local evidence instead of failing closed.

## Reproducible failure

Exact pre-fix unit evidence is split in two artifacts because the first
Careers fixture attempt was invalid:

- `/home/ubuntu/collection-shape-prefix.log`, SHA-256
  `9867fef2135cf78ed78711d6d7b0136a69a43851d0a4031d03cf9c7116074e6f`, rc101.
  The Press keyset, Press filtered, HR and Ops regressions each failed at the
  required fail-closed assertion: the malformed object was accepted as an
  empty collection. The same artifact also records the invalid first Careers
  fixture attempt (`no_posting`); that attempt is not defect evidence.
- `/home/ubuntu/careers-shape-prefix.log`, SHA-256
  `86488939905e0a82dc66871a687e8ce77ab3932102617ca8e586368b6db4a4a1`, rc101.
  After correcting the fixture to sync the seeded posting before applying,
  the exact Careers regression failed at the required fail-closed assertion.

Each regression first proves that a valid server row is cached locally, then
makes the fake server return an object for that collection and requires
`bad_response` with the valid local row preserved.

## Root cause

The readers used `as_array().cloned().unwrap_or_default()`. That conversion
erased the distinction between a conforming empty array and malformed response
shape. In keyset loops it was especially unsafe because an object became the
terminal empty page, apparently proving completion.

## Correction

Press ordinary keyset collections, Press filtered collections, Careers
collections, HR organization collections and Ops organization collections now
require array-shaped collection responses. A malformed object or scalar fails
closed as `bad_response` before replacement-cache application. Existing key,
duplicate and ordering validation is unchanged. No public facade signature
changed.

## Regression and integration evidence

Corrected focused regression evidence:
`/home/ubuntu/collection-shape-focused.log`, SHA-256
`f9dcd8cc91622c3849a7e35a6b5907cb91a7f6359f099a483d39cfd75515df6c`, rc0:
5/5 regressions pass across Careers, HR, Ops, Press ordinary keyset and Press
filtered collections.

Disposable live PostgreSQL/PostgREST cannot conformingly produce this malformed
shape for an ordinary collection read: PostgREST returns arrays for these
collection endpoints. The defect class is therefore validated as hostile or
intermediary-corrupted response evidence through the real public core sync
against fake transport. This is fail-closed input validation, not a claim that
the corrected disposable backend emits malformed responses.

Mutation evidence:
`/home/ubuntu/collection-shape-mutations.log`, SHA-256
`23ceddd297ff9ef5a6eb7ac77b9d02170078d7ac9363088190748702c839d028`, rc0:
5/5 compile-valid product mutations were detected, the corrected control
passed, and the four edited Rust sources were restored byte-exactly. The
mutations separately reopened the Press keyset, Press filtered, Ops, Careers
and HR shape conversions. An earlier mutation run whose pattern did not match
rustfmt's final Press fallback layout is preserved as
`/home/ubuntu/collection-shape-mutations-invalid-pattern.log`, SHA-256
`697791eb88a68b1bebcee013aeee43b3f5a58e7cfccd73ae12e5433c85985fb9`, rc1, and
is not final evidence. A rerun overlapping an unrelated formatting/test command
was also discarded even though its bytes happen to match the clean rerun; the
clean rerun above is the authoritative artifact.

Static-contract evidence:
`/home/ubuntu/collection-shape-static.log`, SHA-256
`c676d5f8a94935a29a6b669aa04345f8b8aa327100e53c6bc441c9f48f5dacea`, rc0,
81/81 tests.

Documentation validation:
`/home/ubuntu/collection-shape-docs.log`, SHA-256
`001b5e792f1f7fa91aacf5e8dc3759bb6d0a5e181208afe5ef6b75dde639dd49`, rc0,
403 Markdown files clean.

Strict Rust evidence on the cumulative validation tree:
`/home/ubuntu/collection-shape-rust-strict.log`, SHA-256
`92b4bef4e74c3dae857d856e209e9d1663a46e841ad10464691a5b6b8cffd0a7`, rc0,
`fmt_rc:0`, `clippy_rc:0` and `test_rc:0`; the first library test binary passed
1,279 tests with 15 ignored.

Transferred focused regression evidence shared with validation 0237:
`/home/ubuntu/0237-0238-focused-main.log`, SHA-256
`97fc58f3e5177dd1f5162535ee8181842c31b795ab113a0ced53eba9c840f9e1`, rc0:
5/5 collection-shape regressions pass in the main tree.

Transferred static-contract evidence shared with validation 0237:
`/home/ubuntu/0237-0238-static-main.log`, SHA-256
`34cf3b37ff40625b3ff11f29b01c9410c70836ef1f3371dabb08f70a01c86e5a`, rc0,
81/81 tests.

Transferred documentation validation shared with validation 0237:
`/home/ubuntu/0237-0238-docs-main.log`, SHA-256
`001b5e792f1f7fa91aacf5e8dc3759bb6d0a5e181208afe5ef6b75dde639dd49`, rc0,
403 Markdown files clean.

Canonical full-gates evidence shared by validations 0237 and 0238:
`/home/ubuntu/0237-0238-gates-main.log`, SHA-256
`e2362c7810f6aa06ce9710b7f32acfbad526fa9c8629586c725f48c3c1cc385b`, rc0, ending `== all gates passed`.

Controlled pipeline evidence: pipeline `3243861154` succeeded with 39/39
successful executable jobs; manual `voice-tuning` and `voice-local` were not
run. The controlled ephemeral runner was paused/inactive afterward. Issue
evidence is issue #3 note `4568650060`.

## Boundary

This validation covers collection-response shape validation in the replacement
readers named above. It does not change authorization, filtering, pagination
order, conflict handling, encryption, cross-product isolation or hosted
inference; does not deploy a migration; and does not authorize merge/release.
Fixtures are synthetic and disposable.
