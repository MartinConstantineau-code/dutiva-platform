# Sync: Invest

Investissement checks whether the saved Charter draft has changed before accepting another edit, rather than silently replacing a newer version. See [keeping information in sync](Sync.md).

## More technical details

## Contents

- [Invest Charter drafts](#invest-charter-drafts)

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
