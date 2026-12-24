# Validation 0230: Sentinel open-invitation keyset paging

## Defect

`sentinel_invites()` read open organization invitations through one PostgREST
request ordered by `created_at` without an explicit limit or keyset cursor.
PostgREST caps collection responses (`PGRST_DB_MAX_ROWS`), so a capped page
could silently omit open invitations from an owner's or admin's actionable
team view. The missing rows were not represented as pending, conflicted or
otherwise incomplete evidence.

## Reproducible failure

The regression fixture seeds 501 open invitations and models the server's
500-row collection cap. Before the correction, the real public Sentinel core
returned 500 rows instead of 501:
`/home/ubuntu/sentinel-invitations-prefix.log`, SHA-256
`ec2a2412a7552c02c56c86ae819d06f3b718dfc3faa875a3d19d9dd8591502c2`, rc101.

Disposable PostgreSQL/PostgREST reproduced the same defect through HTTP,
JWT/RLS and the real migrated Sentinel schema. The harness capped PostgREST at
500 rows; the real public core created 501 unique synthetic invitations and
then read only 500, with the final target absent:
`/home/ubuntu/sentinel-invitations-live-prefix.log`, SHA-256
`5c99427ab356c53d428a5fad4012ed66500580a59cbc63cc8b3086490a5b0430`, rc1.

## Root cause

The collection read assumed one ordered response was complete. It had no
stable scan key independent of display order, no terminal empty-page proof,
and no duplicate/nonascending pagination validation. `created_at` is the
display ordering, not a sufficient scan key by itself; the table's immutable
UUID primary key is the appropriate complete-scan key.

## Correction

`sentinel_invitation_rows` now reads `org_invites` in ascending `id` keyset
pages limited to 500 rows, continues with `id=gt.<cursor>` until an empty
terminal page, validates canonical lowercase UUID cursor keys and RFC 3339
creation timestamps, and fails closed on malformed, duplicated or
nonascending evidence. It then sorts the complete row set locally by the
established `(created_at, id)` display order before mapping the public
`SentinelInvite` values. The correction does not change invitation admission,
authorization, expiry, withdrawal or claiming.

## Regression and integration evidence

Focused corrected regression evidence:
`/home/ubuntu/sentinel-invitations-focused.log`, SHA-256
`14cdf171bb7d0d89a7e9a76e00f5d42f02aa6f2a660474895df69979b2edd0bd`, rc0:
the capped list, malformed-evidence fail-closed regression and
duplicated-evidence fail-closed regression pass. The capped regression also
requires the terminal empty-page read after the highest target key.

Corrected disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/sentinel-invitations-live.log`, SHA-256
`7a836df0d140f6625f6313c3c70769af9f7c5e44130eee5d7c9863e8029c3a4c`, rc0.
The real public Sentinel core created 501 unique open invitations through the
migrated schema and returned all 501 through the capped collection read,
including `invite-500@example.test`, in the established creation order.

Mutation evidence:
`/home/ubuntu/sentinel-invitations-mutations.log`, SHA-256
`08b29df8a4c7b3c564ab2d8b6bdc5fb2a5ff24061e44bb39e0916dfc746770fc`, rc0:
3/3 compile-valid product mutations were detected, corrected controls passed,
and the edited Rust source file was restored byte-exactly. The mutations
separately disabled the keyset cursor filter, kept only the first page and
accepted duplicated pagination evidence.

Static-contract evidence:
`/home/ubuntu/sentinel-invitations-static-scratch.log`, SHA-256
`b15e959c2935783f083f46875104721a62da0826703c9d35f203eecbad5a7bab`, rc0,
73/73 tests.

Documentation validation:
`/home/ubuntu/sentinel-invitations-docs-scratch.log`, SHA-256
`6dc1eb548182c6709531218001acf4fee73f9cbfdfa285a692082d7ec66316c0`, rc0,
395 Markdown files clean.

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

This validation covers only the open-invitation collection read in Sentinel.
It does not change invitation authorization, expiry, email delivery,
claiming, withdrawal, team roles, managed-device enrollment invitations, or
server-side constraints; does not deploy a migration; and does not
authorize merge/release. Multi-request keyset paging is complete but not snapshot isolation. Fixtures are synthetic and disposable. Library shelf-device paging is validated independently in validation 0231.
