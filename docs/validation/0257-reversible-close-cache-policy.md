# Validation 0257 — Reversible organization closing/deletion cache policy

Date: 2026-12-25
Status: implemented; focused core regressions passing

## Product decision

A reversible organization lifecycle state is not the same evidence as member revocation.

- **Membership removal or member expiry** is authorization revocation. Validation 0256's physical cache and queued-write erasure remains the rule.
- **Press closing** and **Sentinel deletion-requested** are organization lifecycle states that an owner can reverse during the purge window. The organization may not receive new work while the state is pending, but rows already on the device remain readable for export. Writes queued before the state began are retained locally and are not admitted while the state is pending. If an owner cancels in time, sync resumes and those queued writes can complete. If the organization is purged or the membership otherwise disappears, validation 0256's revocation erasure applies.

This is the privacy-versus-recoverability boundary: reversible lifecycle suspension protects against new or post-suspension mutations without destroying recoverable pre-suspension work. It is not a claim that a member whose own access was revoked may keep organization data.

Press already exposed the export boundary in its product copy: a closing desk is closed to new work while local records remain readable for export. Sentinel now uses the same boundary and its bilingual deletion copy says so explicitly.

## Implemented behavior

### Press

No implementation change was needed for the cache decision; the existing core already refused new writes with `organization_closing`, stopped sync while closing, and kept local rows readable. The closing regression was strengthened into cache/queue evidence:

1. queue a campaign before closing;
2. close the organization;
3. verify the row remains readable;
4. verify a new write is refused;
5. sync and verify the queued write is not sent and remains pending;
6. cancel closing;
7. sync and verify the same queued write reaches the fake server.

Regression: `press::tests::an_organization_closes_by_typed_name_and_can_be_kept_before_purge`.

### Sentinel

Sentinel previously carried `deletion_requested_at` but did not use it to stop local work or queued sync writes.

The core now:

- refuses newly queued local mutations with `InvalidSentinel("organization_deletion")` when the active organization is deletion-requested;
- refuses requeueing a conflicted local row as a new mutation in the same state;
- refuses a new verification challenge and a non-crisis Vigil turn once deletion evidence is current on the device, while a crisis turn still receives its fixed safety reply;
- holds queued row writes during sync instead of calling `sentinel_row_sync_write`, while still reading server estate state;
- keeps rows readable for export during the reversible window;
- resumes the held write after cancellation.

The Sentinel app's bilingual copy now says deletion closes the organization to new work and tells the member to export what they need first. `SentinelRules` maps `organization_deletion` in English and French.

Regression: `sentinel_tests::deletion_request_holds_new_work_and_queued_writes_until_cancelled`.

## Focused evidence

Commands run from `core/dutiva-core`:

```bash
cargo test --no-default-features --features hr,ops,press,sentinel \
  an_organization_closes_by_typed_name_and_can_be_kept_before_purge
cargo test --no-default-features --features hr,ops,press,sentinel \
  deletion_request_holds_new_work_and_queued_writes_until_cancelled
```

Both targeted regressions pass.

## Boundaries

This validation uses in-memory stores and fake server transports. It does not test a production Supabase deployment, RLS, edge-function deployment, secure deletion, browser/app UI rendering, or physical SQLCipher behavior.

Sentinel server-side admission is not redefined here. The client now refuses and holds its own writes, but any direct server-write hardening for a deletion-requested organization remains a separate backend authorization task. In particular, durable exact retry reconciliation may need different treatment from new writes.

This validation does not alter Ops or HR. Ops's expired/closing hard-boundary treatment remains as documented in validation 0256; HR's closing organization leaves the membership list and is already governed by membership-removal erasure. Whether those product-specific hard-close choices should be harmonized with Press/Sentinel is a founder product decision, not an incidental cache implementation detail.

Legacy assistant proposals with `organization_id NULL`, organization-ceiling staleness, grouped-proposal action limits, and module-scope reduction for a still-valid member remain separate open verification/policy items.
