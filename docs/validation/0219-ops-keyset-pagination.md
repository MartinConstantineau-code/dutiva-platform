# Validation 0219 — Ops complete id-keyset paging

## Reproduced failure

Ops already used id keyset cursors, but a response shorter than the requested
1,000 rows was treated as completion. A missing or malformed final row key was
also treated as completion. `PostgREST` can enforce a lower server row cap than
the client's requested page size, so the first response can contain only 500
rows while later rows still exist.

The focused pre-fix fixture modelled a 500-row server cap and 1,005 synthetic
notification rows. The uncorrected public-core synchronization retained only
500 rows:

```text
ops capped collection: left 500, right 1005
```

Pre-fix focused log: `/home/ubuntu/ops-prefix.log`, SHA-256
`c829d6c33964b7653a18a34a927d1c3e82765982ffae5718b0a8901a6af526c6`, `rc:101`.

The same uncorrected public core was then run against disposable
PostgreSQL/PostgREST with a real 500-row `PGRST_DB_MAX_ROWS` cap:
`/home/ubuntu/ops-live-prefix.log`, SHA-256
`6cbb4e3e9a685a0836208ef2fb27e424e1374de41827eb4128aa39c790f365a7`, `rc:1`.
The direct fixture first response was exactly 500 rows with the final target
absent, and the uncorrected public Ops core returned
`{"notification_rows": 500, "target_present": false}`.

## Root cause

A short page is not completion when the server caps the response below the
requested size. Missing or malformed key evidence is not completion either:
returning partial rows would silently replace local organization history with
ambiguous server state. Completion requires id keyset paging until an explicit
empty page, with UUID key validation and duplicate detection on every row.

## Correction

Ops organization collection replacement reads now require an empty keyset page
before completion. Every row must carry a valid UUID `id`; malformed evidence
fails as `bad_response`, and duplicated cursor evidence fails as
`bad_pagination`. Rows are appended only after their keys are validated, and
the next cursor is the last validated id. The read no longer treats a short
page or malformed trailing row as completion.

No public product facade API changed; binding regeneration was not required.

## Evidence

Focused regression log: `/home/ubuntu/ops-focused.log`, SHA-256
`f0db087fd05f772e5754bac5ae9d4ef6c45a4be7dc13c29dc6c3b49154956012`, `rc:0`,
38 Ops-focused tests passed. The large-collection regression requires the
terminal empty-page cursor read; malformed-key and duplicated-key regressions
fail closed.

Repository-owned disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/ops-live.log`, SHA-256
`0d75bf5e8492795e3c53f6248b10cea6901e4dece74cc6e47010c5efcef04cee`, `rc:0`.
The fixture replayed all 17 Ops migrations, capped PostgREST at 500 rows, and
proved the direct first notification response exactly 500 rows with the final
target absent. The real public Ops core returned
`{"notification_rows": 1001, "target_present": true}` through the authenticated
Supabase-shaped transport.

Mutation evidence: `/home/ubuntu/ops-mutations.log`, SHA-256
`32bff2725113d57dc86e00315ea3672617c4151fc47b3795a46e2b5a979289ef`, `rc:0`,
3/3 detected, 3/3 controls passed, byte-exact restoration. The detected
mutations restored capped short-page completion, skipped UUID validation and
skipped duplicate-key validation.


Final cumulative strict Rust evidence:
`/home/ubuntu/cumulative-0218-0219-rust-strict.log`, SHA-256
`46d4aa524393b56cbb5d0773a0e3537c31b38a1ea1f33aca21a92f1d3a371afc`, `rc:0`:
rustfmt check, strict all-products clippy and 1,212 passed/10 ignored tests.

Final cumulative static contracts: `/home/ubuntu/cumulative-0218-0219-static-final.log`,
SHA-256 `e8ffde11a5a85a1ffc96e12c278ceb2de3cf2384b8f8c60a40f369ba28e32fa9`,
63/63 passed, `rc:0`. The first transferred static assertion incorrectly
expected an `hr_door()` call in the HR probe rather than the actual public
`hr_people()` read; that assertion defect was corrected, with the failed log
preserved at `/home/ubuntu/cumulative-0218-0219-static-first-failure.log`,
SHA-256 `2778ad6c56b605a6d964490bee7a0a2a1035bdb38ad57304b68c7ef319e71fd1`.

Final documentation validation: `/home/ubuntu/cumulative-0218-0219-docs-final.log`,
SHA-256 `295011230dafe5d3c1a1cbe753960b2a0b4feefcd7520382200712a64bdac780`,
384 Markdown files clean, `rc:0`.

Canonical full gates on the combined transferred tree:
`/home/ubuntu/cumulative-0218-0219-gates.log`, SHA-256
`2c1a51d013846820ad5667622d905b0f600c76155407bfda9a3d43c70ca23be2`, `rc:0`,
ending `linux native runtime: passed` and `== all gates passed`. This run
included the required browser matrices and the cross-product recovery matrix.

Remaining evidence to record before closure: controlled pipeline and issue
evidence.

## Cumulative transfer note

Validations 0218 and 0219 were reproduced and corrected independently, then
transferred as one batch because they correct the same replacement-cache paging
invariant in sibling product cores. Their final strict Rust, canonical full
gates and controlled pipeline evidence applies to the combined tree; no
regression, integration or mutation assertion was skipped, removed or weakened.

## Boundary

This validation covers completeness of Ops replacement-cache collection reads.
It does not make the multi-request collection one snapshot-isolated
transaction, does not alter module authorization, and does not deploy or
migrate a production backend. This is synthetic disposable
PostgreSQL/PostgREST evidence, not hosted Supabase, production deployment or
member-data evidence.
