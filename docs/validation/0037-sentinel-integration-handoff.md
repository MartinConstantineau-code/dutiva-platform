# ADR-0037 integration handoff — managed protection

**Status:** Engineering reference contracts and backend candidates, not a
released managed-protection capability. Platform MR !146; canonical
decision [ADR-0037](../adr/0037-sentinel-managed-protection.md).
See the [validation history](0037-sentinel-management-foundation.md).
Do not merge unvalidated candidates as active backend migrations.

## Evidence at consolidation

- Platform source branch: `engineering/sentinel-managed-protection-foundation`.
- Backend: `dutiva-canada/cyber-security`; baseline main
  `9600b2c4782e225de75c1690ec13abe2861c8165060d129401782eb17b6c50f5`.
- 64 Python fixture tests, 47 distinct Node fixture/service tests, two
  actual isolated namespace tests passed locally (113 total).
- Strict native gate failed as intended: one actual nftables test was
  skipped for missing tooling. Twelve Rust tests are unexecuted.
- Four PostgreSQL migration candidates and four SQL test scripts are
  unexecuted. No Deno endpoint or real device service has been run.
- GitLab shared CI reports ci_quota_exceeded; backend connector has no
  write permission. No backend changes, native protections, production
  device enrollment or deployment were performed.
- The backend AGENTS and product specs still retain the old detection-only
  wording; update only the managed protection path in accordance with
  ADR-0037. Preserve existing probe and Vigil autonomy restrictions.

## Gate A — repositories and runners

Obtain backend Developer access with permission to create a branch and MR,
and restore shared CI or provision the existing platform local runner.
Use dedicated disposable Linux lab hosts with a supported kernel, Python,
iproute2, unshare and nftables. Do not run native tests against production
hosts. Provision Rust matching the platform toolchain and PostgreSQL
matching the backend environment, plus Deno for backend tests. On the
platform, the dedicated lab runner must carry tag sentinel-disposable-lab;
set SENTINEL_NATIVE_LAB_RUNNER=1 only after provisioning.

From a checkout of the engineering branch:

```sh
bash tool/sentinel_validate.sh local
bash tool/sentinel_validate.sh rust
bash tool/sentinel_validate.sh native
```

The last command must pass all three tests, not skip any. Run normal
platform gates too (Rust, Dart, docs, bindings, assistant and wording).
A green fixture run does not permit native release.

## Gate B — backend transfer and validation

Create a review branch from the current backend main. Compare against
the recorded baseline and reconcile any migration-number or schema drift.
Copy only the four numbered SQL candidates to supabase/migrations and
the four corresponding SQL test files to supabase/tests. Do not copy
the platform reference fixtures into backend runtime code. Follow the
candidate README in tool/sentinel_backend_candidate. On a fresh,
disposable local database execute the existing suite and all candidate
tests in a single psql session:

```sh
createdb sentinel_managed_test
psql -X -v ON_ERROR_STOP=1 -d sentinel_managed_test \
  -f supabase/tests/sentinel_test.sql \
  -f supabase/tests/managed_protection_test.sql \
  -f supabase/tests/managed_review_reservation_test.sql \
  -f supabase/tests/managed_grant_authority_test.sql \
  -f supabase/tests/managed_enrollment_test.sql
```

These candidate tests intentionally roll back their migrations. Add a
separate test applying the complete candidate chain once, then exercising
all final permissions and migration upgrades together; add it to backend
CI. Review pgcrypto schema, role inheritance, security-definer ownership,
privileges, FK lock behavior and Supabase API exposure. Concurrent
multi-session tests must cover invitation consumption versus replacement,
grant revocation versus admission, role removal, withdrawal, organization
deletion and asset archival. Do not apply any migration to production.

## Gate C — close authorization gaps before dispatch

The following are blockers, not future optional polish:

1. Implement bounded enrollment HTTP parsing, TLS, rate limits, verified
   client/asset ownership, proof-of-possession and a dedicated database
   principal. Wire the V2 proof/service candidate into actual Deno
   dependencies and test against PostgreSQL. Remove the broad service
   role's ability to call proof-trusting consumption or insert fabricated
   plans/approvals/revocations. Keep private keys on the device; support
   renewal, rotation, cancellation and offboarding.
2. Persist immutable policy versions and actual typed operation
   parameters. Derive policy authority from current server state rather
   than a caller-supplied number or digest. Check administrator or
   expressly delegated authority, tenant pause, device binding, grant
   bounds and expiry. Individual approvals must come from authenticated
   client actors, not a generic service insert.
3. Build atomic command admission with unique command/approval identities,
   stable asset-level locking across re-enrollment, rollout budgets and
   protected audit of accepted/refused actions. Reservation for review
   is not permission to execute. Recheck revocation and current authority
   at dispatch and immediately before execution. Define cancellation
   versus in-flight outcomes; unknown blocks retry until reconciliation.
4. Establish a signer registry, scoped release trust, canonical signed
   command and receipt formats, freshness, durable replay detection,
   credential rotation and secure transport. Keep audit metadata
   minimal; do not store secrets. Establish retention/export with
   tenant isolation and tamper-evident records independent of estate
   cascade deletion.

## Gate D — native firewall first

Implement the smallest supported native firewall adapter in the actual
agent. Use typed operations, minimum privilege, durable intent, exact
snapshot, management connectivity, verified recovery and independent
post-apply observation. Verify native package provenance, compatibility
and rollback floor. Extend disposable lab evidence to include interrupted
apply, network loss, partial failure, restart, rollback and offboarding.
The current loopback test proves only its specific rule/restore behavior,
not a production adapter. Do not enable encryption until the firewall
vertical slice is verified and an independent native encryption recovery
and interruption laboratory passes. Other control families follow ADR-0037
dependency order, not a blanket release.

## Gate E — product integration and release

Add real enrollment and managed-control status surfaces to Sentinel with
bilingual accessible strings, clear approval, revocation and recovery
states; never show fixtures as customer data. Connect independent
verification to existing finding rules without changing the read-only
probe path or model verdict restrictions. Test tenant isolation, operator
and client offboarding, export, absence/error handling and signed updates.
Run normal product/backend CI, native platform tests and documented smoke
checks; review evidence against ADR-0037. Merge reviewed code through the
normal MRs only after relevant checks pass. Keep all execution feature
flags off until the corresponding capability's release evidence exists.
No actual client changes are authorized by an architecture decision or
this handoff alone.

## Execution brief for the next coding agent

Work from MR !146 and the backend baseline above. Complete Gates A–E in
dependency order without asking for routine approval between steps.
Make small reviewable commits, test the real backend and native agent
rather than expanding disconnected simulations, report actual results
and blockers, and never claim a skipped gate passed. Escalate only
missing access, infrastructure or materially new client authorization.
Do not bypass CI or deploy candidate SQL to live tenants. Stop at an
unresolvable gate rather than fabricate execution evidence.
