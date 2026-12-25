# Validation 0255 — Organization membership revocation and stale-cache enforcement

Date: 2026-12-24
Status: implemented; focused and product-suite Rust evidence passed

## Scope and product decision

ADR-0020 required explicit enforcement evidence for offline authorization revocation; ADR-0034 carried the same open verification for organization-scoped assistant state. RLS is necessary server-side authorization, but it cannot by itself erase rows already present in an encrypted device cache or stop a queued write before sync reads the current membership set.

The enforced local rule is now uniform across HR, Ops, Press and Sentinel:

1. a sync reads current organizational memberships before it considers queued row writes;
2. a conforming membership replacement is the server's current tenant truth;
3. rows belonging to an organization no longer present are deleted from the product's encrypted cache in the same local transaction as membership replacement;
4. organization-scoped assistant proposals and their recorded execution/log rows for those dropped organizations are deleted in the same transaction;
5. because the queued write state disappears with the cached row, no write for a dropped organization is pushed after revocation.

Malformed membership evidence remains governed by validations 0240 and 0242: malformed collection or row evidence fails closed as `bad_response` and does not replace local state. A conforming empty array is different evidence: it means the member currently has no organization.

## Implemented correction

Press already deleted organization-scoped `agent_proposals` when membership replacement dropped an organization. HR, Ops and Sentinel now apply the same deletion beside their existing product-record deletion:

```sql
DELETE FROM agent_proposals
WHERE organization_id IS NOT NULL
  AND organization_id NOT IN (SELECT value FROM json_each(?1))
```

The deletion is inside each product's membership-replacement transaction, so membership state, tenant rows and tenant-scoped assistant state cannot be partially replaced. Deletion covers every assistant-proposal state, including pending proposals and recorded execution/log rows, because both can contain organization-scoped payload facts.

Ops also now treats an expired or closing organization as a hard local revocation boundary rather than merely hiding its rows: a fresh membership replacement physically erases that organization's server-scoped rows, including writes still queued from before expiry, and erases its organization-scoped assistant proposals in the membership transaction. The sync path repeats the same erasure before returning as defense-in-depth for a shut membership cached by an older client. A device/own Helm conversation remains the member's own local conversation and is not treated as organization server evidence.

## Regression evidence

One regression per organizational product drives revocation through the public `Core` facade against its fake server transport, while using physical SQL evidence for cache/log rows that the facade intentionally does not expose:

- HR: `hr_work::tests::assistant::revoked_membership_erases_cached_rows_queued_writes_and_proposals`
- Ops: `ops_work::tests::revoked_membership_erases_cached_rows_queued_writes_and_proposals`
- Press: `press::tests::revoked_membership_erases_cached_rows_queued_writes_and_proposals`
- Sentinel: `sentinel_tests::assistant::revoked_membership_erases_cached_rows_queued_writes_and_proposals`

Each membership test seeds an organization-scoped cached row and an organization-scoped assistant proposal before revocation, removes the server-side membership, syncs, and verifies all of the following:

- local memberships are empty;
- public tenant-row reads are empty;
- the physical product-cache rows for the dropped organization are gone;
- organization-scoped assistant proposals are gone;
- assistant log rows are empty;
- the fake server did not receive the previously queued tenant write.

Ops's pre-existing expired-grant regression was strengthened into physical evidence: `ops::tests::an_expired_grant_reaches_nothing_and_may_still_leave` now expires a consultant grant after one clean row has synced and while a second write is still queued, then verifies public reads are empty, physical `ops_records` and organization-scoped assistant proposals are erased, no expired-grant read occurs, and the queued write never reaches the fake server.

Focused membership result: 4 passed / 0 failed with:

```bash
cargo test --no-default-features --features hr,ops,press,sentinel \
  revoked_membership_erases_cached_rows_queued_writes_and_proposals
```

Mutation evidence was run for the new enforcement rather than only the positive path:

- removing the membership-replacement `agent_proposals` deletion from HR, Ops and Sentinel made exactly those three membership regressions fail while Press still passed through its pre-existing deletion; after restoration, all four passed;
- removing the shut-organization erasure from Ops's membership-replacement transaction made the expired-consultant regression fail before any sync-path cleanup could hide the gap; after restoration, it passed.

## Product-suite evidence

The complete HR, Ops, Press and Sentinel core feature suite was run with:

```bash
cargo test --no-default-features --features hr,ops,press,sentinel
```

Result recorded in this change: 452 passed / 0 failed / 7 ignored (the ignored tests require disposable live PostgreSQL/PostgREST harnesses). This suite includes the pre-existing membership-shape fail-closed evidence, role/module authorization tests, sync conflict/idempotency tests, assistant ceiling tests, the strengthened expired-consultant regression, and the four new revocation regressions.

Local quality gates also passed: `cargo fmt --check`, `git diff --check`, `cargo clippy --no-default-features --features all-products --all-targets -- -D warnings`, `dart run tool/check_docs.dart`, and `dart run tool/check_assistant.dart`.

## Boundaries

This validation uses synthetic rows, in-memory stores and each product's fake server transport only. It does not test a production Supabase deployment, direct server bypass, server-side RLS, migration deployment, on-disk SQLCipher encryption or secure deletion, organization switching among retained memberships, stale organization-ceiling updates, grouped-proposal action limits, cross-product identity isolation, or every product-specific closing/purge variant. Those remain separate verification obligations.

It also does not settle module-scope reduction while the membership itself remains valid. Ordinary read/write permission checks already hide or refuse newly requested actions under the current cached membership, but physical cache/queued-write treatment for a still-valid member whose module grants are narrowed requires its own explicit product decision and verification.

Legacy assistant proposals whose `organization_id` is `NULL` are likewise outside this validation. They are already inert because the proposal-scope check refuses unbound rows in organizational products, but their payload retention cannot be attributed safely to either a dropped or retained organization; deleting or preserving that legacy audit content is a separate product decision.

Press's reversible closing state and Sentinel's reversible deletion-requested state are also outside this validation. Unlike Ops's explicitly recorded hard closing boundary, those states can be cancelled during the purge window; erasing tenant rows and queued writes immediately would be destructive, while retaining them is stale cached access. That privacy-versus-recoverability tradeoff needs its own product decision and verification rather than an incidental sync implementation.

This validation also does not weaken server authorization. Server RLS/RPC admission remains authoritative for remote writes; the local deletion is cache hygiene and queued-write prevention after a truthful membership read. If membership evidence cannot be read or is malformed, sync fails closed rather than treating absence of evidence as revocation.
