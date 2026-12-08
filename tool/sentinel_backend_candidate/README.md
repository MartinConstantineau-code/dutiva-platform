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
