# Validation 0185: Invest cash and recurring amount boundaries

Date: 2026-12-22  
Status: complete

## Scope

Validation 0164 left recurring-contribution amount boundaries unresolved. This
slice covers member cash entries and recurring-contribution amounts from the
canonical core contract through the Invest edge functions, the service-only
cash RPCs, direct replicated row writes, and disposable PostgreSQL/RLS
fixtures. It is not a production migration, production endpoint, market-data,
member-data or deployment test.

## Reproduced defects

Against the pre-fix database at commit `32ba2dbd`, disposable PostgreSQL
accepted all five boundary-breaking writes (`cash-prefix-probe.log`, SHA-256
`c6a50715a9f771b348f1f478f34106c2d9bd482cb70dfcf92f76cc31e7c013ca`):

- recurring amount `1000000000.01` accepted;
- recurring amount `1.001` accepted;
- recurring amount `0` accepted;
- `invest_post_cash` amount `1000000000.01` accepted; and
- `invest_post_cash` amount `1.001` accepted.

## Root cause

The core's `parse_cash_amount` contract is deliberately narrower than
PostgreSQL `numeric`: positive, at most 1,000,000,000, and no more than two
fractional digits, including fractional text whose excess digits are zeros.
The server had no corresponding cash-specific boundary. Recurring rows had a
cadence constraint but no amount constraint; the cash RPCs rejected only null,
zero and negative amounts; `record-cash` passed broader text straight into
ledger arithmetic; and assistant-created recurring rows were inserted without
canonical validation. Direct row synchronization therefore also had no
database floor for malformed recurring amounts.

## Implemented corrections

- `positiveCashAmountText` in `backends/invest/src/data/fx.ts` is the shared
  canonical positive cash boundary: plain decimal text, positive, at most
  1,000,000,000, and at most two fractional digits. Localized text, exponent
  text, nonnumeric text, zero, negative values, over-boundary values and
  over-precision text are rejected rather than rounded or coerced.
- `record-cash`, including its exact-retry operation-key path, validates
  before ledger arithmetic or receipt lookup. Assistant-created recurring
  contributions validate before row insertion and store the canonical amount.
- Migration `0069_member_cash_amount_bounds.sql` adds
  `invest_member_cash_amount_valid` and repeats the same boundary inside
  `invest_post_cash` and `invest_post_cash_once`. `invalid_amount` is stable;
  zero and negative postings keep the existing `amount_nonpositive` refusal.
- The migration constrains `invest_recurring_contributions.amount` for direct
  row writes. Rows already present whose extra fractional digits are only
  zeros are canonicalized without changing value (`100.2500` to `100.25`);
  truly invalid rows fail constraint validation rather than being repaired by
  inference.
- The row-sync exact-member-data fixture now uses valid cash text `100.20`
  rather than contract-breaking `100.2500`; exact representation is still
  proved because the trailing zero in the second fractional place is part of
  the accepted cash representation.
- `invest-ai` undo mapping preserves `invalid_amount` instead of collapsing it
  into a generic ledger failure.
- Backend wiki documentation was updated in the same slice.

An implementation defect was caught during validation: revoking execute on
the boolean constraint helper made authenticated direct recurring writes fail
with `permission denied for function invest_member_cash_amount_valid`, because
PostgreSQL evaluates table constraints as the writing role. The helper reads
no tables and remains executable so the constraint can actually enforce the
boundary for client writes.

## Regression evidence

Focused edge evidence (`cash-boundary-deno.log`, SHA-256
`fa62cb5c7e84d1e03303eb2dffec254b6836c6ad17095102ab78a9bbad69ff6b`) passed
5/5:

- exact acceptance of `1000000000`, `1000000000.00` and `0.01`;
- exact refusals for over-boundary, over-precision, trailing-zero excess
  precision, zero, negative, signed, exponent, localized and nonnumeric text;
- `record-cash` refuses before any ledger RPC, including the exact-retry path;
- the exact ceiling reaches the ledger RPC; and
- assistant-created recurring contributions refuse before row insertion.

`bash tool/backend_checks_local.sh invest-deno` passed 352/352 tests followed
by successful Deno entrypoint type checks (`invest-deno-cash.log`, SHA-256
`a6e002ff390ce733e618224536458d60976fa854016fc1eed705b41937eb1a3c`).

`bash tool/backend_checks_local.sh invest-sql` passed in disposable
PostgreSQL (`invest-sql-cash.log`, SHA-256
`6a18aa3aa115c180f24f17550d14a77bce6664c1f3f4892054d23cbde65b964c`):
`rls_enumeration: 293 checks, 0 failed`, followed by the realized-export,
cap/snapshot-concurrency, row-sync race, charter, erasure, memory-consent and
invite concurrency suites and `test:rls passed`. The SQL evidence proves:

- exact cash ceiling and cent-precision acceptance;
- stable over-boundary, over-precision, trailing-zero excess precision,
  infinity and NaN refusals in both the plain and exact-retry cash RPCs;
- no balance movement after refused probes;
- exact recurring magnitude and cent-precision acceptance;
- direct recurring refusal for over-boundary, over-precision, trailing-zero
  excess precision, zero, infinity and NaN amounts;
- the same precision refusal for an authenticated member's direct row write;
- migration-order canonicalization of pre-existing representation-only
  trailing zeros and proof that the new constraint is validated; and
- continued exact row-sync preservation of valid `100.20` cash text.

## Mutation evidence

Four targeted mutations were applied one at a time and every file was
restored byte-identically (`cash-mutations.log`, SHA-256
`7682b73bac09fd934496affcc9fe43f05e84f3fe4b3a153adcaa4b0a4e4c0c2c`):

1. Raising the edge cash ceiling made two focused Deno tests fail.
2. Removing assistant recurring validation made its focused insertion test
   fail.
3. Weakening SQL precision to three fractional digits made six SQL checks
   fail, including both RPC and authenticated direct-write probes.
4. Replacing the recurring table constraint with `check (true)` made seven
   SQL checks fail.

## Architectural assessment

Localized money parsing remains in the core; Flutter stays thin. The edge
receives canonical decimal text and validates before arithmetic for member
experience, but neither the edge nor PostgreSQL's broad `numeric` domain is
treated as sufficient by itself. The service-only cash RPCs repeat the
boundary because they are ledger trust boundaries. The recurring table
constraint covers direct replicated row writes that bypass the edge. A due
recurring row still posts through `invest_post_cash`, so the same ledger
boundary applies at execution time.

## Boundaries

- No production migration was applied and no production endpoint or member
  row was touched.
- This slice does not decide historical repair for truly invalid production
  rows. The migration canonicalizes only representation-equivalent trailing
  zeros; any truly invalid row fails validation closed and requires an
  explicit reviewed decision before deployment.
- Split-ratio/derived-position database-side enforcement and the
  tax-home/device-zone export-year decision remain outside this slice.
- No merge or deployment was performed.

## Final tree checks

Canonical `bash tool/gates.sh` on the final implementation tree passed with rc 0
and ended `== all gates passed` (`/home/ubuntu/gates-0185.log`, SHA-256
`d0dd57d8b3fdc56e8d85c0405a7a07f51ec53d5c463843459ceb1014bbe8c628`). The run
included Rust formatting/clippy/tests/product-feature composition/dependency
security/WASM/JPEG-XL/local voice, all Dart and Flutter package and app checks,
the real-Chrome voice suite, browser-vault matrices, cross-product browser
isolation, the production-shaped Library browser matrix, the Invest browser
preview matrix, the 24-pair cross-product recovery and save-retry browser
matrices, backend/static/generated-file contracts, documentation and French
review checks.

`git diff --check` passed. After this record was completed,
`dart run tool/check_docs.dart` was run again as a final record check.
