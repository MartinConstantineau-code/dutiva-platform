# Sync: HR and Careers

Personnel and Carrières distinguish personal candidate records from shared organization records. The service checks competing edits before accepting changes. This reference explains the exact behavior; see [keeping information in sync](Sync.md).

## More technical details

## Contents

- [Careers candidate-owned rows](#careers-candidate-owned-rows)
- [Organization membership reads](#organization-membership-reads)
- [HR and Careers capped collection reads](#hr-and-careers-capped-collection-reads)
- [HR employer application-status writes](#hr-employer-application-status-writes)
- [HR shared rows](#hr-shared-rows)
- [HR insert-only rows](#hr-insert-only-rows)

## Careers candidate-owned rows

Careers' candidate-owned mutable rows (`candidate_profiles`,
`candidate_applications`, `candidate_agent_settings` and reviewable
`candidate_external_applications`) use server-authoritative compare-and-write
admission. The server owns a monotonic `sync_revision`; a local mutation sends
the revision it read, and a stale base is `sync_conflict` rather than silent
whole-row overwrite. Profile and settings writes admit only their mutable
columns. An application insert is limited to the candidate-owned application
facts; afterwards the candidate may only withdraw it. A prepared external
application may only move from `needs_review` to `skipped`, or from a
durable `unconfirmed` outcome to `closed`; `unconfirmed` remains uncertain
and never becomes permission to send it again. Employer-side
pipeline writes use their own compare-and-write admission RPC and advance
the same server revision.

Direct candidate mutation policies are closed. Profile deletion also uses the
same admission RPC, so it cannot be bypassed as a destructive direct write.
Each local mutation mints a hidden operation UUID; the server writes the row
and durable receipt atomically and replays it only when the operation id and
a SHA-256 fingerprint of the exact table, row, base revision, payload and
delete flag match. Reusing the id with different facts is `key_conflict`.
Acceptance writes the returned server revision into the local row; a conflict
stays visible as `sync_conflict` rather than overwriting the newer server row.
The next server read keeps the authoritative row beside the conflicted local
copy on the device only. Careers' profile, application, agent-settings and
prepared-package screens then offer explicit bilingual resolution: accepting
Dutiva's copy replaces or removes the local copy, while keeping this device's
copy requeues the same local facts as a new operation over the authoritative
revision last read. Reapplying is deliberate, not another automatic retry of
the refused operation; it therefore mints a new operation id.

## Organization membership reads

The organizational door reads are replacement and routing evidence, not ordinary
optional lists: HR/Careers read `organization_members`, while Press, Ops and
Sentinel read their product membership RPC. A conforming empty array remains
meaningful evidence that the signed-in member has no organization. A malformed
non-array response is not equivalent evidence: the door read fails closed as
`bad_response` before cached memberships, organization ceilings or contact
metadata are replaced. Rows inside a conforming array must also carry the
the organization, member, role and module fields their contracts require; malformed rows fail closed
rather than being skipped or defaulted. Ops applies the same outer-shape and
row-shape rules when its team RPC replaces the cached member list. This
prevents corrupted transport evidence from being reinterpreted as lost
membership, authorization or team state.

When conforming membership evidence no longer contains an organization, HR,
Ops, Press and Sentinel delete that organization's cached rows and
organization-scoped assistant proposals in the membership-replacement
transaction. Because the row's queued-write state disappears with it, a write
queued before revocation is never pushed afterward. Ops treats an expired or
closing organization as the same hard local boundary while the flagged
membership remains visible: membership replacement physically erases its
server-scoped rows, including queued writes, and its organization-scoped
assistant proposals in the membership transaction, with the sync path repeating
that erasure for a shut membership cached by an older client; a device/own Helm
conversation remains the member's own local conversation.

Press closing and Sentinel deletion-requested states are reversible organization
lifecycle states rather than member revocation. Their local rows remain readable
for export during the purge window, new work is refused, writes already queued
are held rather than admitted, and cancellation lets those queued writes finish.
If the organization is purged or the membership disappears, the membership
removal erasure above applies. This boundary and its regressions are recorded in
[validation 0257](../validation/0257-reversible-close-cache-policy.md).

Ops treats a still-valid member's narrower module grants as member-specific
authorization reduction rather than a reversible organization lifecycle state.
Membership replacement physically erases rows no longer reached and applies
server Helm transcript provenance to the copy already cached: a thread whose
creation provenance leaves scope goes whole, while a visible thread keeps only
turns whose message provenance remains reachable. Missing or unknown provenance
stays only while the member reaches every Ops module. When the module scope
narrows or is already partial, assistant evidence whose action is not known to
belong to a still-reachable module is dropped. The owner/admin audit trail is erased
whenever the member no longer manages the team. A cross-module row stays while
at least one governing module remains reachable. Server Helm transcript rows
carry conservative server-written module provenance, and row security redacts a
row when any provenance module leaves the member's scope; local filtering
mirrors that boundary because server policy cannot erase copies already written
to the device. The backend boundary and its reversible widening/narrowing
evidence are recorded in
[validation 0259](../validation/0259-helm-transcript-module-provenance.md).
When only write or delete permission is reduced, the still-readable row and its
queued mutation stay on the device, but sync holds the mutation until that
power returns. A held plan-step deletion holds the plan's sibling step writes,
ordering RPC and activation with it, because the hidden step still occupies a
server place until the deletion is admitted. While activation is unresolved,
its marked task previews survive the server task-cache replacement; once the
server derives the real activation tasks, the previews leave rather than
duplicate them. A preview is read-only evidence, never a client task write;
unmarked server-derived tasks continue to refresh normally. This boundary and
its regressions are recorded in
[validation 0258](../validation/0258-module-scope-cache-policy.md).

## HR and Careers capped collection reads

Careers' public postings, candidate-owned applications and export collections
are replacement-cache reads in ascending id keyset pages. HR organization
collections and the watched-law change feed use the same ascending id keyset
rule (the feed is global reference data cached for the active organization;
local presentation remains newest first). PostgREST may cap one response below
the requested page size, so a short page is not completion:
only an explicit empty page ends the read. The response itself must be an
array; a malformed object or scalar fails closed as `bad_response`. Every row
key must be present and well formed (UUID-shaped in HR), and duplicated cursor
evidence fails closed as `bad_pagination` rather than silently replacing local
history with partial server state. Local ordering remains a presentation
concern because every row is read before the cache is replaced.

## HR employer application-status writes

Employer-side movement of a candidate application uses
`hr_application_status_write`. The operation carries the `sync_revision` the
member read; the server locks the operation and application, verifies the
caller is an owner or admin of the posting's organization, compares that base,
updates only the status, writes a durable receipt, and returns the new server
revision in one transaction. Exact retries replay the original admission; a
reused operation id with different facts is `key_conflict`, and a stale base is
`sync_conflict`. The employer cannot set `withdrawn`, and a withdrawn
application is closed.

Direct authenticated UPDATE on `candidate_applications` is closed, so neither
an old employer client nor a hand-written PATCH can bypass the comparison.
Candidate withdrawal uses the separate candidate-owned admission RPC described
above; service-role server writers remain unaffected. Rows cached before the
migration lacked a server revision, so the native core reads the current
revision once to enter the protocol; that is compatibility reconciliation only
and cannot reconstruct conflicts that happened before cutover.

## HR shared rows

HR's shared employee, case and compliance rows use the same
server-authoritative compare-and-write boundary. The server owns
`sync_revision` on `employees`, `hr_cases`, `compliance_tasks`,
`compliance_findings`, `hr_policies`, `hr_obligations` and the mutable
schema-driven records (`hr_leaves`, `hr_onboarding_tasks`,
`hr_performance_reviews`, `hr_expiry_records`, `hr_compensation_records`,
`hr_job_postings`, `hr_candidates`, `hr_wellbeing_initiatives` and
`hr_communications`), governed Advisor memory facts and organization settings and generated documents;
inserts and updates enter through `hr_row_sync_write`, which verifies
workspace-writer authorization for tasks/findings or owner/admin authorization
for the other rows, locks the operation and row, compares the exact base
revision, writes only allowlisted mutable columns, and stores the durable
exact-facts receipt atomically. Direct authenticated INSERT, UPDATE and DELETE
are closed on every covered table. Organization rows admit updates only to their own
settings row; creation stays the separate atomic server flow. Generated document
admission covers drafts/review/archive metadata but never client-controlled
signature state. Advisor memory facts are server-authored:
admission updates an existing fact, refuses to create a new one, and refuses
to forget one under legal hold. A stale base is `sync_conflict`; a reused
operation id with different facts is `key_conflict`. Rows cached before this
admission migration enter through the same one-time current-revision
reconciliation as employer application writes.

These are the currently inventoried HR organization-owned mutable-row
surfaces. Production deployment and migration application remain separate
release gates.

## HR insert-only rows

HR's case notes, document versions, document audit lines and memory audit
lines are immutable once filed. Their client-generated row id is the retry
identity. When an insert answers PostgreSQL's duplicate-key code, the core
reads that id in the same organization before accepting it: every field it
sent must match the server row, with timestamps compared at PostgreSQL's
microsecond resolution rather than as text. An exact match is the lost
response; a mismatch or absent row is `key_conflict`. This also prevents a
unique-version collision from being mistaken for a successful insert. It is
narrow compatibility reconciliation for immutable rows, not the general
durable-receipt mechanism used where later deletion or state changes can
erase the evidence of an operation.
