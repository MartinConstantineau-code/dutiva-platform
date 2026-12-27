# Sync

## Contents

- [The model](#the-model)
- [A sync, step by step](#a-sync-step-by-step)
- [Member-owned row replication](#member-owned-row-replication)
- [Sentinel risk accepts](#sentinel-risk-accepts)
- [Compare-write revision chaining](#compare-write-revision-chaining)
- [Sentinel mutable estate rows](#sentinel-mutable-estate-rows)
- [Invest Charter drafts](#invest-charter-drafts)
- [Careers candidate-owned rows](#careers-candidate-owned-rows)
- [Organization membership reads](#organization-membership-reads)
- [HR and Careers capped collection reads](#hr-and-careers-capped-collection-reads)
- [HR employer application-status writes](#hr-employer-application-status-writes)
- [HR shared rows](#hr-shared-rows)
- [HR insert-only rows](#hr-insert-only-rows)
- [Ops document versions](#ops-document-versions)
- [Ops collaborative rows](#ops-collaborative-rows)
- [Press mutable desk rows](#press-mutable-desk-rows)
- [Ops capped collection reads](#ops-capped-collection-reads)
- [Cancelling a pending entry](#cancelling-a-pending-entry)
- [Rejected entries](#rejected-entries)
- [A project behind the client](#a-project-behind-the-client)
- [Sessions](#sessions)
- [The `Remote` trait and its error contract](#the-remote-trait-and-its-error-contract)
- [Over Supabase](#over-supabase)
- [Memories](#memories)
- [Journey privacy](#journey-privacy)
- [Check-ins](#check-ins)
- [The field guide and the day's mode](#the-field-guide-and-the-days-mode)
- [Habits, the journal and Your record](#habits-the-journal-and-your-record)
- [Not built yet](#not-built-yet)

Back to [Home](Home.md). Offline-first sync between one device and one
product's Supabase project: `api.rs`, `ledger.rs`, `remote.rs` and
`supabase.rs` in `dutiva-core`.

## The model

- **Recording never waits for the network.** `record_cash` writes an
  outbox row and returns. The entry shows at once as pending, with the
  projected balance beside the synced one.
- **The server is the source of truth.** A sync sends the queues, then
  replaces the device's copy of the accounts, the last 500 cash events
  and Invest's trades with what the server holds, in one transaction:
  it lands whole or not at all.
- **Each entry carries an idempotency key.** Its `op_id` is a UUID made
  when it is recorded. The server applies each `op_id` once, so sending
  the same entry twice is safe.

## A sync, step by step

`Core::sync()`:

1. **Gets a fresh session.** The stored session is renewed if its access
   token expires within 120 seconds. No session means `SignedOut`.
2. **Reads the queue** in the order the member made the entries
   (`created_at`, then `rowid`).
3. **For each entry:**
   1. Under the database lock, re-checks it is still pending (the member
      may have cancelled it since the list was read) and marks it as
      being sent.
   2. Releases the lock and posts it to the server.
   3. If the server says the token expired, renews the session once and
      posts again. If renewing fails, the sync stops there with
      `SignedOut`.
   4. Retakes the lock and clears the "being sent" mark.
   5. **Accepted:** removes the outbox row.
   6. **Refused** (`Rejected(code)`): marks it rejected with the code and
      carries on with the next entry.
   7. **Anything else** (`Offline`, `Server`, `SignedOut`): counts the
      attempt and stops. Later entries wait, so entries always reach the
      server in the order the member made them.
4. **Refreshes the device's copy** of accounts and the 500 most recent
   cash events, then (Invest) the portfolio and check-ups, read whole and
   replaced in one transaction ([Core](Core.md#the-portfolio)). Accounts
   are a complete `(created_at, id)` keyset read because `PostgREST` can
   cap one response independently of the client's requested limit.
   Positions are a complete `(created_at, id)` keyset read for the same `PostgREST`
   cap reason as the trades collections. Prices for held symbols are read
   in bounded 32-symbol chunks so one filtered `PostgREST` response cannot
   hit the 1,000-row answer ceiling below the held set. Invest's
   member-owned row queue is pushed next ([below](#member-owned-row-replication)),
   then the trades are read whole and replaced before the time is recorded
   as `last_sync_at`. The watchlist, recurring contributions and saved
   scenarios are complete `(created_at, id)` keyset reads because `PostgREST`
   can cap one response independently of the client's requested limit; an
   empty page is the only end, and malformed or duplicated rows fail closed.
   Check-ups, goals, scan topics and alert rules use the same complete
   `(created_at, id)` keyset reads before their replacement cache is written.
   Charter versions use that `(created_at, id)` keyset read and are then
   restored to version-descending order; muted news sources use complete
   `(created_at, source)` keyset pages. Composite cursor values inside
   PostgREST `or`/`and` logic trees are quoted with ordinary single
   percent-encoding in the quotes: unquoted punctuation becomes logic
   syntax, while double encoding leaves typed values encoded instead of
   casting them. Headlines are selected on the
   server by `invest_market_news_latest`: the held/watched symbol scope is
   posted in the RPC body, never encoded as a growing `in(...)` URL, and
   the server returns the global newest-first bounded set. A failed
   portfolio, check-up or trades read fails the sync and keeps the last copy.

It returns `SyncReport { pushed, rejected, accounts, events }`.

## Member-owned row replication

Invest's watchlist, recurring contributions and saved scenarios use the
generic row outbox (`row_outbox`, `row_sync.rs`), the first tables of
[generic replication](../specs/generic-replication.md). The shape is
row-level rather than field-level:

- **The write is local first.** The product row and its outbox operation
  are written in one SQLite transaction. Rows and operations each carry
  durable client-generated UUIDs.
- **Whole rows, in order.** Each operation is an upsert with the whole
  row or a delete. A sync sends it to `invest_row_sync_write`; no server
  collection stamp is read first and no device clock is compared.
- **The server's admission order wins.** The RPC writes each operation in
  one database transaction: an upsert retires any older tombstone, while
  a delete removes the row and writes `invest_sync_tombstones`. After
  exact-retry reconciliation and before mutation, independent operations
  for the same member row take one transaction-scoped advisory admission
  lock, so a delete and upsert cannot overlap into row-plus-tombstone
  state that matches no serial order. The server assigns `updated_at` and
  a monotonically increasing `sync_revision`. This is a deterministic
  server order, not a claim about when the member acted while offline.
- **A lost response is safe.** The operation keeps one `op_id`; the
  server's durable `invest_sync_operations` receipt makes an exact retry
  return the committed result instead of applying the write again. New
  receipts carry a SHA-256 fingerprint of the table, row, operation and
  body: the same operation id with different facts is `key_conflict`.
  Receipts written before that fingerprint existed do not carry enough
  facts for the distinction; they remain replayable only for the same
  table and row rather than being rewritten into facts the server never
  knew.
- **The pull reconciles.** After the queue, `read_trades` replaces the
  device's copy from the server. This is why the layer does not need a
  change-feed cursor for these small member-owned collections.
- **Verdicts never use it.** Orders, fills, settlements and every other
  verdict-producing operation remain explicit server operations. Offline
  they are not replayed.
- **Failures keep the contract.** `Offline` and `Server` leave the write
  pending; `Rejected(code)` marks that row operation rejected without
  blocking independent rows behind it. Invest lists each refused row with
  its server code and a dismiss act; dismissing removes only that stored
  refusal. Schema-absent answers stay server gaps and retry.

During the client cutover, legacy direct PostgREST writes remain possible;
server-side triggers replace every caller-supplied timestamp and revision
and keep the row/tombstone pair atomic for direct inserts, updates and
deletes. Tombstones are member-readable reconciliation evidence. Legacy
cutover clients may still upsert them directly, but server triggers own
their time/revision, keep tombstone identity immutable, close direct
tombstone deletion, and turn a late upsert into a no-op when the row has
already been restored. Direct row inserts and deletes join the same
member-row admission protocol before mutation; insert revision allocation
itself joins that protocol rather than relying on trigger order, and
write-complete triggers recheck tombstone retirement after an upsert
conflict wait. Older native
clients can therefore preserve the server-order state boundary, but they
still write no durable operation receipt; a direct row DELETE that matches
no row also cannot leave new tombstone evidence beyond its follow-up legacy
upsert. They do not provide the full exact-retry conflict-safety guarantee
until they run the release containing the server-ordered outbox.

## Sentinel risk accepts

A formal Sentinel risk accept is immutable once filed, so its locally
minted row id is also its exact operation identity. The core sends it to
`sentinel_admit_risk_accept`; the server checks owner/admin authority,
locks the operation, writes the risk accept, its finding dismissal and a
durable receipt in one transaction, and returns the existing receipt for
an exact retry. Reusing the id with different facts is `key_conflict`.
Receipt lookup happens before expiry or resolution checks, so a late
retry still learns that the original operation succeeded. During client
cutover a legacy direct insert remains admitted by the existing row
security, but an insert trigger writes the same receipt, letting an
updated client reconcile that row exactly.

## Compare-write revision chaining

Press, Sentinel, Careers, HR and Ops keep collaborative rows in a per-row
outbox rather than Invest's independent operation queue. When an admission
response races a newer local edit or delete, acceptance still writes the
returned server revision into the current raw row: that newer mutation was
made on top of the facts the admitted write carried. The newer mutation
keeps its own operation UUID; only the revision whose response arrived is
finished. This preserves the compare-write base chain without treating the
newer edit as sent. If a response is lost after its mutation has already
been superseded, exact automatic reconciliation may be impossible and the
row must fail closed as a conflict rather than guessing the server's current
revision.

## Sentinel mutable estate rows

Sentinel's mutable estate tables (assets, checks, watch items, attestations,
control states, finding triage, suggestion dismissal and memories) use the
same optimistic server-authoritative admission shape as Press:

- **The server owns the revision.** Every row receives a monotonically
  increasing `sync_revision`; caller-supplied revisions are never authority.
  Server-written verification, assessment, triage and resolution patches
  advance it too.
- **Writes compare the base they read.** `sentinel_row_sync_write` locks the
  operation and row in one database transaction. A new row has no base; an
  update or delete must match the server's current revision. A mismatch is
  `sync_conflict` and writes nothing.
- **Direct mutation is closed.** Members may read and insert genuinely new
  rows, but direct member UPDATE/DELETE privileges are revoked. A merge
  upsert needs UPDATE, so an old client cannot bypass the base comparison.
- **The estate guards still apply.** The durable receipt writer is private
  and security-definer, while the exposed RPC is a security-invoker wrapper.
  Before writing a row, the private writer marks the transaction as a member
  write; `sentinel_trusted` then remains false, so identifier, verification,
  probe-policy, triage, suggestion and assessment guards cannot be bypassed.
  Control states still require owner/admin authority, asset/check deletion
  requires an admin, attestations their maker or an admin, and memories their
  writer.
- **A lost response retries exactly.** Each local mutation mints a hidden
  operation UUID. The RPC writes the row and durable receipt atomically and
  replays that receipt only when the operation id and a SHA-256 fingerprint
  of its exact table, row, base revision, payload and delete flag match; a
  re-used id with different facts is `key_conflict`. The operation id is
  never row data.
- **The device keeps conflict evidence.** Acceptance writes the returned
  server revision into the raw local row. A conflict stays visible with
  `sync_conflict` rather than silently overwriting the server row. The next
  server read keeps the authoritative row beside the local copy as hidden,
  device-local evidence. The member then chooses explicitly: use the server
  copy (which may remove a row the server no longer has) or try this device's
  change again as a new operation over the revision last read. A conflicted
  delete is reapplied as a delete. The hidden evidence never becomes row
  data, is not part of a legacy operation identity, and is stripped from
  exports.

Disposable PostgreSQL evidence covers exact replay, revision advancement,
stale-base conflict, guard preservation, role-specific deletion and memory
ownership; live disposable PostgREST evidence covers the same RPC path a
client uses.

## Invest Charter drafts

Invest's one mutable Charter draft uses the same server-authoritative
compare-and-write boundary rather than generic whole-row replication. The
server owns `sync_revision` on `invest_charters`; a trigger assigns it on
every insert or update, including the server's signing and evaluation
transitions. Direct member INSERT, UPDATE and DELETE policies for drafts are
closed. Creation, editing and discarding go through
`invest_charter_draft_sync_write` with a hidden operation UUID, the draft id
when one exists, the base revision, exact body and operation kind. The server
serializes the holder's draft lifecycle, compares the base, writes the row
and durable receipt atomically, and returns the new revision. Exact uncertain
retries replay the receipt; the same operation id with different facts is
`key_conflict`; a stale or missing base is `sync_conflict`. Older clients
that still PATCH or insert the row directly fail closed after this migration,
so the backend migration is a release prerequisite for the revised client.

The native core stores the server revision with the local draft. While an
edit is unsent, that revision remains the base the edit was made from even if
a sync reads a newer server row underneath it. Acceptance writes the returned
revision into the local row, including when a newer local edit is already
waiting, because that edit was made on top of the facts the admitted operation
carried. If the device has already read a newer server draft state when that
response arrives, the response is stale: the row is never moved backwards and
the unsent copy stays conflicted. A pre-cutover cached draft without a
revision fails closed rather than guessing overwrite authority. The device's
unsent working copy is the
`charter.unsent_draft` sidecar, separate from the `charters` row so the row
can stay server truth even when the server signs or discards that same draft
id elsewhere. Revision and lifecycle conflicts preserve that sidecar, and
the draft view computes the conflict from durable base/server revisions
rather than relying on a write error having reached the app. The app's
explicit bilingual **Use the server version** choice reads the server
first, replaces the server rows and clears only the local sidecar; it never
uses uncertainty as permission to discard local work. This safe resolution is
destructive rather than a merge: comparing or reapplying the local edits is
still unresolved. Receipt rows are server-internal state
and are erased with the account; their broader retention/data-minimization
period remains the recorded founder privacy decision for sync receipts.

Signing, stress-edit confirmation, withdraw and decision answering are
lifecycle commits rather than direct row mutations. The current client mints
a stable operation id from the exact client-owned mutation facts. For a
sign those facts are the draft id, admitted body and base revision, signing
name, reason and review answers; for the other actions they are the target
id and answer payload. The service-only
`invest_charter_lifecycle_commit` RPC checks the durable receipt inside the
same transaction as the mutation. An exact retry returns the committed
response even when the first-time precondition is now false; the same
operation id with different client-owned facts is `key_conflict`.

The state transitions remain compare-checked and serialized. Signing checks
the draft revision and exact body under the draft-lifecycle advisory lock,
then commits the prior-version supersede, signed row, review decision and
receipt atomically. Confirmation revalidates the waiting row under its row
lock, verifies that the named prior version is exactly the one signed
version in force, and puts that supersede in the same transaction. Withdraw
and answer revalidate their target state in the database. A withdraw that
wins first therefore leaves both the withdrawn edit unconfirmed and the
version in force intact; a confirm that wins first makes withdraw's own
waiting predicate fail. Lost responses are exact replays, while concurrent
or altered mutations still fail closed.

Migrations `0059`/`0060`/`0061` and the revised `invest-bot` function are
one backend release unit. Apply the migrations before deploying the function
so the new edge never misses its RPC; the old edge still has the races and
lacks lifecycle receipts until that deployment, and the new edge fails
closed if the release order is reversed. Clients that omit the exact
body/base revision fail closed as `bad_sign_request`; current first-party
clients send those facts.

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

## Ops document versions

An Ops document version is immutable, and the server owns its number: the
insert trigger serializes concurrent writers, renumbers the new row when
needed, rewrites only the canonical storage path to that number, and files
it as current in the same transaction. The row id remains the retry
identity. When a duplicate-key answer comes back, the core reads the row by
id and organization; it accepts the retry only when every client-written
field matches, allowing exactly the server-owned `version_no` increase and
its matching canonical path. Anything else is `key_conflict`. This prevents
both a false refusal after a lost response and a false acceptance of an
altered row.

## Ops collaborative rows

Ops's mutable collaborative rows use server-authoritative compare-and-write
admission rather than direct upsert, PATCH or DELETE. The covered tables are
the CRM, comms, task, plan, workflow, approval, document-link, knowledge,
finance, governance and notification rows listed in migration
`0016_ops_row_sync.sql`; immutable `document_versions`, server-written
workflow runs, memberships, audit rows and Helm proposals are outside that
mutable-row RPC.

- **The server owns ordering.** Migration 0016 adds a server-assigned
  monotonic `sync_revision` to every covered row. A trigger numbers each
  admission; caller-supplied revisions are never authority. A document
  version's nested current-version pointer update and the server RPC's
  position-only plan-step reordering are server-owned and do not consume the
  row's client-mutation revision.
- **Writes compare what the device read.** `ops_row_sync_write` admits one
  insert, update or delete in one database transaction. It proves module
  write/delete authorization, locks the operation receipt and row, compares
  the base `sync_revision`, applies the existing lifecycle and provenance
  triggers, and returns the new server revision. A stale or missing base is
  `sync_conflict`; an insert into an existing or deleted key is
  `key_conflict`.
- **Direct mutation is closed.** Authenticated INSERT, UPDATE and DELETE
  privileges and the old broad member policies are removed on the covered
  tables. Reads are unchanged. Server-defined RPCs and the service role keep
  their write paths; `ops_move_plan_step` remains the narrow server path for
  plan ordering.
- **A lost response retries exactly.** Each deliberate local mutation mints
  a hidden operation UUID. The server stores a durable receipt atomically
  with the write and replays it only when the operation id and a SHA-256
  fingerprint of the exact table, row, organization, base revision, action
  and payload match. Reusing the id with different facts is `key_conflict`.
  Deletes write tombstones, so a later insert cannot silently resurrect the
  key as a new row.
- **Deferred facts remain durable.** A new row first carries placeholders
  for references or lifecycle facts that depend on rows admitted later in
  the same sync. The core keeps that mutation queued with the first phase's
  server revision until the deferred compare-write lands, so a crash or lost
  response retries each phase exactly. Plan activation is still one server
  transaction: when the deferred active status is admitted, the server's
  plan trigger derives the missing step tasks with it.
- **Server facts stay server-owned.** Revision, timestamps, creator,
  attribution, approval decision stamps, document version pointers, capital
  ledger totals, task provenance/recurrence lineage, plan activation time
  and assistant provenance are rejected or preserved by the admission RPC.
  Approvals admit only `status` and `note` after creation; notifications are
  never inserted through the shared path and their owner may update only
  `read_at` or clear the row.

Acceptance writes the returned server revision into the raw local row. A
conflicted local mutation remains visible with `sync_conflict` rather than
silently overwriting the server row. The next server read keeps the
authoritative row beside it as hidden device-local evidence (`_server_body`);
a conflicted deletion is visible again while its intent stays in
`_conflict_delete`. Neither key is row data: they are stripped from sync
payloads and exports. The app's bilingual row actions ask first, then either
adopt Dutiva's version or reapply this device's change as a new operation
over the revision last read. When the server no longer has the row, a kept
write is reinserted and a kept delete resolves to that deletion rather than
retrying forever; deleting a parent hides its cascade descendants on the
device (`_cascade_deleted`) instead of discarding their unsent changes. They
are not synced independently while the parent delete waits. Once the delete
is admitted, the server read that follows decides each child: cascade-removed
rows leave the device, while one the server moved out of the cascade comes
back with its unsent change. Hidden children also come back if the delete is
refused without a conflict, the server copy is chosen, or a new parent edit
abandons the delete.
Operation receipts and delete tombstones are durable server evidence; their
retention/purge window is an unresolved founder privacy and data-minimization
decision.

## Press mutable desk rows

Press's mutable desk tables (`press_campaigns` through `press_assets`,
excluding the server-written review queue and desk runs) use optimistic
server-authoritative admission rather than silent whole-row overwrite:

- **The server owns the revision.** Every row receives a monotonically
  increasing `sync_revision`; caller-supplied revisions are never
  authority. A server patch also advances the revision, so a client cannot
  treat only other members' writes as relevant.
- **Writes compare the base they read.** `press_row_sync_write` takes the
  base `sync_revision` in the same transaction as the row write. A new row
  has no base; an update or delete must match the server's current
  revision. A mismatch is `sync_conflict` and writes nothing.
- **Direct mutation is closed.** Members may still read the tables and
  insert a genuinely new row, but direct member UPDATE/DELETE privileges
  are revoked. A merge upsert needs UPDATE, so an old client cannot bypass
  the compare-and-write rule by omitting the revision. Inserts alone cannot
  overwrite a different row because the primary key remains protected.
- **A lost response retries exactly.** Each local mutation mints a hidden
  operation UUID. The RPC locks that operation, writes the row and its
  durable receipt in one transaction, and replays the receipt only when the
  operation id and a SHA-256 fingerprint of its exact mutation facts match;
  reusing the id with different facts is `key_conflict`. The UUID is stripped
  before row storage; it is never row data.
- **The device keeps conflict evidence.** After acceptance, the core
  records the returned server revision with the row. A conflicted local
  version stays visible with `sync_conflict` rather than being silently
  discarded or overwriting the newer server row. On the next read, the
  authoritative server row is kept beside it in device-local metadata
  (`_server_body`); conflicted deletion intent is kept separately
  (`_conflict_delete`) because the visible row is restored while the
  conflict waits. Neither key is row data: both are stripped before a
  sync payload and before export.
- **Resolution is explicit.** `press_use_server_row` replaces the visible
  row with that read server copy, or removes it when the server no longer
  has the row. `press_keep_local_row` rebases the local mutation on the
  read server revision and mints a new operation UUID; when the original
  mutation was a delete, it is reapplied as a delete rather than as a
  field write. Syncing again is not represented as resolving the conflict.
- **Dependent rows cannot be half-deleted.** Deleting a media list queues
  only the list: the database cascades its member rows in the same
  transaction when the delete is admitted. The members stay visible again
  if the list delete conflicts and the member chooses Dutiva's version.

Ordinary uncapped desk collections are read in keyset pages ordered by id
because PostgREST can cap one response below the client's requested page size;
only an empty page ends the read. The response itself must be an array, and
malformed collection shape or malformed/duplicated key evidence fails closed
rather than replacing the desk with partial history. Live disposable PostgREST
evidence covers exact replay, revision advance, `sync_conflict`, preservation
of the newer server row, and complete reads past a lower server row cap.

The server-written pending review queue is filtered and newest-first rather
than an ordinary ascending-id collection. It is read in backward composite
`created_at`/`id` keyset pages until an empty page proves completion; malformed
shape or malformed/duplicated key evidence fails closed before partial pages
can replace the local review queue. The sweep's explicitly latest-few desk
runs remain deliberately bounded, but even those filtered collection responses
must be arrays and otherwise fail closed.

## Ops capped collection reads

Ops organization collections are replacement-cache reads in ascending id
keyset pages. PostgREST may cap one response below the requested page size, so
only an explicit empty page proves completion. The response itself must be an
array; malformed collection shape fails closed as `bad_response`. UUID keys
are validated for every page, and malformed or duplicated cursor evidence
fails closed rather than silently truncating the organization's local copy.

## Cancelling a pending entry

A member can take back an entry only while it has certainly never left
the device:

- It must be `pending` with `attempts = 0`. Once a send has been tried,
  the server may hold it, even if the response was lost.
- It must not be the entry a sync is sending right now. `Core.sending`
  holds that `op_id`; it is set and cleared only while the store lock is
  held, and a drop guard clears it however the send ends. `cancel_pending`
  checks it under the same lock.

Otherwise the cancel fails with `AlreadySent` and the entry stays. The
core tests cover all three cases: a cancelled entry never reaches the
server, an entry cannot be cancelled mid-send (a paused fake server
holds the send open while the test tries), and an entry whose send
failed cannot be cancelled.

## Rejected entries

A refused entry keeps its reason (`error`), stops counting towards the
projected balance, and stays in the ledger until the member dismisses it
(`dismiss_rejected`). The app turns the code into a sentence
([Invest app](Invest-App.md#failures-into-words)).

## A project behind the client

A write the server answers with "no such column, table or function"
(`PostgREST`'s `PGRST202`, `PGRST204`, `PGRST205`; Postgres's `42703`,
`42P01`: `supabase::SCHEMA_ABSENT`) is the server's gap, never a refusal
of the member's change. The core reads it as `Server(code)`: the change
stays queued, the sync fails, and the app says the server didn't answer
properly until the project catches up. A check-in or memory an earlier
core marked refused with one of those codes goes back in the queue at the
next sync. The memory vault's own 404 is read more gently still
([Memories](#memories)): its absence never fails the sync.

Found 2026-11-20: Wellness's live project lacked
`portal_checkins.mira_reads`, which the core has sent and read since
2026-11-18. Every check-in push and pull failed, so check-ins never left
the device and Home showed the failure on every open. The column is
migration `20261120000002` in the Wellness repo.

## Sessions

`Session { access_token, refresh_token, expires_at, user_id, email }`
lives only in the encrypted `meta` table, as JSON.

- **Sign-in** (`verify_code`) stores the session and the owner's user
  id. If a different user id was there before, the database is wiped
  first.
- **Renewal fails** with `SignedOut` (the refresh token was refused):
  the session is cleared but the book and the queue are kept, so signing
  back in resumes them.
- **Sign-out** wipes everything, unsynced entries included. The app
  warns first and says how many entries would be lost.

## The `Remote` trait and its error contract

The sync engine talks to a `Remote`, never to HTTP directly, so it is
tested against a fake. Each method maps failures this way:

| Error | Means | The engine |
|---|---|---|
| `Offline` | The request may or may not have arrived. | Keeps the entry and retries it later with the same `op_id`. |
| `SignedOut` | The token is expired or revoked. | Renews once, then gives up to sign-in. |
| `Rejected(code)` | A definitive refusal with a stable code. | Marks the entry rejected. |
| `Server(code)` | A server-side failure worth retrying. | Keeps the entry for later. |

## Over Supabase

`Supabase` implements `Remote` ([Backend](Backend.md) has the full
endpoint list):

- **Requests:** a ureq agent with a 20-second overall timeout and a
  `dutiva-core/<version>` user agent. Every request sends the anon key
  as `apikey`, and the member's access token (or the anon key, for
  sign-in) as the bearer.
- **No float on the way in.** Numerics are selected with `::text` casts,
  so no amount ever passes through a JSON number.
- **No member data in a URL.** The email and the code travel in the
  request body.
- **Error codes** are read from `error_code`, `error` or `code` in the
  body, whichever is present.
- **An edge function's refusal keeps its code** (`call_function`): on any
  4xx but 401 the core takes the first of `error_code`, `error` and
  `code` that is a code (`snake_case`, not a sentence: some functions put
  English for a log in `error` and the code in `code`), so `not_in_tier`,
  `not_a_member`, `last_owner`, `ai_usage_limit` or `too_soon` arrive as
  `Rejected(code)`. Only a body with no code falls back: a 403 is
  `forbidden`, a 429 `rate_limited`.
- **401 and 403 are not the same.** A 401 means the session is gone:
  the core renews it once and retries, and signs the member out only if
  the renewal fails. A 403 is read from its body (`forbidden` and
  `session_dead` in `supabase.rs`): Auth's dead-session codes (`bad_jwt`,
  `session_not_found`, `session_expired`) and PostgREST's JWT errors
  (`PGRST300`-`PGRST303`) count as signed out, as does any 403 from
  `/auth/`; anything else is this call refused (a row policy, a role the
  member lacks), so it is `Rejected` with the body's code or `forbidden`.
  A refused cash entry is marked rejected and the queue moves on to the
  next; it never holds the entries behind it or tells a signed-in member
  they are signed out.
- **Retryable refusals.** `ledger_write_failed` and `rate_limited` from
  the edge function count as `Server`, so the entry waits instead of
  being marked rejected.

## Memories

`Core::sync` sends the memory queue after the cash queue, and pulls
memory changes after refreshing the cash ledger
([the memory record spec](../specs/memory-record.md), section 6).

- **Push:** operations go out in the order the member made them:
  create, patch, confirm, consent, delete and account-wide withdrawal.
  Every operation carries a durable UUID before its first attempt. The
  queue stops at the first one that cannot be delivered.
- **Positive authorization is versioned.** Creates carry the product-local
  account consent epoch and the member's explicit consent intent;
  confirmations and positive grants carry that epoch and the row revision
  they chain from. Withdrawal, deletion and account-wide revocation need
  no positive authorization version because they can only reduce access.
  The server writes an atomic receipt for every versioned operation and
  an exact replay returns the original receipt without mutating again.
- **Ordinary patches carry no authorization.** They remain column-limited
  row PATCHes for the six ordinary editable fields. Their durable local
  operation identity preserves ordering and retry behavior, but the
  current contract gives them no server receipt; this is a documented
  cutover limitation, not a consent path.
- **Receipt reconciliation is exact.** The operation id and memory id must
  match the queued operation. Acknowledged epoch, row revision and change
  sequence land in the same local transaction as the outbox removal. A
  delayed receipt is a snapshot at that operation's server transaction,
  so later queued local operations are laid back over it. A successful
  account withdrawal receipt must be newer than the epoch observed before
  the member withdrew.
- **A send counts as tried before it leaves.** So a memory forgotten
  while its first send is in flight still sends a tombstone, in case the
  server stored it.
- **`memory_deleted` or a server tombstone** means another device deleted
  the memory. The device drops it and everything queued for it. A refused
  positive operation suppresses local assistant access; a refused
  withdrawal or deletion stays locally suppressed and visible as needing
  review rather than being silently reversed.
- **Pull:** the cursor is the last monotonic `change_seq` applied, kept
  in `meta`; the pull also carries the account consent epoch. Pages of at
  most 500 are applied in one transaction each. PostgREST can cap one response
  below the requested page size; only an explicit empty page completes the pull.
  Non-monotonic or duplicated sequence evidence fails closed instead of risking a repeated or partial cursor.
- **Merging:** a row the server sends replaces the device's copy. The
  device's own unsent changes are then laid back over it, so a pull
  never undoes an edit or a consent withdrawal still in the queue. A
  tombstone removes the memory and its queue.
- **Legacy cutover:** store migration 42 holds pending legacy creates,
  confirmations and positive grants instead of rebasing old positive
  intent into the versioned protocol. Privacy-reducing withdrawals and
  deletes remain pending. A held content-only patch resumes once its
  server row is known and no unreconciled create must establish it first.
  The apps show `held`, `rejected` and `pending` states in English and
  French. "Review and sync again" is a fresh explicit member choice that
  mints new operation identities for content or confirmation with
  assistant access off; restoring access remains the separate positive
  consent act. A retry never refreshes the old positive operation.
- **Over Supabase:** the calls use the product's vault prefix
  (`invest` in Invest, `portal` in Wellness):
  - creates go through `<prefix>_memory_v2_create`;
  - confirm, grant, withdrawal, delete and account withdrawal go through
    `<prefix>_memory_v2_apply`;
  - ordinary patches PATCH the row;
  - the pull first reads `<prefix>_memory_v2_state` for the account epoch,
    then `<prefix>_memory_v2_changes` after the cursor.

  Both product backend trees under `backends/` implement this shape in their
  memory consent v2 migrations. The migrations add `change_seq` without PostgreSQL's
  volatile-default whole-table rewrite, backfill pre-v2 rows, and are
  tested against rows that existed before the migration. Disposable
  PostgREST evidence covers exact replay, altered-operation conflicts,
  legacy positive consent failing closed and withdrawal. Live deployment
  is not verified from this repo. A database rule's `raise exception`
  arrives as code `P0001`; the core reads the real code from its message.
  **The native path has not run against a real project yet.**
- **A project without its vault yet:** PostgREST answers a missing
  table (`PGRST205`) or function (`PGRST202`) with a 404. The core reads
  that as `Server("vault_absent")` (`remote::VAULT_ABSENT`), never as a
  refusal: the change stays queued, the pull is skipped, and the sync
  still lands, so the app shows no failure. Each sync tries again, and
  the queue goes out once the schema is applied. A change an earlier
  core marked rejected with either code goes back in the queue, in its
  order (`requeue_vault_absent`). Before this, Wellness's live app
  showed "Our side didn't answer properly" on every open (2026-11-20).

## Journey privacy

For Wellness, `Core::sync` first reconciles the four journey-privacy
switches on `portal_members`. Each changed switch is admitted on its own
through `portal_journey_privacy_write` with a durable operation UUID.
The conditional form carries the authoritative per-part server revision
the local choice was based on; a stale or unknown base is
`sync_conflict` and writes nothing. The four parts compare independently
even though they share one member row, so closing the journal does not
conflict with an unrelated mood-chart write. Successful admission
returns the new part revision, stored in the encrypted vault. Device
clocks are never compared. If the response is lost, retrying the
operation returns its receipt rather than reversing a later consent
choice; an otherwise identical upgraded retry may replay a
pre-conditional legacy receipt, while changing only the base on a new
conditional receipt remains `key_conflict`. A refused choice stays held
locally and is not overwritten or silently rebased. Clean parts apply
the server's state locally so every device and Mira's server-side
context enforce the same consent. A post-refusal pull also keeps the
authoritative server choice in device-local shadow columns for the
conflicted part. That shadow is never a second switch and is never written
back implicitly. `journey_use_server_part` accepts it without a network
mutation; because the effective consent changes, the same indexing,
withdrawal or sharing consequences run as for an explicit switch.
`journey_keep_local_part` deliberately rebases the conflicted local choice
over the exact authoritative revision last read with a new operation UUID.
Further changes to a still-conflicted part stay marked rather than silently
repairing the base. `journey_sync_error` exposes the durable transport code so
the Wellness app can state the conflict bilingually without inventing the
member-facing resolution UX. Legacy direct member-row writes still
maintain the per-part synchronization state during client cutover, but
they cannot supply bases and therefore cannot provide compare-write
safety.

## Check-ins

The sync then sends the queued check-ins and pulls the recent days
before it touches the memory queue
([Core](Core.md#check-ins)): `portal_checkins` is live on Wellness's
project, and a memory failure must not hold a check-in back.

- **Push:** `portal_checkin_sync_write` admits one day's `mood`,
  `energy`, `sensory_load`, `mira_reads` and `note` with a durable
  operation UUID. The server assigns `updated_at`; device clocks are
  never compared. Content and day mode are independent synchronization
  column groups even though they share one legacy physical row, so the
  conditional form carries the authoritative content revision the local
  write was based on. Creating content the server has never admitted has
  no base; changing admitted content must match its current content
  revision. A stale or unknown base is `sync_conflict` and writes
  nothing. Empty content is valid only when the row still carries a day
  mode; the server's content upsert preserves that independent mode rather
  than writing it. Successful admission returns the new content revision, stored
  in the encrypted vault's separate synchronization-state row. The day's
  mode stays as the member picked it. If the response is lost, retrying
  the operation returns its receipt rather than overwriting a later
  admission for the same day. New receipt fingerprints include the base;
  an otherwise identical upgraded retry may replay a pre-conditional
  legacy receipt, while changing only the base on a new conditional
  receipt remains `key_conflict`. The queue stops at the first day that
  cannot be delivered; a refusal is kept visibly pending and the queue
  moves on. The public check-in carries that content refusal as
  transport state so the thin client can state a conflict bilingually
  without inventing the member-facing resolution UX. A post-refusal
  pull keeps the authoritative content copy beside the local conflict as
  device-local resolution evidence, including authoritative empty content
  when the server admitted a clear and the shared physical row is gone.
  `checkin_use_server_content` accepts
  that copy without a network mutation; `checkin_keep_local_content`
  deliberately rebases the exact local content over that authoritative
  revision as a new operation. Neither primitive decides the member-facing
  resolution UX.
- **Mira's index:** after a save the core asks `portal-embed` to index
  the row, as the web does, so Mira can find the note (an empty note
  withdraws it) — or to withdraw it when the check-in is "Just me", as
  an unshared journal page is withdrawn. Best effort: the check-in is saved either way.
- **Pull:** the 84 newest physical days (twelve weeks), plus their
  independent content/mode synchronization states. A conflicted day is
  also read by name when it falls outside that window, so preserved local
  work never becomes unresolvable merely because it is older; this
  targeted evidence read does not widen ordinary retention. A state row can
  survive the narrow mode-only physical-row cleanup, so a later mode
  write can still name the server's absent-state authority. When that state
  has a server-issued revision but no physical row, the absence itself is the
  authoritative value: a clean independent content or mode group clears
  locally, while a conflicted group is not overwritten and instead refreshes
  its hidden copy used only by the explicit resolution primitives.
- **Against a real project:** the native path is exercised against the
  disposable PostgreSQL/PostgREST fixture in
  `backends/wellness/supabase/tests/member_row_sync_postgrest.py`;
  that is loopback evidence, not hosted Supabase or production evidence.

## The field guide and the day's mode

After check-ins, a Wellness sync sends the queued day modes, then the
field guide's lines and section switches, then pulls the guide
([Core](Core.md#the-field-guide)).

- **Day modes:** `portal_checkin_mode_write` admits only `day`,
  `day_mode` and the mode queue's own durable operation UUID, so the
  day's words are never resent with it. Its conditional form carries the
  authoritative mode revision, independent of the content revision. A
  stale or unknown base is `sync_conflict` and writes nothing; a
  successful admission returns the new mode revision. Clearing a mode on
  a day that has content preserves the content; clearing a mode-only day
  removes that otherwise empty physical row while retaining the
  synchronization state's absent-mode authority, and retrying the clear
  cannot remove a later content row. Other member hard deletes of
  check-ins are refused. The public check-in carries the independent
  day-mode refusal as transport state separately from the content
  refusal, so one column group's conflict is never misreported as the
  other's. A post-refusal pull keeps the authoritative mode (including an
  authoritative cleared mode) beside the local conflict. `checkin_use_server_mode`
  accepts that state device-locally, while `checkin_keep_local_mode` rebases
  the exact local choice over the authoritative revision as a new operation;
  content state is untouched in both cases.
- **Lines:** `portal_guide_line_write` admits the line's editable columns
  and `archived_at` with a durable operation UUID. The server assigns
  `updated_at` and `sync_revision`; device clocks are never compared.
  The conditional form carries the authoritative `sync_revision` the local
  write was based on: creating a genuinely new row has no base, while
  changing or archiving a row the server already holds must match its
  current revision. A stale base is `sync_conflict` and writes nothing.
  The public guide line carries the durable refusal code through both binding
  surfaces so the thin client can tell the truth: the compiled field guide
  says in English or French that Dutiva has a newer version of the line and
  that the version here was not erased. It does not show the raw code.
  Successful admission returns the new server revision, and the encrypted
  local vault stores it beside the row. Removing a line archives it; a
  deliberate version restore may bring it back as a new operation. A retry
  after a lost response returns its receipt rather than applying that old
  revision again. New receipt fingerprints include the base revision; an
  otherwise identical upgraded retry may replay a pre-conditional legacy
  receipt, while changing only the base on a new conditional receipt remains
  `key_conflict`. Live disposable evidence has two encrypted device vaults
  change one already-synced line offline in different ways: the first
  admitted edit remains authoritative, the stale archive is rejected, and
  PostgreSQL keeps exactly the edited live row plus the two successful
  mutation receipts. The same live drill also keeps a visible stale edit
  on the refusing device: the public row keeps that device’s words pending
  with exact `sync_conflict` transport state while PostgreSQL keeps the
  first admitted edit plus the two successful mutation receipts. A refused
  line keeps the authoritative copy last read beside it inside the encrypted
  vault, including an archived authoritative row fetched only for a conflicted
  id. `guide_use_server_line` accepts that copy without a network mutation;
  `guide_keep_local_line` deliberately rebases the conflicted local mutation as a
  new operation. Until one of those explicit resolutions runs, a further local
  edit remains marked with the same conflict instead of silently overwriting
  the server. The live drill proves server acceptance without a new receipt,
  local reapplication as a third successful receipt, and reapplication over an
  archived authoritative row through its exact archived server revision.
- **Sections:** `portal_guide_section_write` admits `section` and
  `mira_shared_at` with the consent switch's own durable operation UUID.
  Its conditional form uses the same server-revision base rule as a guide
  line. A stale switch is `sync_conflict` and writes nothing; successful
  admission returns and locally stores the new server revision. A retry
  after a lost response cannot reverse a later revocation or sharing
  decision. Live disposable evidence proves a first admitted unshare stays
  authoritative while another device's stale share is rejected. The
  hard-day section can never be shared.
- **Pull:** every live line and every switch, including the server revisions
  needed for later conditional writes. Because PostgREST can cap one response,
  the unbounded line collection is read in keyset pages ordered by id until an
  empty page proves the end; the fixed nine-section switch collection is read
  directly. The line read also asks for archived rows only for locally
  conflicted ids, so resolution can use the exact server revision without
  turning the pull into an unbounded archive scan.

  During the client cutover the seven-argument legacy check-in content
  RPC and three-argument legacy mode RPC remain admitted with their
  historic unconditional behavior. That compatibility window cannot
  itself provide same-row conflict safety; retiring it or otherwise
  hardening old-client/direct-write admission is a rollout decision still
  outside this validation, not a policy invented here.

  During the client cutover the fifteen-argument legacy line RPC and
  three-argument legacy section RPC remain admitted with their historic
  unconditional behavior. That compatibility window cannot itself provide
  same-row conflict safety; retiring it or otherwise hardening
  old-client/direct-write admission is a rollout decision still outside
  this validation, not a policy invented here.

## Habits, the journal and Your record

After the guide, a Wellness sync sends and pulls, in order
([Core](Core.md#habits-and-your-days),
[Core](Core.md#the-journal-the-letter-and-your-record)):

- **Habits, then ticks:** `portal_habit_sync_write` admits a habit's
  name, low-battery version, place and `archived_at` with a durable
  operation UUID. The server assigns `updated_at` and `sync_revision`;
  device clocks are never compared. The conditional form carries the
  authoritative `sync_revision` the local write was based on: creating a
  genuinely new row has no base, while changing or archiving a row the
  server already holds must match its current revision. A stale base is
  `sync_conflict`; it writes nothing rather than silently overwriting the
  first admitted write. Successful admission returns the new server
  revision, and the encrypted local vault stores it beside the row. A retry
  after a lost response returns its durable receipt instead of applying
  the write a second time. New receipt fingerprints include the base
  revision, so exact retry is reconciliation and altered reuse is
  `key_conflict`; a receipt written by the seven-argument legacy RPC can
  replay for an upgraded client's otherwise identical retry, while
  changing only the base on a new conditional receipt remains
  `key_conflict`. During client cutover that seven-argument legacy RPC
  remains admitted with historic unconditional behavior, so it cannot
  itself provide same-row conflict safety; retiring or hardening it is a
  rollout decision outside this validation. Live disposable PostgREST
  evidence also drives the real public Wellness core: one device admits a
  habit low-battery edit while a second device holds a stale archive, the
  archive is rejected without overwriting the edit, and the first edit
  remains the sole authoritative row revision. Habit rows and day ticks
  are independent synchronization groups on the device: the public
  `habits(day)` shape exposes each group's waiting/refused state and
  durable transport code separately, with `pending_sync` only as their
  union. The thin client translates `sync_conflict` and other refusal
  codes into member-facing English or French and never renders the raw
  code. Because a completed conflicted tick is still device-held state,
  the habits private moment remains visible until that state is clean.
  `portal_habit_tick_write` admits one day tick or untick with a durable
  operation UUID. A tick's member-visible fact is physical presence in
  `portal_habit_logs`, so presence alone cannot represent an intentionally
  absent tick. The server therefore keeps
  `portal_habit_log_states` keyed by habit/day as synchronization
  authority for both present and absent states; it is metadata, not a second
  member-editable copy. The conditional form carries the authoritative state
  `sync_revision` the local write was based on: writing a state the server
  has never known has no base, while changing a known present or absent
  state must match its current revision. A stale base is `sync_conflict` and
  writes nothing. Successful admission returns the state revision, and the
  encrypted local vault stores it beside the tick. Exact receipts include
  the base in their fingerprint; an otherwise identical upgraded retry may
  replay a pre-conditional legacy receipt, while changing only the base on a
  new conditional receipt is `key_conflict`. The legacy four-argument RPC
  remains admitted during client cutover with historic unconditional
  behavior, and legacy direct physical inserts/deletes are maintained in
  the same state table by trigger; that compatibility window still cannot
  itself provide same-row conflict safety. Pull requests every habit,
  archived ones included — another device needs the archived row to keep a
  past day's habit name — and the last 14 days of tick states. Because
  PostgREST can cap one response, the habit collection is read in keyset pages
  ordered by id and the tick collection in keyset pages ordered by its
  composite habit/day key; only an empty page proves the end. Even with
  complete ordinary paging, absence in that answer is not by itself enough
  evidence for a conflicted row while resolution must distinguish the exact
  read state: the conflicted habit is read again by exact id, and a conflicted
  tick outside the ordinary window by exact habit/day. Those targeted reads
  are resolution evidence only and do not widen ordinary retention. The pull
  carries each habit's and
  tick state's authoritative server revision, so clean rows written before
  this metadata existed reconcile their bases instead of silently
  overwriting an existing server state. After a compare-write refusal, that
  pull also stores the authoritative habit row or tick state in encrypted
  device-local copy fields. Those copies are resolution evidence only, never
  extra visible habits or answers and never written back implicitly. `habit_use_server_row` / `habit_tick_use_server` accept
  the authoritative copy device-locally without another network mutation;
  `habit_keep_local_row` / `habit_tick_keep_local` either reconcile
  device-locally when the facts already match or deliberately mint a new
  operation over the authoritative revision last read. A conflicted habit
  archive can be kept as an archive, and a conflicted active server row can
  be restored by accepting it, but keeping an active local habit never
  reopens a server-archived row because the server forbids reopening.
  Conflicted tick states outside the ordinary 14-day pull are read by exact
  habit/day as resolution evidence; this targeted read does not widen
  ordinary tick retention. These are technical prerequisites only: the
  member-facing resolution presentation, including where a conflicted
  archive should appear, remains an unresolved product decision.
- **Journal pages:** `portal_journal_sync_write` admits the page's words,
  `shared_with_mira_at` and immutable `local_day` with a durable operation
  UUID. The server assigns `updated_at` and `sync_revision`; device clocks
  are never compared. The conditional form carries the authoritative
  `sync_revision` the local write was based on: creating a genuinely new
  row has no base, while changing or deleting a row the server already
  holds must match its current revision. A stale base is `sync_conflict`;
  it writes nothing and the device keeps its local words pending as conflict
  evidence instead of silently overwriting the first admitted write or
  presenting them as synced. Editing the conflicted local copy does not
  quietly clear that evidence. The public journal entry carries the durable
  refusal code through both binding surfaces so the thin client can tell the
  truth: the compiled app says in English or French that Dutiva has a newer
  version and that the version here was not erased. It does not show the raw
  code. The next pull keeps the authoritative row beside the conflicted local
  copy on the device only. The core exposes two explicit resolution
  primitives through both binding surfaces: accept the server copy (including
  its deletion) or deliberately keep this device's copy as a new operation
  over the authoritative revision last read. Reapplying is never another
  automatic retry of the refused operation; it mints a new operation id. The
  compiled app still does not invent a member-facing resolution action while
  that product choice remains undecided.
  Successful admission returns the new server revision, and the encrypted
  local vault stores it beside the row. A delete is final: the same
  admission writes the server tombstone, and a later upsert is refused. If
  the first response is lost, retrying the operation returns its durable
  receipt instead of applying the write a second time. New receipt
  fingerprints include the base revision, so exact retry is reconciliation
  and altered reuse is `key_conflict`. A receipt already written by the
  seven-argument legacy RPC cannot contain that base; an upgraded client's
  otherwise identical retry may replay that legacy receipt, while changing
  only the base on a new conditional receipt remains `key_conflict`. When
  sharing changed (or a shared page
  was edited) the push then calls `portal-embed` to index or revoke it. A
  delete revokes before admission. Pull: every journal row, read in keyset
  pages ordered by id until an empty page proves PostgREST's response cap did
  not truncate the collection. Rows written before
  `local_day` existed keep it null rather than inventing a date. Journal
  and record tombstones are checked before and after an insert/update:
  PostgreSQL can perform the pre-insert check before waiting behind a
  concurrent delete, so the after-write check rolls a would-be resurrected
  row back inside its own transaction. The server-ordered RPCs also
  serialize independent operations for the same member row before writing,
  covering the case where a delete reaches the server before that row is
  present there at all. Live disposable PostgREST evidence also drives the
  real public Wellness core itself: authenticated sign-in, a committed first
  journal response lost before the client receives it, exact retry without a
  second operation receipt, a non-null captured `local_day`, deletion after
  reopening the encrypted local vault, and the final row/tombstone/receipt
  state in PostgreSQL. The same live drill opens two encrypted device vaults
  for one member, pushes independent journal writes concurrently, requires
  both devices to converge to both rows, then deletes one row while the other
  device holds an offline write: the delete propagates without resurrecting
  the row, the offline write survives, and PostgreSQL retains the exact
  tombstone and four operation receipts. The same drill then has two devices
  edit one already-synced row offline: the first admitted write remains
  authoritative, the second device's stale write is rejected as
  `sync_conflict` while its local words remain pending rather than falsely
  synced, and PostgreSQL holds exactly the first body plus the two
  successful mutation receipts. The drill also carries a correct-base write
  with a 1970 device timestamp before a stale-base write with a 2999 device
  timestamp: the past-clock write stays authoritative and the future-clock
  write is refused, proving admission order does not come from device clocks.

  During the client cutover the seven-argument legacy journal RPC remains
  admitted with its historic unconditional behavior. That compatibility
  window cannot itself provide same-row conflict safety; retiring it or
  otherwise hardening old-client/direct-write admission is a rollout
  decision still outside this validation, not a policy invented here.
- **Record items:** `portal_record_sync_write` admits the kind, name, note
  (stored as `detail.note`), optional date and Mira switch with a durable
  operation UUID. The server assigns `updated_at` and `sync_revision`; device
  clocks are never compared. The conditional form carries the authoritative
  `sync_revision` the local write was based on: creating a genuinely new row
  has no base, while changing or deleting a row the server already holds must
  match its current revision. A stale base is `sync_conflict` and writes
  nothing; the device keeps its local mutation held rather than silently
  overwriting the first admitted write or presenting it as synced. The public
  record item carries the durable refusal code through both binding surfaces so
  the thin client can tell the truth: the compiled app says in English or
  French that Dutiva has a newer version of the item and that the version here
  was not erased. It does not show the raw code.
  Successful admission returns the new server revision, and the encrypted
  local vault stores it beside the row. A delete is final: the same
  admission writes the server tombstone, and late retries return only their
  original receipt. New receipt fingerprints include the base revision;
  an otherwise identical upgraded retry may replay a pre-conditional legacy
  receipt, while changing only the base on a new conditional receipt remains
  `key_conflict`. Live disposable evidence has two encrypted device vaults
  change one already-synced record offline in different ways: the first
  admitted share remains authoritative, the stale delete is rejected, and
  PostgreSQL keeps exactly the shared row plus the two successful mutation
  receipts. Pull: every item. The pull keeps the authoritative row beside a
  conflicted local copy on the device only, and the core exposes explicit
  use-server/keep-local resolution primitives through both binding surfaces;
  the compiled app still does not invent a member-facing resolution action
  while that product choice remains undecided.

  During the client cutover the nine-argument legacy record RPC remains
  admitted with its historic unconditional behavior. That compatibility
  window cannot itself provide same-row conflict safety; retiring it or
  otherwise hardening old-client/direct-write admission is a rollout
  decision still outside this validation, not a policy invented here.

Each is queued by revision; a refusal is kept on the device, and what the
device still holds is never overwritten by the pull. Journal pages, record
items, habits, ticks, check-ins, day modes, guide lines, guide section
switches and journey-consent switches also carry the operation UUID for
the revision currently waiting,
while the server keeps those receipts in the shared
`portal_member_sync_operations` ledger. New receipts carry a SHA-256
fingerprint of the exact mutation facts: only an exact retry replays the
receipt, and reusing the operation id for different facts is
`key_conflict`. Receipts written before that migration do not contain
enough facts for the comparison; during migration compatibility they
remain replayable only for the same collection and row, never another
row. Admission receipts written after contract measurement distinguish
`legacy` from `conditional`; receipts written before measurement keep a
null contract because the server must not guess history. Direct table writes
have no operation UUID, so they are not fake receipts: admitted direct
authenticated member-row writes are instead counted in the server-only
`portal_member_sync_direct_write_counts` aggregate by collection and write
kind. RPC admission is marked inside its transaction so conditional and
legacy RPC writes are never miscounted as direct writes, and a refused write
rolls its count back with the refused mutation. During the client cutover,
legacy direct PostgREST writes remain possible because the server-side
`member_sync_legacy_writes_allowed` control is still true. The dormant
control is not a cutoff: when an authorized rollout change sets it false,
first-use legacy RPCs and direct authenticated member-row writes are refused
with `sync_upgrade_required`, malformed control state fails closed,
conditional writes remain admitted, and an exact retry of a receipt that
already exists still reconciles rather than executing again. Whether and
when to set that control false remains a rollout decision.
Even while it is true, server-side triggers replace caller-supplied
stamps/revisions, write journal/record delete tombstones, and refuse
direct hard deletes of habit/check-in/guide rows, but older clients do not
provide the lost-response guarantee until they run the release containing
the server-ordered operations. The Sunday letter is not
queued: it is read, and on a Sunday written, online
(`portal_mira_letters`), and kept on the device once seen.

Mira's conversation, the exercises and paths, and the community are not
part of the sync: they are online only, held by the server
([Core](Core.md#mira), [Practices](Core.md#practices),
[The community](Core.md#the-community)). Being online-only does not make a
single capped answer complete: path-enrolment history is read in keyset
pages ordered by newest start and enrolment id until an empty page, and
the exercise/path catalogues are read completely the same way. Path steps
are a separate keyset-read collection because an embedded resource can be
capped independently of its parent page. Checking a path step is likewise
an online server transition through `portal_path_step_write`, not a
device-computed replacement of the enrolment's progress array.

## Not built yet

- **Replication beyond Invest's first row tables.** The generic row
  outbox covers Invest's watchlist, recurring contributions and saved
  scenarios. Check-ups, goals, scan topics and alert rules are still
  online-only member rows until they are ported; verdict-producing
  operations remain online-only by design.
- **A check on physical hardware, and an observed iOS closed task.** While a
  signed-in native app is open, the shared `dutiva_sync` triggers ask its
  coalesced sync when connectivity returns, when the app returns to the
  foreground, and every 15 minutes; HR has the same triggers in its own
  workspace. Library uses the same triggers for whichever of its own or
  Dutiva-hosted sync is configured, and a sync request made while one is
  already running follows it once rather than being dropped. The apps also
  sync on start, after a change, and on request. On Android and iOS the member may
  turn on "Sync while the app is closed" (You): Android's WorkManager or
  iOS's BGTaskScheduler starts a sync about once an hour when the system
  allows (iOS chooses the time), opening the same encrypted database with
  the key the app already made (it never makes one) and closing it again
  (`lib/background_sync.dart` or `lib/background_look.dart`, off by
  default). Invest's, Wellness's, HR's and Careers' closed workers completed
  live server reads on an Android 17 emulator, and HR also proved an
  offline-created task reaching the server. None has run on physical
  hardware. The iOS wiring has compiled for every app, but the system has
  not yet been observed starting a closed task, even in a simulator.
- **Watch sync through the paired phone** ([Wear OS](Wear-OS.md)).

Generic Invest row replication refuses invalid local or remote RFC 3339
stamps rather than falling back to string ordering. The pending outbox
is retained on such an error. Valid but skewed clocks still require a
server-authoritative versioning design and concurrency validation.
