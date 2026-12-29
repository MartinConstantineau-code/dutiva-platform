# Sync: Wellness

Santé has different synchronization rules for memories, check-ins, journals and other personal records. Privacy choices matter for which information can leave the device. See [keeping information in sync](Sync.md).

## More technical details

## Contents

- [Memories](#memories)
- [Journey privacy](#journey-privacy)
- [Check-ins](#check-ins)
- [The field guide and the day's mode](#the-field-guide-and-the-days-mode)
- [Habits, the journal and Your record](#habits-the-journal-and-your-record)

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
([Core](Core-Wellness.md#check-ins)): `portal_checkins` is live on Wellness's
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
([Core](Core-Wellness.md#the-field-guide)).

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
([Core](Core-Wellness.md#habits-and-your-days),
[Core](Core-Wellness.md#the-journal-the-letter-and-your-record)):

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
([Core](Core-Wellness.md#mira), [Practices](Core-Wellness.md#practices),
[The community](Core-Wellness.md#the-community)). Being online-only does not make a
single capped answer complete: path-enrolment history is read in keyset
pages ordered by newest start and enrolment id until an empty page, and
the exercise/path catalogues are read completely the same way. Path steps
are a separate keyset-read collection because an embedded resource can be
capped independently of its parent page. Checking a path step is likewise
an online server transition through `portal_path_step_write`, not a
device-computed replacement of the enrolment's progress array.
