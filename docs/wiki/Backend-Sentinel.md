# Backend: Sentinel

Contrôle separates permission to request a security change from permission to carry it out. Its service checks authority at dispatch and again before execution. Those checks alone do not prove a device changed. See [Contrôle](Sentinel-App.md).

## More technical details

## Contents

- [Sentinel managed dispatch and execution recheck](#sentinel-managed-dispatch-and-execution-recheck)
- [Sentinel enrollment-status polling](#sentinel-enrollment-status-polling)
- [Sentinel personal erasure](#sentinel-personal-erasure)

## Sentinel managed dispatch and execution recheck

Sentinel's managed command path separates dispatcher preflight from the
execution-time recheck boundary. The no-login `sentinel_dispatcher` principal
can atomically claim or reconcile a command, read its exact signed work
package, and run the dispatcher preflight recheck; it cannot enroll devices,
admit commands or record receipts. Migration
`0069_execution_channel_recheck.sql` adds the separate no-login
`sentinel_execution_verifier` principal. Its exact public surface is only the
distributed execution rate ceiling and `sentinel_managed_execution_recheck`:
it never creates or reconciles a claim and never returns parameters, signed
work, asset routing or member data. `ready` means the already claimed
authority chain was current at one serialized database instant and is recorded
with execution-verifier audit attribution; it is not network dispatch,
execution, device stop/rollback, data access or production connectivity.

The non-deployed `sentinel-managed-execution-precheck` edge function is the
matching internal transport boundary. It authenticates its own rotating
in-band execution secret, applies the independent instance-local and
database-backed fixed-minute ceilings, accepts exactly
`{organization_id, command_id}`, calls only that recheck RPC, and answers only
`{status: "ready_at_recheck", command_id}` when current. It intentionally does
not transport command work or execute anything. Disposable PostgreSQL,
PostgREST, Deno and isolated-laboratory evidence is validation source only;
production service identity, credential custody, routing, TLS/deployment and
execution authorization remain separate release gates.

## Sentinel enrollment-status polling

Migration `0070_enrollment_status_verifier.sql` adds the proof-bound
`sentinel_managed_enrollment_status_poll` boundary for only the no-login
`sentinel_enrollment_verifier` principal. SQL validates exact tenant, asset,
enrollment, current-key fingerprint and whole-second freshness under the
enrollment row lock, consumes one canonical-proof digest in a short-lived replay
cache, and returns exact scoped control facts: active/expired/revoked
enrollment, active/deletion-requested organization, active/archived/unsupported
asset and `enrolled_through`. The cache is not audit evidence; rows are pruned
only after their proofs can no longer be accepted. Because the read is
side-effect-free apart from replay consumption, even an exact replay is refused
rather than replaying stale state.

The non-deployed `sentinel-managed-enrollment-status` edge function verifies
the canonical proof before database access, applies the enrollment
verifier's instance-local and database-backed rate ceilings, validates the exact
RPC outcome and returns only the reviewed response fields. Disposable agent
evidence signs a fresh status identity for every poll and reconciles a
successful active expiry through the monotonic local renewal schedule. This is
read-only laboratory control reconciliation, never device-health, dispatch,
execution, connectivity, rollback, uninstall or production polling evidence.

## Sentinel personal erasure

Sentinel account erasure is the service-only `sentinel_delete_account`
RPC. Migration `0013_verified_account_erasure.sql` completes the atomic
boundary begun in 0012, and migration 0014 adds its operation receipt: owner admission is serialized with the deletion,
the caller's invitation addresses are removed, organization AI usage and
telemetry lose the person key, member rows and the auth identity commit
together, and every known exact `user_id` table is verified empty of the
person before the established empty-object success response. A future
`user_id` table is a schema gap and refuses erasure closed until its rule
is added.

Sentinel currently has no attachment storage bucket or upload surface;
its chat attachment rows are metadata only and cascade in that same
transaction. A future byte-storage migration must add its erasure rule in
that migration rather than treating storage as a best-effort side effect.
