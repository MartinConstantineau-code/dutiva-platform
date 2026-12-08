# Sentinel backend migration candidate (not deployed)

Target: `dutiva-canada/cyber-security`, main at
`9600b2c4782e225de75c1690ec13abe2861c8165060d129401782eb17b6c50f5`.
Its current last migration is 0011. The platform branch carries this
candidate because the backend connector lacks write permission. This
directory is not a migration source for the platform and no automated
deployment is configured.

Copy the SQL to `supabase/migrations/0012_managed_protection_foundation.sql`
and the test to `supabase/tests/managed_protection_test.sql` in a review
branch of the backend, after rechecking migration order and drift.
From the backend root, on a fresh disposable PostgreSQL database, run:

```sh
createdb sentinel_managed_test
psql -X -v ON_ERROR_STOP=1 -d sentinel_managed_test \
  -f supabase/tests/sentinel_test.sql \
  -f supabase/tests/managed_protection_test.sql
```

The candidate test applies and rolls back its migration in the same
session after the established suite. Add production migration coverage
to the backend test chain only after review. Do not run against a live
tenant database. No PostgreSQL binary was available in this environment,
so syntax, constraints, privileges and tests are **not verified**.

Scope: private append-only service records for enrollment, individual
grants, exact plans, approvals and revocations. Composite foreign keys
match existing organization/asset isolation. Service role bypasses RLS;
no client privileges or read policies are granted. The service is not
yet built, so actor IDs, key fingerprints and expiry fields are storage,
not authenticated facts. Multiple enrollments may exist per asset; the
future enrollment service must serialize activation and revocation and
enforce asset kind, archival, organization deletion and role checks.
The unique fingerprint prevents reuse while records exist, not after
estate deletion. Parent cascade and owner/privileged database access
mean this is not tamper-resistant audit. Approval withdrawal, exact
payload bytes, trusted signer registry, atomic command/approval
consumption, concurrency and protected audit are outstanding. Nothing
here grants authority or connects to execution. Keep read-only probes
and Vigil verdicts unchanged.

Next: implement trusted enrollment and authorization RPC/service paths
with actual proof of possession, verified inventory, current role and
server time; test revocation/admission races and tenant isolation in
PostgreSQL before adding dispatch. Align backend AGENTS and product
docs with ADR-0037 in the same backend MR. Native execution is a
separate release gate.

## 0013 candidate: review reservation, not command admission

Copy `0013_managed_review_reservation.sql` into the backend migration
directory and `managed_review_reservation_test.sql` into its tests
directory. Append `-f supabase/tests/managed_review_reservation_test.sql`
to the same disposable psql test invocation above. The new test reapplies
both candidate migrations in its own transaction and rolls them back.

0013 proposes a service-only function for one immutable plan review
reservation and append-only approval withdrawal. It checks exact actor and
digest, current owner/admin roles, active asset/organization, expiries,
revocations and ambiguous enrollment. It uses parent-to-child locks and
a unique reservation row. It intentionally refuses non-read-committed
transactions. PostgreSQL syntax and concurrent lock behavior are untested.
The initial owner/admin-only restriction is a conservative candidate,
not a decision to exclude delegated client management in the product.

The function does not authenticate the actor, validate device proof,
verify command signatures, establish a current policy revision, check
rollout or emergency pause, consume an actual execution approval, issue
commands, or create tamper-resistant audit. It cannot authorize execution.
Revocation and issuance RPCs, enrollment proof, concurrency and
authorization tests, signed dispatch and independent evidence are still
required. The service role can append withdrawals; a future authenticated
service must validate the withdrawing actor. Parent cascades can remove
reservation history. Do not expose this function to client roles.

## 0014 candidate: authenticated grant issuance and revocation

Copy the third candidate migration and `managed_grant_authority_test.sql`
into their corresponding backend directories. Append
`-f supabase/tests/managed_grant_authority_test.sql` to the same psql
invocation. It applies all three candidate migrations in a fresh
transaction and rolls them back. Run earlier candidate tests before this
one because 0014 removes their direct service grant insert privilege.

0014 derives the issuer and revoker from `auth.uid()`, checks current
membership under row locks, binds an individual grant to an exact
asset/enrollment/grantee/capability/version, and checks server time,
enrollment expiry/revocation and ambiguous enrollment. Revocation is
append-only and idempotent. Ordinary service-role direct insertion into
grant and grant-revocation tables is withdrawn. No client can directly
read or write the private records. Both RPCs are callable by authenticated
users but refuse callers outside the scoped owner/admin roles.

The initial 24-hour maximum grant lifetime, owner/admin-only actor
scope and read-committed isolation are provisional candidate choices.
Policy version is still supplied rather than resolved from a current
policy registry. There is no enrolled-device proof, current policy
authority, pause, execution approval, rate limit, durable audit or
dispatch here. Existing enrollment rows remain synthetic until the
authenticated proof-of-possession service is implemented. Review the
role model, lock order, grant duplication, revocation races and RLS
against actual PostgreSQL before exposing these RPCs. This is not a
deployed migration or permission to perform any client security change.

## 0015 candidate: enrollment invitation and proof of possession

Copy migration 0015 and its SQL test into the backend's corresponding
directories, then append the test to the same disposable psql invocation.
Earlier tests must run first because 0015 removes direct service-role
enrollment and revocation inserts. The SQL is unexecuted.

The WebCrypto module `managed_enrollment_proof.mjs` verifies Ed25519
proof over a domain-separated canonical invitation, organization, asset
and public-key fingerprint. It returns the digest of the separate random
bearer token and public-key material, not an enrollment verdict. Five
Node tests passed. A trusted future endpoint must bind the verified
inputs to the same RPC call; it is not implemented. The SQL trusts that
endpoint to verify proof; ordinary service role can invoke consumption
without proof, so it is not a standalone secure production boundary.

The candidate uses ten-minute invitations and 30-day enrollments as
provisional values, hashed tokens, parent locks, one-time consumption,
current issuer membership, key fingerprint uniqueness, enrollment
revocation and withdrawal of outstanding invitations. No private keys
are provisioned. Production needs a dedicated scoped database principal,
authenticated and rate-limited endpoint, explicit invitation cancellation,
key custody/rotation and recovery, actual ownership verification,
current policy registry, protected audit, concurrent PostgreSQL tests,
client UX and agent offboarding/uninstall verification. Never log the
returned invitation token. No SQL or native security changes were made.

## Consolidated enrollment candidate and validation

The unreleased proof format is now V2: the signed LF-terminated message
also binds the SHA-256 invitation token digest. A V1 signature is not
accepted. The new `managed_enrollment_service.mjs` binds verified proof
to the exact five consumption RPC arguments and returns a generic
refusal/unavailable result without logging secrets. It is tested with
an injected fake RPC, not a deployed Deno endpoint. Before wiring it
to an actual database, require TLS, bounded request parsing, rate
limits, a dedicated scoped principal, independent ownership checks
and an actual PostgreSQL integration test. The broad service-role
consume privilege is a production blocker, not a trusted proof
boundary. Migration 0015 now requires the public key and a matching
fingerprint; this assumes the earlier candidates have never been
deployed or populated. Existing records must not be silently migrated.
The superseded-invitation SQL test now uses its own correct token digest.

Local validation from the platform root:
`bash tool/sentinel_validate.sh local` (fixtures and optional lab),
`bash tool/sentinel_validate.sh rust` and
`bash tool/sentinel_validate.sh native` (strict: no skips).
The dedicated native CI job is enabled only after provisioning a
disposable runner tagged sentinel-disposable-lab and setting
SENTINEL_NATIVE_LAB_RUNNER=1. An absent runner or skipped job is
not native release evidence.
