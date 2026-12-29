# Backend: Press

Communication has server functions for assistant actions, account and organization closure, and newsroom files. Only eligible visible newsroom files are public; the underlying storage remains private. See [Communication](Press-App.md).

## More technical details

## Contents

- [Press's edge functions and files](#presss-edge-functions-and-files)

## Press's edge functions and files

`press-ai` is the member action surface (Paige, exports, account
erasure, organization close, and press-kit file upload); `press-desk`
is the secret-called sweep and closing purge. `press-file` is public by
design (`verify_jwt = false` in `backends/press/supabase/config.toml`):
it answers only GET/HEAD for a random `<org>/<asset>/<object>` storage
key whose `press_assets` row is currently visible in an open
organization's newsroom. The `press-assets` bucket stays private;
`press-ai` byte-checks PNG, JPEG, WebP or PDF content before storing it,
and a key is tied to its exact organization and asset by database trigger.
A closing organization leaves the public newsroom at once; newsroom pages
and files are `no-store` so a shared cache cannot keep them visible after
that. The purge after 30 days removes its rows and exact stored files.
The closing lifecycle columns are not direct table writes: only the close,
cancel and account-deletion functions may change them.

Press account erasure is the serialized `press_erase_account` RPC, added in
migration `0015_atomic_account_erasure.sql` (with its 0016 operation receipt).
Ownership admission, closing or refusal, member-row removal, invitation removal, usage/telemetry
unkeying and the auth-user delete commit in one database transaction. The
function locks the mutable personal tables, rejects any future public
`user_id` table it does not know how to erase, and verifies every expected
personal row is absent before it returns success. Organization-authored
rows remain organization records with their person keys nulled.

Because storage cannot join that transaction, `press_erase_account` captures
the exact legacy attachment keys after its locks and commits them in the
minimal service-role `press_erasure_cleanups` receipt. `press-ai` removes
the currently mapped objects before the transaction and the exact complete
set after it. A post-commit storage failure returns `delete_incomplete`
with `accountDeleted: true`, never success; `press-desk` retries the
receipts before each sweep and deletes a receipt only after every exact key
is removed. Migration `0017_chat_attachment_key_guard.sql` closes the old
member-write surface and confines every future server-written key to its
organization/user/attachment path; pre-existing legacy arbitrary keys are
not rewritten or dropped, so their exact-key cleanup remains necessary.
Current Paige attachment bytes are still never persisted; this cleanup
covers the legacy rows/files that did persist.

Every model completion is claimed before its provider call and
finalized after it, including chat's search and repair rounds. Paige
attachment bytes are used for their turn and never persisted; a message
may be attachments alone, kept as its manifest only, and a file-backed
turn therefore cannot be regenerated (`attachments_not_kept`) rather
than silently losing the file's context. History pages keyset over
`(created_at, id)`, since two turns can share a timestamp. The
organization's daily token ceiling is operations-only; a member cannot
raise their own organization's cost cap through PostgREST.
