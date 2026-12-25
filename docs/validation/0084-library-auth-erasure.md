# Validation 0084: Library Auth-user erasure

Date: 2026-12-18. This record covers the local backend completion of Library
account-data erasure: once ciphertext object cleanup is confirmed, the minimal
exact erasure receipt and deletion of the Supabase Auth identity finish in one
database transaction. It does not claim a production project, deployment,
member-data access, client account-erasure UI, or a decision about how long the
minimal erasure receipt is retained.

## Reproduced defects

1. The export/erasure SQL regression expected finished erasure to remove the
   Supabase Auth user. Before the correction it failed exactly:
   `FAIL finished erasure removes the Supabase Auth user: got 1, want 0`.
   Product rows and objects could be erased while the Auth identity remained.
2. While reviewing the same object-erasure path, a focused Deno regression
   showed `erase_account` issued one signed DELETE for the malformed key
   `shared/not-a-member-chunk` where zero object mutations were permitted. The
   direct erasure loop lacked the canonical/rewrite object-key validation the
   sweep already had.

## Implemented correction

- Migration `20261218010000_library_auth_erasure.sql` makes erasure operation
  ids globally unique and replaces `shelf_finish_account_erasure`. After the
  object deletion outbox and rewrite cleanup evidence are empty, the security
  definer RPC deletes `auth.users` for the erased identity and marks the exact
  receipt `finished` in the same transaction. An injected auth-delete failure
  leaves both sides untouched for retry; an already absent auth identity is
  treated as the desired end state only inside the receipt-finishing path.
- `library-storage` can reconcile a lost post-commit response the way the
  platform's other erasure endpoints do: the random operation id is a bearer
  retry credential only for the globally unique receipt it names. It cannot
  create an erasure or reach another storage action; a different signed-in
  member is `forbidden`; without a receipt the endpoint still requires a
  verified member session.
- Direct erasure now validates every claimed object row as that member/chunk's
  canonical object or rewrite generation before signing a DELETE, matching the
  sweep boundary.
- The backend README, edge-function README, sweep README and engineering wiki
  now state the actual transaction/retry boundary and the still-open receipt
  retention/purge decision.

## Regression and integration evidence

Commands run locally on 2026-12-18:

- Pre-fix SQL reproduction failed with the exact auth-user count error above.
- Pre-fix Deno object-key reproduction failed with one DELETE where zero were
  permitted.
- Post-fix focused Deno object-key regression passed.
- `bash tool/backend_checks_local.sh library-sql` passed. Its assertions
  include: injected auth-delete failure refuses completion; the receipt stays
  `objects_pending`; the auth identity remains intact; the successful finish
  removes the auth user; finishing is exactly retryable; erasure operation ids
  are globally unique; migration rollback/reapplication, quota races and sync
  races still pass.
- `bash tool/backend_checks_local.sh library-deno` passed, 74/74. This covers
  unauthenticated bearer-operation finish after the auth session is gone,
  wrong-member `forbidden`, no-receipt `not_signed_in`, exact retry without new
  rate-window work, malformed object-key refusal before mutation, rewrite-object
  drainage, and the existing endpoint contracts.
- `bash tool/backend_checks_local.sh library-live` passed against disposable
  PostgreSQL/PostgREST/edge/object-server processes. It proves the finished
  erasure leaves zero `auth.users` rows, a different signed-in member is
  forbidden, the invalidated-session exact retry succeeds by operation id
  alone, an unknown operation id without a session is `not_signed_in`, all
  product rows are absent, ciphertext objects are gone, and one finished
  receipt remains.
- `bash tool/backend_checks_local.sh library-supabase` passed with
  `SUPABASE_RC=0` against the real local Supabase Auth/PostgREST stack and a
  pinned disposable S3-compatible server. It includes local Auth user creation
  and sign-in, erasure completion, bearer-operation exact retry after Auth
  deletion, a 404 for the deleted user through the local admin Auth endpoint,
  no access for an unknown operation id without a session, object absence, row
  absence, and the real-core hosted object client drill.
- `python3 tool/library_migration_contract_test.py` and
  `python3 tool/migration_contract_scanner_test.py` passed.
- `dart run tool/check_docs.dart` passed (`249 Markdown files`) and
  `git diff --check` was clean.
- The full `tool/gates.sh` sequence passed with `GATES_RC=0` and
  `== all gates passed`: Rust 1066/1066 counted (six existing optional-input
  fixtures ignored and not counted), Library Flutter 109/109, browser speech in
  real Chrome, product feature/binding/WASM/static-contract/documentation
  gates, and the fail-closed cargo-deny dependency scan.

No skipped or environment-gated test is counted as passed.

## Boundaries

This is local disposable evidence only. There is no production Supabase
project, object bucket, deployment, production migration or merge. The Library
core/app do not yet expose a complete self-serve account-erasure flow; this
commit closes the backend Auth-identity completion and lost-response boundary
that flow needs. The minimal erasure receipt is still retained; how and when
it may be purged remains a founder/legal decision. Physical provider behavior
for B2 hidden versions or lifecycle timing is not claimed.
