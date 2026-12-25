# Validation 0244: main integration and Invest migration-chain ordering

Date: 2026-12-24

## Scope

This validation covers integration of current `main` into the remediation
branch after `main` advanced with the approved ecosystem/Invest change set.
It is not a merge of the remediation merge request, a production migration,
a deployment or release authorization.

## Reproduction

The remediation branch and `main` had independently added Invest migrations
after their merge base. The remediation branch used numeric prefixes
0052–0071; `main` independently added:

- `0052_expectation_snapshots.sql`;
- `0053_guidance_documents.sql`; and
- `0054_expectation_calibration_reports.sql`.

A naive integration therefore had three duplicate numeric migration prefixes:
0052, 0053 and 0054. The reproduction log is
`/home/ubuntu/merge-main-migration-prefix-reproduction.log`, SHA-256
`647591ff2a070f6734ed0fe58fd8dc4898b9e2917c34aea8a2cf1ce90a6381f9`.

The integration also exposed two semantic conflicts that textual merging did
not resolve automatically:

1. `market.ts` needed both the branch's exact-decimal quote arithmetic and
   `main`'s Yahoo expectation-research fetch path; and
2. new expectation/calls fixtures used numeric literals where the branch's
   hardened exact-decimal types require decimal strings, and omitted the
   confirmed-email fact required by the hardened internal-tier boundary; and
3. `main`'s three new migration files carried their own `begin;`/`commit;`
   transaction control, which the consolidated platform migration contract
   forbids because transaction ownership belongs to the migration runner.

The first canonical full-gates attempt on the integrated tree reached the
Invest migration contract and failed exactly on those six transaction-control
statements. That invalid-but-useful reproduction log is
`/home/ubuntu/merge-main-gates.log`, SHA-256
`66a4635859d5d53af24e90cfc24b2130d7c13a4b8df794364fa807eb34cb441e`, rc1. It
is not a final gates pass.

## Root cause

Two long-running branches independently extended the same forward-only
migration chain and the same Invest market/calls surfaces. Git could merge
most text mechanically, but migration ordering, exact decimal fixture types,
confirmed internal identity and generated binding/catalogue parity required
semantic integration.

## Correction

`main` remains authoritative for its already merged 0052–0054 migrations.
The remediation branch's previously unmerged Invest migrations were renumbered
forward as a contiguous chain:

| Before integration | Integrated name |
|---|---|
| `0052_realized_export_snapshot.sql` | `0055_realized_export_snapshot.sql` |
| `0053_server_ordered_row_sync.sql` | `0056_server_ordered_row_sync.sql` |
| `0054_atomic_account_erasure.sql` | `0057_atomic_account_erasure.sql` |
| `0055_erasure_operation_receipts.sql` | `0058_erasure_operation_receipts.sql` |
| `0056_realized_export_single_json.sql` | `0059_realized_export_single_json.sql` |
| `0057_external_inference_consent.sql` | `0060_external_inference_consent.sql` |
| `0058_charter_draft_sync.sql` | `0061_charter_draft_sync.sql` |
| `0059_charter_sign_commit.sql` | `0062_charter_sign_commit.sql` |
| `0060_charter_confirm_commit.sql` | `0063_charter_confirm_commit.sql` |
| `0061_charter_lifecycle_receipts.sql` | `0064_charter_lifecycle_receipts.sql` |
| `0062_row_sync_exact_receipts.sql` | `0065_row_sync_exact_receipts.sql` |
| `0063_check_answer_retry_dedupe.sql` | `0066_check_answer_retry_dedupe.sql` |
| `0064_realized_export_server_cap.sql` | `0067_realized_export_server_cap.sql` |
| `0065_row_sync_admission_serialization.sql` | `0068_row_sync_admission_serialization.sql` |
| `0066_internal_tier_confirmed_identity.sql` | `0069_internal_tier_confirmed_identity.sql` |
| `0067_fill_currency.sql` | `0070_fill_currency.sql` |
| `0068_fill_numeric_bounds.sql` | `0071_fill_numeric_bounds.sql` |
| `0069_member_cash_amount_bounds.sql` | `0072_member_cash_amount_bounds.sql` |
| `0070_split_position_bounds.sql` | `0073_split_position_bounds.sql` |
| `0071_invest_market_news_latest_rpc.sql` | `0074_invest_market_news_latest_rpc.sql` |

Operational references in the wiki, static contracts and the Invest SQL
runner were updated. Historical validation records before this integration
keep their original filenames as point-in-time evidence; this table is the
current mapping.

`market.ts` now combines exact fixed-precision decimal arithmetic with the
new Yahoo expectation-research fetch path. Fixtures were corrected rather
than weakening the exact-decimal or confirmed-internal-boundary types.
Invest's Flutter bridge, all-products Kotlin/Swift UniFFI surfaces and
product-only Invest Kotlin surface were regenerated. The French review
catalogue was regenerated at 6,140 strings.

The three main-side migration files no longer carry `begin;`/`commit;`; their
schema statements are unchanged. This is an integration correction before the
first integrated deployment of those files, not a migration-prefix rewrite
and not a weakening of the migration contract. If any environment has already
applied the main-side files, the transaction-control removal creates no schema
difference to reapply; production migration-ledger compatibility remains part
of release verification rather than something assumed here.

`tool/ci_static_contracts_test.py` now has an executable Invest migration
prefix uniqueness contract.

## Regression evidence

Duplicate-prefix mutation evidence:
`/home/ubuntu/merge-migration-prefix-mutation.log`, SHA-256
`acc25e79e70477f9879ad7a85a6b7b134871267e7c535562fc24451505fe3739`. A copied
temporary duplicate-prefix migration made exactly the new uniqueness contract
fail (`75 != 74`); the file was removed before final validation.

Final static contracts:
`/home/ubuntu/merge-static-final2.log`, SHA-256
`0d53e5d23b60e0f31d17c6ce0a0b542e05bd87b0a1759699e4c0ee7a86516938`, rc0,
86/86 tests.

Integrated Invest Deno evidence:
`/home/ubuntu/merge-invest-deno-final2.log`, SHA-256
`d95e4ec75be90b68298e958c2ad5b6b7e7c73d2dc47f251d83c6a47f4f4bec8f`, rc0,
445/445 tests plus all edge-entrypoint typechecks. Two earlier integration
runs were not accepted as final evidence: the first exposed numeric fixture
types, and the second exposed the missing confirmed-email fixture fact. Both
defects were corrected in fixtures without weakening product types.


Invest migration transaction contract:
`/home/ubuntu/merge-invest-migration-contract.log`, SHA-256
`ca7cf589e9fbdbea677be5eeac731d8155fd889f5954af0f6ab7426a9dd5b3ea`, rc0,
both transaction-boundary tests passed after the correction.

Disposable PostgreSQL 18 Invest migration/RLS evidence:
`/home/ubuntu/merge-invest-sql-final.log`, SHA-256
`760f2342593d85344a561009e84c2bbd87b76e54a2d084a0ecc30840d802e99e`, rc0.
The complete 0001–0074 chain applied in order, including the main 0052–0054
expectation migrations and the renumbered remediation migrations; RLS
enumeration passed 328 checks with zero failures, followed by realized-export,
snapshot-concurrency, row-sync, split-retry, check-answer, Charter, erasure,
memory-consent, invite-claim and Charter-confirm concurrency suites.

UniFFI generation evidence:
`/home/ubuntu/merge-uniffi-build.log`, SHA-256
`a61f6097b2d5f7fc0eb03869e1693cb138e6409b9bf3075778692d801c76a377`, rc0 for
the all-products Kotlin/Swift generation, product-only Invest Kotlin
generation and final all-products rebuild.

Flutter bridge generation evidence:
`/home/ubuntu/merge-gen-invest-bridge.log`, SHA-256
`51faa83145db458d4af85ddbcc1e0ffa568e0a5f9398294e5f189c03590cb418`, rc0.

Kotlin binding evidence:
`/home/ubuntu/merge-kotlin-binding-final.log`, SHA-256
`72cb1d89f0d2d532f3e81c3e3b1b5e70615129133fa0910a2491d0417db97194`, rc0,
33/33 real-core Kotlin tests passed. An earlier command run from the wrong
Gradle working directory failed before any test and was not used as evidence.

Swift binding evidence:
`/home/ubuntu/merge-swift-binding.log`, SHA-256
`247affcf884492a31d4fb58d092fe9ec21252735d895e2aeb5a5c832216c5151`, rc0,
33/33 real-core Swift tests passed and the six native design-token checks
passed.

Documentation/French catalogue evidence:
`/home/ubuntu/merge-docs.log`, SHA-256
`cb5cc85ead535af835a0b5a0579e37be114f56d1bd3bd1da1b7817c57e1fb736`, rc0,
412 Markdown files clean; `/home/ubuntu/merge-fr-check.log`, SHA-256
`60e625a7b1ffd19a7c08faf406a186e65ac3d24e04c8c64fc26f2dfc21289bfc`, rc0,
6,140 French-review strings up to date.

Integrated Dart gate reproduction:
`/home/ubuntu/merge-main-gates-final.log`, SHA-256
`6312e825cca9bcb383034c0cb20361810dcf626a9b50eb06896960ecb66d9bc8`, rc1.
The first complete integrated-gates attempt passed the Rust, migration,
documentation, static and generated-file stages, then stopped in `apps/invest`
because the integrated calibration tests carried seven
`unnecessary_brace_in_string_interps` analyzer findings. A pre-scan of every
Dart workspace member, `/home/ubuntu/merge-all-dart-analyze.log`, SHA-256
`053f96f4006cde690c79a8bf335357f575a79596661c76c844688fdc8abe526e`, rc1,
showed every other member clean and exposed one additional site
`prefer_interpolation_to_compose_strings` finding. These were merge-compliance
defects in test/site source, not product-behavior changes.

Focused correction evidence: simple `nbsp` interpolations were corrected only
where the following delimiter makes braces unnecessary; braces needed before
identifier continuation were retained. The site's cards were extracted to a
small helper so the actions markup is composed by interpolation without an
unreadable collapsed string or weakened test expectation. Pre-existing site
test formatting was normalized. Invest analysis passed rc0
(`/home/ubuntu/merge-invest-analyze-fix.log`, SHA-256
`d660b56176ab48b69660f041e623990179f6a4db8b44625184e8c350bb25539a`); Invest
calls tests passed 10/10 (`/home/ubuntu/merge-invest-calls-test.log`, SHA-256
`538300e9149c0445069f36d1ce5fe77ab75f6bff6ec36cf3d76ea24268447ad1`). Site
analysis and formatting passed rc0
(`/home/ubuntu/site-analyze-fix3.log`, SHA-256
`2bd3034d2eb2812edcd896524a7f5c8e1355235f43378c8fc6227b103824ae44`;
`/home/ubuntu/site-format-check3.log`, SHA-256
`1ba1ab00c72b2ad8af9837d7ceb86828d8a9041d4a04c419d12168e8272ff645`), site
tests passed 62/62 (`/home/ubuntu/site-test-fix.log`, SHA-256
`b5d5775deaedaef96143a3854e88e3177d697c1a522c40e5fa166087f1c14387`), and the
generated public site remained byte-current for 194 files
(`/home/ubuntu/site-build-check.log`, SHA-256
`869da92211fbc0d92c5d576755d02a1c59c3e6830026221b8eda49c85c5bf89d`). The
all-member formatting pre-scan passed rc0
(`/home/ubuntu/merge-all-dart-format.log`, SHA-256
`5b8e358a21adf584069f2d654553d2c7d2c9c9d666ffa18ec3a784f61d823163`).

Canonical full gates on the corrected integrated tree:
`/home/ubuntu/merge-main-gates-final3.log`, SHA-256
`00febced863fa6e78c0a130b8462ef09dd2d9249ce5fc2a1a67b5318f39ecd9e`, rc0,
ending `== all gates passed`. This includes the required Rustfmt, strict
Clippy, Rust tests, product-feature compositions, cargo-deny, WASM, JPEG XL,
local-voice, disposable block-device/filesystem, Flutter format/analyze/test,
browser vault/isolation matrices, Library/Invest browser matrices,
cross-product browser recovery matrix and Linux native runtime evidence. An
intervening `/home/ubuntu/merge-main-gates-final2.log` rc127 was a harness
invocation from the wrong working directory and is not product evidence.

Controlled pipeline evidence: pipeline
[3244455887](https://gitlab.com/martin.constantineau/dutiva-platform/-/pipelines/3244455887)
succeeded on commit `439b7180e2626f700e8e01fdbcf7fdac21cbf5a7` with 39/39
successful executable jobs; manual `voice-tuning` and `voice-local` were not
run. Ephemeral Docker runner `61880346` was paused/inactive afterward. Issue
evidence is [issue #1 note 4569841604](https://gitlab.com/martin.constantineau/dutiva-platform/-/issues/1#note_4569841604)
with the cross-reference [issue #3 note 4569842765](https://gitlab.com/martin.constantineau/dutiva-platform/-/issues/3#note_4569842765).

## Boundaries

This validation integrates source branches only. It does not deploy the new
Invest expectation migrations or functions, does not verify a production
migration ledger, and does not authorize merge/release. Because the migration
renumbering happened before the remediation branch landed, no production or
published migration chain is rewritten by this correction.
