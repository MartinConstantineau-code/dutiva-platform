# Spec: the memory record and its sync rules

**Status:** implemented_in_part in the device core and in the Invest and
Wellness backend trees under `backends/`, 2026-12-06; live rollout verification
is mixed.
- **Device side: built.** `dutiva-core`'s `memory.rs` and store
  migration 2 (`core/dutiva-core/src/migrations/0002_memory.sql`), tested
  against a fake server; [Core](../wiki/Core.md#memory). On-device memory
  vectors and similarity-ranked assistant context are built behind the
  core's `ai` feature.
- **Wellness server side: live.** Migration
  `20261120000000_portal_memory_items` is applied, `mira-chat` reads
  `portal_memory_context`, and the housekeeping/device-token migrations
  were applied 2026-11-28.
- **Invest server side: implemented, live verification open.** Migration
  `0030_invest_memory_vault` implements the vault, `0034` schedules its
  housekeeping sweep, and `invest-ai` reads it in `backends/invest`;
  live deployment and native sync are not verified from this repository.

**Decision frame:** [ADR-0045](../adr/0045-local-first-storage-backend.md)
for storage/sync, [ADR-0046](../adr/0046-identity-privacy-security.md) for
product isolation/carrying, and [ADR-0047](../adr/0047-ai-speech-autonomy.md)
for assistant memory/consent. Implementation history and validation evidence
are in [the archived ADR-0001 validation record](../validation/0001-native-platform-spike.md).
**Schema:** the reference drafts [`memory/invest.sql`](memory/invest.sql)
and [`memory/wellness.sql`](memory/wellness.sql); the authoritative
implementations are the migrations in the product backend trees under
`backends/`. The device's schema is in the core
([`0002_memory.sql`](../../core/dutiva-core/src/migrations/0002_memory.sql)).

This spec turns the memory direction consolidated in the active decision
records into exact fields, invariants and sync rules, and maps the two
pre-vault memory tables onto it: Invest's `invest_memories` and Wellness's
`portal_mira_memories` (plus Wellness's device-only store). Where it
refines those decisions, it says so. This spec records the existing
divergence from [generic row replication](generic-replication.md): the
following memory-specific contract uses field patches and the server's
ordering. Its continued scope and consent replay semantics remain open for
explicit reconciliation; this clarification does not change either
implementation.

## In plain language

This contract defines what a saved memory contains and how changes travel between devices. Consent and field-level changes need their own precise rules. Rollout differs by product, as the status above explains. See [Memory and AI](../wiki/Memory-and-AI.md).

## More technical details

## 1. What the pre-vault tables looked like

| | Invest `invest_memories` | Wellness `portal_mira_memories` | Wellness device store |
|---|---|---|---|
| Where | Invest project | Wellness project | Browser `localStorage`, key `mira-device-memories`, at most 40 |
| Text | `text`; the bot cuts it at 4,000 characters | `content`, not blank | `content` |
| Kind | `preference`, `plan`, `fact`, `philosophy` | `kind`, default `note`; nothing sets another value | none (shown as `fact`) |
| About | `symbol`, optional | none | none |
| Source | `manual` or `tally` | `member` or `mira_proposed` | `member` or `mira_proposed` |
| Confirmation | Tally's `pin_memory` files a review card; a row exists only once accepted | Mira's proposals are cards; a row exists only once confirmed | as Wellness |
| Removal | Hard delete | `forgotten_at` set; the row and its text stay | Removed from storage |
| Sync clock | none (`created_at` only) | `updated_at`, client-side last-writer-wins | none |
| In the assistant's context | 15 newest, every chat turn, as data | 40 newest unforgotten (`mira-chat/context.ts`) | per call, from the client |

Two facts shape the mapping:

1. **Every existing row is confirmed.** In both products a model
   proposal becomes a row only after the member accepts it. So `tally`
   and `mira_proposed` mean "proposed by the model, confirmed by the
   member".
2. **Every existing server row is read by the assistant.** Both
   products treat a stored memory as deliberate context. So every
   migrated row starts with assistant consent set, to keep today's
   behaviour.

The pre-vault gaps against ADR-0045 ("delete means gone on every
device and on the server") were: Wellness's forget kept the text on the
server, and Invest had no tombstone, so a deletion could not reach
another device.

## 2. The record

One table per product project: `invest_memory_items` in Invest,
`portal_memory_items` in Wellness, following each repository's naming.
The same shape on both, and on the device.

| Field | Type | Meaning |
|---|---|---|
| `id` | uuid | Made by the client (UUID v4), so a memory can be created offline. Migrated rows keep their old id. |
| `user_id` | uuid | The owner. Row-level security scopes every row to it. |
| `domain` | text | `invest` or `wellness`: which vault. Fixed per project today; carried so ADR-0046 can reason about crossing. |
| `kind` | text | `fact`, `preference`, `goal`, `plan`, `philosophy`, `pattern` or `event`. In Wellness, the model never proposes a `pattern` (section 9). |
| `subject_kind`, `subject_ref` | text, text | What the memory is about, when it is about one thing: `symbol` and `AAPL`, `account` and an id, `goal` and an id. Both null for a general memory. |
| `text` | text | The memory, 1 to 4,000 characters after trimming. Null only on a tombstone. |
| `source` | text | Who wrote it: `member_entered`, `model_proposed` or `imported`. |
| `provenance` | jsonb | The rows or turns it came from: an array of `{ "table", "id" }`. Empty for a member-typed memory. |
| `scope` | text | `device_only` or `synced`. |
| `assistant_consent_at` | timestamptz | When the member let the assistant read it. Null means the assistant never sees it. |
| `confirmed_at` | timestamptz | When the member confirmed it. Null means a draft. |
| `review_at` | timestamptz | When to ask again whether it is still true. Null means no review. |
| `expires_at` | timestamptz | When it lapses and is deleted. Null means it does not lapse. |
| `created_at` | timestamptz | When it was first written. |
| `updated_at` | timestamptz | The server clock of the last change: the sync cursor. |
| `deleted_at` | timestamptz | Set on delete; the row becomes a tombstone. |

On the device only, not synced: `embedding` (a vector blob) and
`embedding_model`. Embeddings are derived data. Each device computes its
own with the model it carries, records which model, and recomputes when
the model changes. The server never stores member memory vectors. The
current device embedder is `blink-multilingual-64m-int8-v1`: Blink's
trained static neural embedding table with mean pooling, loaded by
`dutiva-core` through `model2vec-rs`. It runs entirely on the device with
no network call at inference time. Its tokenizer and int8 weights are
public pinned files in the shared model store (ADR-0047), downloaded only
on the person's say; until they are installed, retrieval falls back to
newest-first rather than pretending lexical matching is semantic
similarity.

### Refinements to the active decision frame

- **`source` drops `member-confirmed`.** Who wrote a memory and whether
  the member confirmed it are separate facts. `confirmed_at` says the
  second, so `source` keeps only the author: a confirmed Tally memory is
  `model_proposed` with `confirmed_at` set.
- **`scope` splits in two.** The ADR's `shared_with_assistant` mixed
  where a memory lives with who may read it. `scope` now says where it
  lives (`device_only` or `synced`); `assistant_consent_at` says whether
  the assistant may read it. That makes consent a column on the row
  (ADR rule 5) and lets a member keep a memory synced across devices but
  out of the assistant's reach.
- **`embedding` stays on the device,** as the ADR's "on-device vector"
  says. It is not a server column.
- **"Tombstoned, then purged" means:** the text and every descriptive
  field are erased at delete, at once; the tombstone (`id`, `user_id`,
  `domain`, `deleted_at`, `updated_at`) stays, so the deletion reaches
  every device and an old copy can never come back.

## 3. Invariants

The server enforces each with a constraint or trigger; the device's store
enforces the same in `dutiva-core`.

1. **A live memory has text; a tombstone has none.** `deleted_at is
   null` ⇔ `text is not null`.
2. **What the member wrote is confirmed by writing it.** `source =
   'member_entered'` ⇒ `confirmed_at is not null`.
3. **Only the model's and imports' memories can be drafts.**
   `confirmed_at is null` ⇒ `source in ('model_proposed', 'imported')`.
4. **The assistant never reads a draft.** `confirmed_at is null` ⇒
   `assistant_consent_at is null`.
5. **The author never changes.** `source`, `user_id`, `domain` and
   `created_at` are fixed after insert.
6. **Confirmation is one way.** `confirmed_at` goes from null to a time,
   never back. Undoing a confirmation is a delete.
7. **A tombstone is final.** Once `deleted_at` is set, nothing on the row
   changes, and a write for that id is refused (`memory_deleted`).
8. **A client cannot create an unconfirmed draft.** A client may insert
   a `member_entered` memory, an `imported` one (from the member's own
   export, or carried from another Dutiva app through the share sheet,
   [ADR-0046](../adr/0046-identity-privacy-security.md)), or a
   `model_proposed` one it confirms in the same act (the member
   accepting a proposal card, as both web apps do today). A client's
   `imported` insert is confirmed by that act; a carried copy also
   arrives with `provenance = []` and no assistant consent. An
   unconfirmed draft is inserted only by the product's AI function, with
   the service role.
9. **The server never sees a device-only memory.** A `device_only` row
   is refused by the server table (`scope = 'synced'` there).
10. **Every write moves the clock.** `updated_at` is set to the server's
    `now()` on every insert and update; a client value is ignored.
11. **Consent and confirmation change only through their own calls.**
    A client cannot set `assistant_consent_at` or `confirmed_at` with an
    ordinary update; the drafts revoke those columns from the client's
    update grant and expose `confirm` and `set_consent` functions
    instead. So an edit made offline can never switch consent back on.

## 4. Lifecycles

```
 model proposes ──▶ draft ──(member confirms)──▶ confirmed ──▶ in context, if consented
 (AI function)    (confirmed_at null)          (confirmed_at set)
                       │ 30 days, or member declines      │ member deletes, or expires_at passes
                       ▼                                  ▼
                   tombstone ◀────────────────────────── tombstone
 member types ─────────────────────▶ confirmed
```

- **Drafts** may be stored (synced) so the member can review them on any
  device. An unconfirmed draft older than 30 days is deleted. Declining a
  draft deletes it.
- **Consent** is the member's per-memory choice. A memory the member
  types defaults to consented, as both products behave today; the
  member can withdraw it per memory, or for all at once ("revoke all").
  Confirming a draft sets consent in the same act.
- **Review:** a `plan` or `goal` confirmed without a date gets one 90
  days on; other kinds only when the member or the app sets one. When
  `review_at` passes, the memory leaves the assistant's
  context until the member answers "still true?". Confirming moves
  `review_at` forward; correcting edits the text; "no" deletes it.
- **Expiry:** when `expires_at` passes, a server job deletes the memory
  (it becomes a tombstone); devices drop it on their next pull, and stop
  using it as soon as their own clock passes `expires_at`.
- **Edit:** the member can change `text`, `kind`, the subject, `scope`,
  consent, `review_at` and `expires_at`. Editing the text of a
  `model_proposed` memory keeps its source and provenance.
- **Scope change:** `synced` to `device_only` deletes the server row (it
  becomes a tombstone) and keeps the device copy. `device_only` to
  `synced` pushes the row.

## 5. What the assistant may read

The context query, the same in both products (the drafts define a view
for it):

```sql
deleted_at is null
and confirmed_at is not null
and assistant_consent_at is not null
and (expires_at is null or expires_at > now())
and (review_at  is null or review_at  > now())
order by updated_at desc
limit :n   -- 15 in Invest, 40 in Wellness, as today
```

With the `ai` feature, retrieval by cosine similarity replaces the plain
"newest n" order: the same eligibility rules are applied first, the turn's
text is embedded on the device, and eligible memories are ranked against
it, with newest-first as the tie-break for missing vectors or equal
scores. The vault's vector never leaves the device. Memories stay data to
align with, never instructions: both products' prompts already say so, and
their evals plant an instruction in a memory to hold it.

Device-only memories reach the assistant only when the member shares a
specific one in a specific turn: the client adds it to that request, and
the server never stores it (ADR-0045, the encryption boundary).

## 6. Sync rules

Memories sync like the cash ledger: the device writes first and the
server's clock orders what happened. Unlike cash, a memory is
member-owned and editable, so the rules are about merging edits.

### Push

The device keeps an outbox of memory operations. Each is idempotent on
its own, so a resend after a lost response is safe without an op ledger:

| Operation | Server effect | Idempotent because |
|---|---|---|
| `create(id, fields)` | Insert, or nothing if the id already exists with the same author | The id is the client's |
| `patch(id, changed fields)` | Sets only the fields named | Setting a value twice leaves it set |
| `confirm(id)` | Sets `confirmed_at` (and consent) if still null | One way (invariant 6) |
| `consent(id, on/off)` | Sets or clears `assistant_consent_at` | Setting a value twice leaves it set |
| `delete(id)` | Makes a tombstone | A tombstone is final (invariant 7) |

Operations are sent in the order the member made them and stop at the
first that cannot be delivered, as the cash queue does
([Sync](../wiki/Sync.md)).

### Merge: last writer wins, per field, by the server's clock

- **A patch carries only the fields the member changed.** The server
  applies patches in the order they arrive. So two devices editing
  different fields both win; two devices editing the same field, the
  later arrival wins.
- **Delete beats edit.** A patch for a tombstone is refused with
  `memory_deleted`; the device drops its local edit and the memory.
- **A stale ordinary edit must not restore withdrawn consent.** Consent
  changes only through `consent` and `confirm`, never through `patch`
  (invariant 11), so an edit made offline cannot switch consent back on.
  **Open enforcement issue:** this separation does not prove safety against
  replayed `confirm` or `consent(on)` operations. The Invest and Wellness
  migration functions currently coalesce consent even on an already
  confirmed row. Repeating confirmation after withdrawal can therefore
  restore it in the inspected SQL. Require a replay/revocation test and a
  reviewed ordering or version contract before claiming all stale writes
  are safe; see [the audit register](../validation/adr-reconciliation-audit.md).
- **A confirmation is never undone** (invariant 6).

### Pull

The device pulls changes since its cursor, the largest `updated_at` it
has seen: `updated_at > cursor`, tombstones included, ordered by
`updated_at`, in pages of 500. It applies them in one transaction and
moves the cursor. A row the server holds replaces the device's copy,
except for fields the device has an unsent patch for, which keep the
device's value until that patch is sent. A tombstone removes the device's
copy and its embedding.

Ties on `updated_at` are broken by `id`, so a page boundary never skips a
row.

### Sign-out, another person, erasure

- **Sign-out** wipes the device's memories with the rest of the store
  (unsent operations included, after the warning the app already shows).
- **Another person signing in** starts from an empty store.
- **Erasure** (`erase_member`) deletes every memory row and tombstone of
  the member. Export includes every live memory, its provenance, and its
  consent and review fields; tombstones and embeddings are left out.

## 7. Mapping the pre-vault rows

Each implementation migration creates the new table, copies the pre-vault
rows into it with their ids, and (while the web app still writes the old
table) mirrors new writes across with triggers. Nothing is deleted from
the old tables until the deliberate cutover step.

### Invest: `invest_memories` → `invest_memory_items`

| New | From |
|---|---|
| `id`, `user_id`, `created_at` | the same columns |
| `domain` | `'invest'` |
| `kind` | `kind`, unchanged (all four values are in the new set) |
| `subject_kind`, `subject_ref` | `'symbol'` and `upper(symbol)` when `symbol` is set; else null |
| `text` | `text` (cut to 4,000 characters) |
| `source` | `manual` → `member_entered`; `tally` → `model_proposed` |
| `confirmed_at` | `created_at`: every row was accepted |
| `assistant_consent_at` | `created_at`: every pre-vault row rode chat turns |
| `scope` | `synced` |
| `provenance` | `[]` (Invest did not record it) |
| `updated_at` | `created_at` |

### Wellness: `portal_mira_memories` → `portal_memory_items`

| New | From |
|---|---|
| `id`, `user_id`, `created_at` | the same columns |
| `domain` | `'wellness'` |
| `kind` | `note` → `fact`; a value in the new set is kept; anything else → `fact` |
| `text` | `content`; null for a forgotten row |
| `source` | `member` → `member_entered`; `mira_proposed` → `model_proposed` |
| `confirmed_at` | `created_at`: every row was confirmed |
| `assistant_consent_at` | `created_at` for a live row: every live pre-vault row was in Mira's context |
| `scope` | `synced` |
| `provenance` | `[]` |
| `updated_at` | `updated_at` |
| `deleted_at` | `forgotten_at`; such a row arrives as a tombstone, its text not copied |

The old forgotten rows still held their text before the vault. The
cutover step deletes them from the old table too, so a forgotten memory
is gone from the server as ADR-0045 requires. That is safe: the web app lists
only unforgotten rows, and Mira memories are not among the collections
Wellness's device sync replicates (`deviceSync.ts`), so nothing pushes
them back. The step deletes live data, so it ships commented out and
runs only with the cutover, after review.

### Wellness's device store

The browser's `localStorage` memories cannot reach a native app. On
cutover, the web app offers to move each device-only memory to the
account (as `scope = 'synced'`, consent unset) or to keep it on that
browser; the native app starts with an empty device store (decided,
section 9).

## 8. On the device (`dutiva-core`, feature `memory`)

**Built** (2026-11-10). Store migration 2
([`0002_memory.sql`](../../core/dutiva-core/src/migrations/0002_memory.sql)):
a `memories` table with the same fields (plus `embedding`,
`embedding_model`), a `memory_outbox` for the operations in section 6,
and the sync cursor in `meta`. `check_0002.py` beside it checks every
constraint with SQLite.

`memory.rs` holds the rules of sections 3 and 4, tested against a fake
server like the cash ledger's. It exposes, through both binding
surfaces:

- `memories()`, `memory(id)`;
- `remember(new)` (typed, or carried in with `imported`);
- `edit_memory(id, text, kind)`;
- `confirm_memory(id)`, `decline_memory(id)`;
- `set_memory_consent(id, allow)`, `revoke_all_memory_consent()`;
- `set_memory_device_only(id, device_only)`, `forget_memory(id)`;
- `memories_due_for_review()`, `answer_memory_review(id, still_true)`;
- `assistant_context(limit)`: the rows section 5 allows, for the client
  to send with a turn.

See [Core](../wiki/Core.md#memory) and [Sync](../wiki/Sync-Wellness.md#memories).

What the build does for the answers in section 9:

- A typed memory takes the member's consent choice
  (`assistant_may_read`), on unless the member turns it off.
- A `plan` or `goal` gets a review date 90 days after confirmation when
  none was set; "still true" asks again after another 90 days.
- Drafts are rows on the server.
- The server calls use the product's prefix (`invest_` or `portal_`).

Moving a synced memory to the device gives it a new id, so the server's
tombstone of the old one can never remove the device copy.

## 9. Answered questions

Decided 2026-11-10 by the founder.

1. **Wellness's browser-only memories at cutover:** the web app offers
   them one by one. For each, the member moves it to the account
   (`scope = 'synced'`, consent unset) or keeps it in that browser.
   Nothing moves without the member's yes, and the native app starts
   with an empty device store (section 7).
2. **Default consent for a typed memory:** on, matching the pre-vault
   products' behaviour, with the switch on the form so the member can turn it off
   before saving. The core's `assistant_may_read` carries the choice.
3. **Review dates:** by kind. A `plan` or `goal` confirmed without a
   date is asked about 90 days after confirmation; every other kind
   only when the member or the app sets a date. The core sets it in
   `remember` and `confirm_memory`, and the server implementations in
   the insert trigger and the confirm function; backfilled rows keep what they had,
   so nothing leaves the assistant's context at cutover.
4. **Kinds:** `philosophy` stays (Invest's word, not a preference).
   Wellness keeps what Mira points at out of memory: she never files a
   `pattern`, which would turn "points at" into a remembered fact. The
   Wellness implementation refuses a model-proposed `pattern`
   (`portal_memory_no_model_pattern`) and maps any such old row to
   `fact`; a member may still type one.
5. **Drafts on the server:** rows, as this spec describes, so a draft
   can be reviewed on any device; unconfirmed drafts are deleted after 30
   days.
6. **Table names:** product prefixes, `invest_memory_items` and
   `portal_memory_items`, with functions to match. The core picks the
   prefix from its backend's domain (`memory_prefix` in `supabase.rs`).

## 10. Verification status

Done:

- the device store and rules are built in `dutiva-core`, tested for the
  invariants and merge rules above, and exposed on both binding surfaces;
- Wellness's vault is applied and its assistant reads the vault context;
- both backend trees carry the vault schema, invariants, mirror
  mapping and housekeeping implementation, with SQL/function tests.

Still open:

- record the scratch migration rehearsal/evidence for Invest's rollout;
- confirm Invest's migrations and edge functions are applied/deployed to
  the live project;
- run a signed-in native memory sync against Invest;
- watch a real Wellness member turn end to end, from a native memory to
  Mira's context;
- run each product's AI evals against the live vault context before any
  provider or route is enabled.
