# Backend: Ops

Gestion uses a service for shared organizational work. This reference explains how it reconciles uncertain assistant actions and handles personal account deletion. See [Gestion](Ops-App.md) for the product experience.

## More technical details

## Contents

- [Ops Helm execution recovery](#ops-helm-execution-recovery)
- [Ops personal erasure](#ops-personal-erasure)

## Ops Helm execution recovery

Migration `0017_helm_execution_recovery.sql` gives every Helm proposal a
server-generated `execution_id` before confirmation. When the member confirms,
`ops-ai` claims the proposal as `confirmed` before acting; a duplicate claim is
`execution_in_progress` rather than a second execution. A retry within five
minutes of the current execution lease is treated as still in progress, and
the core reports that answer as recoverable server uncertainty rather than a
domain refusal. After the lease, the
same execution id is reused as the row-sync operation id and as the created row
or workflow-run id, so recovery converges on the first effect instead of
minting another one. Recovery is not id-only: a recovered row must carry the
exact confirmed payload facts, status moves must already match their target,
and a workflow run id may be supplied only for a confirmed proposal in the same
organization. Once the final `executed` or `failed` receipt exists, repeating
the confirmation returns that stored outcome rather than executing again.

## Ops personal erasure

Ops account erasure is the serialized `ops_erase_account` RPC, added in
migration `0012_atomic_account_erasure.sql` (with its 0013 operation receipt).
Last-owner admission, closure of an organization left with no member, invitation-address
removal, usage/telemetry unkeying, memberships, Helm rows, profile and
the auth-user delete commit in one database transaction. The function
locks the mutable boundary, refuses any future exact `user_id` or
`member_id` table it does not know, and verifies every expected personal
row is absent before returning success. Organization-authored records
remain organization records with actor/person keys nulled.

Storage cannot join that transaction. Pre-0014 Helm attachment rows may
carry arbitrary legacy keys, so the RPC captures the exact keys after its
locks and commits them in the service-role `ops_erasure_cleanups` receipt.
`ops-ai` removes the currently mapped objects before the transaction and
the exact complete set after it; a post-commit failure is
`delete_incomplete` with `accountDeleted: true`, never success. The hourly
`ops-sweep` retries the receipt and deletes it only when every exact object
is gone. Migration `0014_helm_attachment_path_guard.sql` closes the old
member-write surface and confines every future server-written path to its
organization/member/attachment path, without rewriting or dropping legacy
rows. Current Helm attachment bytes are used for their turn and never
persisted; this exact-key cleanup covers legacy rows/files that did persist.
