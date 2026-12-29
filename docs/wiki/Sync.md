# Sync

## Overview

Synchronization lets a supported app send and receive changes between a device and that product’s server. The app can hold pending changes while offline and reconcile them later. The details below explain how it handles conflicting or rejected changes and what is not built yet; not every product or kind of data uses the same path.

[Understanding Dutiva](../README.md) · [Detailed reference index](Home.md)

## More technical details

## Contents

- [Overview](#overview)
- [More technical details](#more-technical-details)
- [The model](#the-model)
- [A sync, step by step](#a-sync-step-by-step)
- [Member-owned row replication](#member-owned-row-replication)
- [Compare-write revision chaining](#compare-write-revision-chaining)
- [Cancelling a pending entry](#cancelling-a-pending-entry)
- [Rejected entries](#rejected-entries)
- [A project behind the client](#a-project-behind-the-client)
- [Sessions](#sessions)
- [The `Remote` trait and its error contract](#the-remote-trait-and-its-error-contract)
- [Over Supabase](#over-supabase)
- [Not built yet](#not-built-yet)
- [Background sync and suggestions](#background-sync-and-suggestions)

Back to [Home](Home.md). Offline-first sync between one device and one
product's Supabase project: `api.rs`, `ledger.rs`, `remote.rs` and
`supabase.rs` in `dutiva-core`.

Detailed split pages:

- [Sync-Sentinel](Sync-Sentinel.md)
- [Sync-Invest](Sync-Invest.md)
- [Sync-HR-Careers](Sync-HR-Careers.md)
- [Sync-Ops](Sync-Ops.md)
- [Sync-Press](Sync-Press.md)
- [Sync-Wellness](Sync-Wellness.md)

## The model

The following example is the existing Invest cash-ledger path, not the universal rule for private records, Archive or the target backend. [ADR-0045](../adr/0045-local-first-storage-backend.md#4-data-authority-is-explicit) distinguishes who can change content, order competing changes and decide shared or external outcomes. A server that merely carries or stores encrypted private data does not thereby own its content. Product-specific sync pages and the [replication contract](../specs/generic-replication.md) describe their own authority and offline scope.

- **Recording a cash intent never waits for the network.** `record_cash` writes an
  outbox row and returns. The entry shows at once as pending, with the
  projected balance beside the synced one.
- **The server is authoritative for the hosted Invest ledger and its shared verdicts.** A sync sends the queues, then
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
   replaced in one transaction ([Core](Core-Invest.md#the-portfolio)). Accounts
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
([Memories](Sync-Wellness.md#memories)): its absence never fails the sync.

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

## Background sync and suggestions

HR, Careers, Press, Ops and Sentinel share the background assistant pattern.
“Sync while the app is closed” schedules a look about once an hour on Android
and through BGTaskScheduler on iOS, which chooses when it runs. The look
syncs first. “Tell me when a suggestion waits” enables a quiet notification
that never contains the suggestion itself (`lib/background_look.dart`,
`dutiva_notice`; [ADR-0047](../adr/0047-ai-speech-autonomy.md)). The settings
are off by default. The [current sync gaps](#not-built-yet) distinguish
emulator evidence from real hardware and iOS wiring. Product-specific
signed-in evidence remains in each [product page](../README.md#our-products).
