# Validation 0218 — Careers and HR complete id-keyset paging

## Reproduced failure

Careers and HR already paged several replacement-cache reads, but the paging
was offset-based and treated any page shorter than the requested 1,000 rows as
the end. `PostgREST` can enforce a lower server row cap than the client's
requested page size, so the first response can contain only 500 rows while
later rows still exist. Offset paging is also not a stable snapshot when rows
are inserted or removed concurrently.

The focused pre-fix fixture modelled a 500-row server cap. The public Careers
core synchronized 500 of 1,001 public postings, Careers export copied 500 of
501 applications, and the public HR core synchronized 500 of 1,001 employee
history rows:

```text
careers postings: 500 vs 1001
careers export applications: 500 vs 501
hr employees: 500 vs 1001
```

Pre-fix focused log: `/home/ubuntu/hr-careers-prefix.log`, SHA-256
`eda560380497d634ffa66bc7094038a4979083b03ce8b387403f2953bd9119e1`.

The same uncorrected public cores were then run against disposable
PostgreSQL/PostgREST with a real 500-row `PGRST_DB_MAX_ROWS` cap:
`/home/ubuntu/hr-careers-live-prefix.log`, SHA-256
`81790a626d7b9ac3ac2dbd2c7a31ace693d8cd15539bdadfa197b325cec27d62`, `rc:1`.
The direct fixture first pages were exactly 500 rows with the final target
absent for employee history, public postings and applications. The uncorrected
HR core returned 500 rather than 1,001 people; the uncorrected Careers core
returned 500 rather than 1,001 postings and 500 rather than 501 exported
applications. Some final targets happened to be present because the old wire
ordering was not id order; the row counts are the failure evidence.

## Root cause

A short page is not completion when the server caps the response below the
requested size. Offset paging also relies on a stable collection snapshot that
separate requests do not have. Completion requires keyset paging ordered by a
unique key until an empty page. Missing, malformed or duplicated key evidence
must fail closed rather than silently replacing local history with ambiguous
partial rows.

## Correction

Careers' public postings, candidate applications and agent packages now use
complete ascending-id keyset reads; owner-unique export singleton rows remain
single reads, while export collections use the same complete keyset helper.
HR's pulled organization-owned collections use complete ascending-id keyset
reads. Only an empty page ends either read. Careers rejects missing, empty or
URL-unsafe keys and duplicates; HR requires valid UUID keys and rejects
duplicates. The organization singleton and intentionally bounded law feed are
not treated as complete unbounded collections.

No public product facade API changed; binding regeneration was not required.

## Evidence

Focused regression log: `/home/ubuntu/hr-careers-focused-final.log`, SHA-256
`44db78997b263e80f30c79ff27f6b5e23286315de402ad113854123f25a159cf`, `rc:0`.
The covered assertions include complete capped Careers synchronization/export,
the HR terminal empty-page read, no offset use, malformed-key fail-closed
behavior and duplicate-key fail-closed behavior. HR assessment fixture ids
used in strict fail-closed validation were corrected to UUID-shaped synthetic
ids, matching the real schema; this tightened fixture realism rather than
weakening the assertion.

Repository-owned disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/hr-careers-live.log`, SHA-256
`ebd7dc5a3ab547f2bdaa1224e8752a33aa3a48410fcaba0f437081bdd283f2e2`, `rc:0`.
The fixture replayed all 299 HR/Careers migrations, capped PostgREST at 500
rows, and proved the direct first responses exactly 500 rows with each final
target absent. The real public HR core returned `{"people_rows": 1001,
"target_present": true}`; the real public Careers core returned
`{"posting_rows": 1001, "posting_target_present": true,
"application_rows": 501, "application_target_present": true}` through the
authenticated Supabase-shaped transport. Employee rows are synthetic
terminated history because the server correctly enforces the active-employee
plan capacity; historical rows still make complete synchronization necessary.

Strict Rust evidence: `/home/ubuntu/hr-careers-clippy.log`, SHA-256
`663fbd803e3c239940ba876653563a64e87a8f290897736a8260e08f03672d5f`, `rc:0`.
The first strict run exposed test-only clippy naming conflicts and one obsolete
export-page doc comment left by the correction; both were corrected rather
than suppressed.

Mutation evidence: `/home/ubuntu/hr-careers-mutations.log`, SHA-256
`9f6bb4de08ab2899b0468ba29708b6f00c2d36497237524204811a4e9170b1a2`, `rc:0`,
6/6 detected, 7/7 controls passed, byte-exact restoration. The detected
mutations restored short-page completion, accepted malformed keys and accepted
duplicated keys in Careers and HR. The first mutation harness version was
invalid evidence because its HR short-page mutation did not compile after
comparing different integer types. That log is preserved at
`/home/ubuntu/hr-careers-mutations-first-invalid.log`, SHA-256
`3309e346abde12044d497e1376524820072846959c19df821a62372786dcd568`; the
mutation was corrected to compile before acceptance rather than counted as
product evidence.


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

This validation covers Careers board/application/agent-package synchronization,
Careers export collections and HR replacement-cache collection reads. The HR
law feed remains intentionally bounded to the latest 50 rows, and owner-unique
singleton rows are not collection history. This is synthetic disposable
PostgreSQL/PostgREST evidence, not hosted Supabase, production deployment or
member-data evidence.
