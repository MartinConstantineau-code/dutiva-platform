# Validation 0055: Library wrapped recovery-envelope writes

Date: 2026-12-17. This record covers the local backend endpoint and database
receipts for storing Library's wrapped recovery-code envelope. It is not the
interactive invitation/check-code device transfer, client integration,
production deployment or a product decision about exposing recovery-code
rotation.

## Reproduced defect

Before the correction, `library-sync` had no recovery-envelope write action even
though `shelf_keys` existed and export already understood the ciphertext-only
metadata. A focused endpoint regression added first showed the valid request
returning `400`/`invalid_request` instead of storing the envelope (`actual 400,
expected 200`). Direct database ledger writes were also impossible for a member
by design, so there was no authorized backend path for the client to store the
envelope.

## Implemented correction

`20261217080000_library_recovery_key.sql` adds:

- `put_recovery_key` as a bounded hourly action;
- `shelf_key_operations`, durable exact-retry receipts separate from the
  mutable latest envelope;
- canonical continuous-base64 validation for 32 through 4,096 decoded ciphertext
  bytes;
- database verification that the supplied payload fingerprint is the SHA-256 of
  the decoded ciphertext;
- serialized insert/replacement of the single wrapped envelope under the member
  account lock;
- exact retry that returns the original `inserted` or `replaced` outcome even
  after a later replacement, without rolling that replacement back;
- owner-only row security for ciphertext metadata/receipts and service-only
  write RPC execution;
- explicit erasure of recovery receipts with the rest of the member's product
  rows.

`library-sync` now exposes `put_recovery_key` only after member authentication
and active-device enforcement. It validates canonical ciphertext before rate or
write work, hashes the decoded bytes without copying a large transport string,
and returns stable `operation_conflict` when the database rejects reuse of an
operation id with different ciphertext. The recovery code and unwrapped library
key never enter the endpoint or database.

A distinct later operation may replace the envelope because the schema already
had `updated_at` and a recovery envelope is a wrap of the same library key, not
the key itself. Whether the product exposes rotation is not decided here and is
listed as an unresolved product decision.

## Regression evidence

Commands run locally on 2026-12-17:

- Focused pre-fix endpoint regression: failed with `actual 400, expected 200`.
- Focused post-fix endpoint regression: passed, including canonical transport,
  exact hash arguments and `operation_conflict` mapping.
- `bash tool/backend_checks_local.sh library-sql`: passed, including
  `LIBRARY RECOVERY KEY PASSED` plus all prior Library SQL suites, migration
  rollback, quota race and sync race. Disposable PostgreSQL evidence covers the
  first insert, byte-exact ciphertext storage, exact retry, same-operation
  conflict, later replacement, old-retry non-rollback, mismatched fingerprint
  refusal, malformed transport refusal, owner/stranger RLS, direct-write
  privilege refusal, service-only execution and erasure of receipts.
- `bash tool/backend_checks_local.sh library-deno`: passed Deno check and
  57/57 tests.
- `bash tool/backend_checks_local.sh library-live`: passed
  `LIBRARY LIVE RECOVERY ENVELOPE PASSED` and every prior live marker. The real
  host-run endpoint/PostgreSQL path stored the envelope, exact retry returned
  the same response, conflicting reuse returned `operation_conflict`, and
  ciphertext export returned the same envelope bytes.
- `bash tool/backend_checks_local.sh library-supabase`: passed
  `SUPABASE LOCAL DB RESET PASSED`, `SUPABASE LOCAL AUTH PASSED`,
  `LIBRARY SUPABASE DEVICE IDENTITIES PASSED`,
  `LIBRARY SUPABASE RECOVERY ENVELOPE PASSED`,
  `LIBRARY SUPABASE RESUMABLE UPLOAD PASSED`,
  `LIBRARY SUPABASE SECOND DEVICE DECRYPT PASSED`,
  `LIBRARY SUPABASE EXPORT PASSED`, `LIBRARY SUPABASE ERASURE PASSED` and
  `LIBRARY SUPABASE END TO END PASSED`.
- `python3 tool/library_migration_contract_test.py`,
  `python3 tool/backend_edge_config_test.py`,
  `python3 tool/request_envelope_contract_test.py` and
  `python3 tool/ci_static_contracts_test.py`: passed.
- GitLab CI lint for the updated pipeline: passed with no errors or warnings.
- Full `tool/gates.sh`: passed (`== all gates passed`).

No skipped test was counted as passed.

## Boundaries and remaining release defects

- No production Supabase project, production migration, B2 bucket, deployment,
  scheduler, Canada East evidence or production smoke exists.
- This is not the interactive ADR-0028 invitation/check-code transfer and does
  not prove the Rust/Flutter client uses the endpoint.
- The endpoint proves ciphertext transport and exact retry, not the client-side
  recovery-code cryptographic format; the core/browser evidence for that format
  remains separately recorded in validation 0028.
- Whether recovery-code rotation is member-visible, how often it is offered,
  and how the product words replacement risk remain unresolved product/founder
  decisions.
- Erasure Auth-user deletion and erasure-receipt retention/purge remain open.
