# Validation 0231: Library hosted-device keyset paging

## Defect

`library_devices()` read hosted device rows through one PostgREST request
ordered by registration time without an explicit limit or keyset cursor.
PostgREST caps collection responses, so a capped page silently omitted hosted
devices from the account inventory. Missing rows were not represented as
pending, conflicted or otherwise incomplete evidence.

## Reproducible failure

The regression fixture seeds 501 encrypted hosted-device rows and models the
server's 500-row collection cap. Before the correction, the real public
Library core returned 500 rows instead of 501:
`/home/ubuntu/library-devices-prefix.log`, SHA-256
`c0cb2f712e906a52b615a6292df363d30d9a2ecacb259693eaebcaed510afc58`, rc101.

Disposable local Supabase reproduced the same defect through Auth,
PostgreSQL/PostgREST, JWT/RLS and the migrated Library schema. The real
public core registered one device, received 1,000 additional synthetic
encrypted device rows, and then read only 500 of the 1,001 rows, with the
final target absent:
`/home/ubuntu/library-devices-live-prefix.log`, SHA-256
`ee1a2c1f6f1532c8a08e377359b0a86e151595e639ce6dd617d5ec482d060902`, rc1.

## Root cause

The collection read assumed one ordered response was complete. It had no
stable scan key independent of display order, no terminal empty-page proof,
and no duplicate/nonascending pagination validation. Registration time is the
display ordering, not a sufficient scan key by itself; the table's immutable
UUID device id is the appropriate complete-scan key.

## Correction

The internal hosted-device read contract now carries an optional device-id
cursor. The Supabase transport reads `shelf_devices` in ascending `device_id`
pages limited to 500 rows and applies `device_id=gt.<cursor>` after the first
page. `LibraryCore` continues until an empty terminal page, validates canonical
lowercase UUID cursor keys and RFC 3339 registration/revocation timestamps,
and fails closed on malformed, duplicated or nonascending evidence. It then
sorts the complete row set locally by the established `(registered_at,
device_id)` display order before opening ciphertext labels and reconciling this
vault's registration. The correction does not change registration, rename,
revocation, encryption, sign-out, authorization or metadata sync.

## Regression and integration evidence

Focused corrected regression evidence:
`/home/ubuntu/library-devices-focused.log`, SHA-256
`e831b17656722862fb6545d55f0ff9e323104c7ad9a23c6746f71bbc2027b628`, rc0:
the capped list, malformed-evidence fail-closed regression and
duplicated-evidence fail-closed regression pass. The capped regression also
requires the terminal empty-page read after the highest target key.

Corrected disposable local Supabase integration:
`/home/ubuntu/library-devices-live.log`, SHA-256
`110098823f115e2ebdd6e137a05bcfaa032f0db43be55c69e044f016ce95a942`, rc0.
The real public Library core registered one device, received 1,000 additional
synthetic encrypted device rows, and returned all 1,001 through the capped
collection read, including the final target, in the established registration
order.

Mutation evidence:
`/home/ubuntu/library-devices-mutations.log`, SHA-256
`305b5526cc504e4146000b9d3eacc9f94e9363969a28b7f0d8e82d7f04fbba7e`, rc0:
4/4 compile-valid product mutations were detected, corrected controls passed,
and the edited Rust source file was restored byte-exactly. The mutations
separately disabled the keyset cursor, kept only the first page, accepted
uppercase cursor evidence and accepted duplicated pagination evidence.

Static-contract evidence:
`/home/ubuntu/library-devices-static-scratch.log`, SHA-256
`cc9a76add25abd8858ea80d70ec9168b955793569d7d1d36dcde5e4d7bc316ef`, rc0,
74/74 tests.

Documentation validation:
`/home/ubuntu/library-devices-docs-scratch.log`, SHA-256
`775d8e612d665a0f9e0ca46cc098bafbd8dce1bcf1b8c84b5d0939267ed316da`, rc0,
396 Markdown files clean.

Strict Rust evidence:
`/home/ubuntu/library-devices-rust-strict-scratch.log`, SHA-256
`8cbe26e67d07913adfa7fd8810fe6a88a8e9cb799bdc3d303d5b590567617cae`, rc0:
format, clippy with warnings denied and workspace tests passed, including
1,257 first-library tests passed and 13 ignored. Strict validation exposed one
fixture-fidelity defect: the fake registration race could duplicate a primary
key impossible on the server. The fixture was corrected and the exact revoked-
registration recovery regression passed before the final strict run.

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

This validation covers only the hosted-device inventory collection read in
Library. It does not change device registration, rename, revocation, recovery
or transfer codes, object upload/download, metadata sync, encryption,
authorization or server-side constraints; does not deploy a migration; and
does not authorize merge/release. Multi-request keyset paging is complete but not snapshot isolation. Fixtures are synthetic and disposable.
