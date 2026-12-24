# Validation 0229 — invitation keyset paging

## Defect

Press, Ops and HR each read an organization's open invitations in one response.
PostgREST can cap that response below the requested page size. Invitations past
the cap were silently absent from the owner/admin interface even though they
remained open on the server, so an administrator could not see or withdraw
every outstanding invitation.

## Root cause

The three direct online reads treated one collection response as complete. They
had no deterministic unique scan order, no keyset continuation, and no
validation of malformed, duplicated or non-ascending server pagination
evidence.

## Correction

Each product now reads open invitations in ascending UUID `id` keyset pages,
explicitly bounded at 500 rows per request, until an empty page proves
completion. Because `id` is the table's primary key, it is a unique immutable
scan key independent of the display order. After the complete scan, each
product sorts locally by `(created_at, id)` in its established display order:
Press ascending; Ops and HR descending. Every row must carry a canonical
lowercase UUID and valid RFC 3339 `created_at`; malformed key or timestamp
evidence fails closed as `bad_response`, while duplicated or non-ascending key
evidence fails closed as `bad_pagination`. This is complete multi-request
keyset paging, not snapshot isolation. No public facade signature changed.

## Evidence

Exact pre-fix Press/Ops regression:
`/home/ubuntu/invitations-prefix.log`, SHA-256
`4df3167687bc14a7cc93535a659a59aa08d64130ba3c29bdbf16131114c500dc`, rc101: each public
facade returned 500 of 501 server-held invitations through a 500-row capped
fake transport. An earlier compile-invalid fixture iteration is preserved as
`/home/ubuntu/invitations-prefix-format-invalid.log` and is not product
evidence.

Exact pre-fix HR regression:
`/home/ubuntu/hr-invitations-prefix.log`, SHA-256
`34598ea75439cf074162b0770da5f635a27e738ff1b80a6f4b642fd99cf74b34`, rc101: the public
HR facade returned 500 of 501 server-held invitations.

Focused corrected regression evidence:
`/home/ubuntu/invitations-focused.log`, SHA-256
`898f7ac96c3f2560a0beee80d1d6d694770f5c19a32840408734d1c70792f1cc`, rc0,
seven Press/Ops invitation regressions including ordering, terminal empty-page,
malformed-evidence and duplicated-evidence assertions; and
`/home/ubuntu/hr-invitations-focused.log`, SHA-256
`3ccb8a4609c18682de7a4e380dfb7f2e4c2c8d6c26fc68836c380d08091a6c4b`, rc0,
three equivalent HR regressions.

Disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/invitations-press-live.log`, SHA-256
`b6a2291ec2df835025a5a4eb882967b86a369fc29ea0e8ebe9fb2a429dfd1b89`, rc0;
`/home/ubuntu/invitations-ops-live.log`, SHA-256
`f97139224ac2ddf8decae69d85ac1cf704e7e8312f5231181f6a549b330d6acc`, rc0;
`/home/ubuntu/invitations-hr-live.log`, SHA-256
`a86ec0a77888d92b74ba4aef53a33b1f8880407ff79fe796f67859a6188067af`, rc0.
Each harness replayed its product backend schema in disposable PostgreSQL,
capped PostgREST at 500 rows, proved the direct first invitation page contained
exactly 500 rows without the target, and proved the real public core facade
returned all 501 invitations with the target present. The first Press harness
iteration collected but did not assert the invitation fields; static contract
validation exposed that evidence-observability defect, the assertion was
corrected, and the final Press evidence above is the rerun. The unasserted
iteration is preserved as
`/home/ubuntu/invitations-press-live-unasserted-invalid.log` and is not
product evidence.

Mutation evidence: `/home/ubuntu/invitations-mutations.log`, SHA-256
`647d1b7223fcdeea0eee671faffa95f8a1f0d2059e8ced5995e2b8aa690b19ad`, rc0:
3/3 compile-valid product mutations were detected, corrected controls passed,
and edited Rust source files were restored byte-exactly. The mutations
separately stopped Press after the first page, disabled the Ops cursor filter,
and replaced every collected HR row with null.

Scratch static-contract evidence:
`/home/ubuntu/invitations-static-scratch.log`, SHA-256
`178c2d33038aeff4c6fa22c0325fea6c5de3903a3be233c36d1ce7453c9b4a0c`, rc0,
72/72 tests.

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

This validation covers only open-invitation list reads in Press, Ops and HR.
It does not change invitation authorization, expiry, email delivery, claiming,
withdrawal, or server-side constraints; does not claim snapshot isolation; does
not deploy a migration; and does not authorize merge/release. Sentinel's separate invitation read is validated independently in validation 0230. Fixtures are
synthetic and disposable.
