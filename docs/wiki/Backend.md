# Backend

## Contents

- [Where the backend lives](#where-the-backend-lives)
- [Library's local hosted ciphertext path](#librarys-local-hosted-ciphertext-path)
- [Outbound redirect boundary](#outbound-redirect-boundary)
- [Organization assistant upstreams](#organization-assistant-upstreams)
- [Ops Helm execution recovery](#ops-helm-execution-recovery)
- [HR Advisor execution recovery](#hr-advisor-execution-recovery)
- [HR signing-invite recovery](#hr-signing-invite-recovery)
- [Press's edge functions and files](#presss-edge-functions-and-files)
- [Ops personal erasure](#ops-personal-erasure)
- [Sentinel managed dispatch and execution recheck](#sentinel-managed-dispatch-and-execution-recheck)
- [Sentinel enrollment-status polling](#sentinel-enrollment-status-polling)
- [Sentinel personal erasure](#sentinel-personal-erasure)
- [Lost-response erasure operation receipts](#lost-response-erasure-operation-receipts)
- [Native handling of incomplete erasure](#native-handling-of-incomplete-erasure)
- [Invest internal-tier confirmed identity](#invest-internal-tier-confirmed-identity)
- [Invest's edge functions](#invests-edge-functions)
- [Invest's exact decimal arithmetic](#invests-exact-decimal-arithmetic)
- [What the core calls (Invest)](#what-the-core-calls-invest)
- [Invest personal erasure](#invest-personal-erasure)
- [Wellness's edge functions](#wellnesss-edge-functions)
- [Wellness personal erasure](#wellness-personal-erasure)
- [HR/Careers personal erasure](#hrcareers-personal-erasure)
- [HR/Careers candidate-agent contract and spend rail](#hrcareers-candidate-agent-contract-and-spend-rail)
- [Wellness's social-feed contract](#wellnesss-social-feed-contract)
- [The contract the core relies on](#the-contract-the-core-relies-on)
- [Configuration](#configuration)
- [Status](#status)
- [Planned](#planned)

Back to [Home](Home.md). Each product keeps its own Supabase project:
Postgres with row-level security, GoTrue for sign-in, and Deno edge
functions. There is no backend rebuild or merged database. Since the
verified production cutover recorded in
[`backend-cutover-verification.md`](../validation/backend-cutover-verification.md),
product-owned backend source lives in this repository under `backends/`:
a schema, policy or function change is made here, validated locally or in
CI, then deployed to only that product's project. The legacy product
repositories still hold their public React sites/fact sheets and source
history; they are no longer the backend source of truth.

## Where the backend lives

| Product | Backend source | Supabase project | Owns |
|---|---|---|---|
| HR and Careers | `backends/hr` | `khtwpxnvziiyplaflwru` | the recorded shared HR/Careers project, migrations, RLS and edge functions |
| Invest | `backends/invest` | `agzqfnalvgzlyhclwllm` | migrations, RLS, `invest-bot`, `invest-ai` and `invest-sweep-health` |
| Wellness | `backends/wellness` | `oxvlggxlovwcdrzfgmcm` | migrations, RLS, `mira-chat` and portal functions |
| Press | `backends/press` | `eaiznmniqpqajmxjipnm` | migrations, RLS and edge functions |
| Ops | `backends/ops` | `gihgqwxcrpvnlabnhfdx` | migrations, RLS and edge functions |
| Sentinel | `backends/sentinel` | `jtvclevrecfdfsszodyl` | migrations, RLS and edge functions |
| Library | `backends/library` | none | local schema/RLS plus undeployed `library-storage`/`library-sync`/`library-sweep` source only; no project, bucket or hosted deployment yet (ADR-0028) |

`tool/backend_deploy.sh` inventories and deploys product-scoped edge
functions through Supabase's server-side bundler. It deliberately never
prunes functions or pushes schema migrations; production migration pushes
are a separate reviewed operation, with HR's duplicate-prefix archaeology
handled by `tool/backend_hr_migration_workdir.sh`.

`tool/check_backend_project_isolation.py` keeps the project boundary
executable in production backend inputs. Migrations, schema snapshots and
edge-function source must not hard-code another product's concrete Supabase
project URL, and must not introduce `postgres_fdw`, `dblink`, foreign tables
or servers, or custom replication publications/subscriptions. Library has no
approved project ref yet, so no concrete Supabase project URL is allowed in
its backend inputs until that separate provisioning decision is made.
`tool/backend_project_isolation_test.py` mutation-proves the scanner.

Each product `supabase/config.toml` is deployment input, not reference
commentary: a public endpoint, cron worker authenticated by its own secret,
provider webhook, or member endpoint that must accept a durable erasure
receipt after JWT expiry explicitly pins `verify_jwt = false`. The in-handler
public/secret/member authentication remains the real boundary; member-facing
functions without that requirement stay on the gateway JWT path.
`tool/backend_edge_config_test.py` and `tool/sentinel_config_test.py` guard
the reviewed inventory. Source configuration is not evidence that production
has been redeployed.

Migration files do not open, commit, roll back or savepoint their own outer
transaction: the migration runner owns that boundary, and an embedded `COMMIT`
would make a runner failure look applied while leaving partial schema or data
changes. Every product backend ledger (Press, Ops, HR, Invest, Wellness, Sentinel
and Library) is covered by migration-contract regressions.

Disposable SQL validation uses a local PostgreSQL 18 or newer cluster when one
is installed. Older local PostgreSQL cannot replay the current migration
syntax, so `tool/backend_checks_local.sh` instead starts a loopback-only
`postgres:18` Docker container and removes it at exit. The official image
first starts a socket-only temporary initialization server, stops it, and then
starts the durable TCP server, so an in-container readiness probe is not
evidence that the host/client TCP path is usable. Every Docker-backed SQL or
live harness therefore uses shared `tool/wait_postgres.sh` against the exact
client host and port. The helper requires a real `select 1` SQL read to remain
successful for at least two seconds before migrations are applied;
`pg_isready` alone is not readiness evidence. GitLab's disposable PostgreSQL
service jobs use the same rule. Both database paths use a fresh synthetic
database; neither touches a real project.
`tool/backend_checks_local.sh wellness-postgrest` additionally replays
Wellness's migration chain in disposable PostgreSQL behind real PostgREST,
then races authenticated journal/record operations over HTTP to prove the
member-row exact-retry, altered-operation `key_conflict` and
delete/tombstone barriers at the transport a client uses.
`tool/backend_checks_local.sh invest-postgrest` does the same for Invest's
server-ordered member-row admission and legacy direct-write compatibility,
including exact retry, altered-operation `key_conflict`, never-present
delete/upsert ordering, late tombstone no-ops, uppercase UUID keys and the
legacy merge/delete race. It also drives the real public Invest facade through
a Supabase-shaped loopback gateway for a watchlist upsert/delete round trip,
including a committed response dropped before the caller so the durable
operation's exact retry is exercised. Only the public path/auth shape and
unrelated empty assistant read are fixture-shaped, while row transport, JWT
authorization, RLS, receipts and triggers run in real PostgREST/PostgreSQL. They are still loopback-only
synthetic evidence, not a Supabase project or deployment proof.
The contract also rejects statements that cannot run inside the runner's
transaction, such as concurrent indexes, `VACUUM` and database-level role or
system operations. These static deployment-auth and migration contracts run in
`tool/gates.sh` and in the untagged `backend-static-contracts` branch and
merge-request job; `tool/ci_static_contracts_test.py` pins that executable
coverage. Product SQL, Deno and Vitest validation use the same
`tool/gates_backend.sh <product>` entrypoint locally and in CI, so one
backend can be checked without paying for the others. A configured job is
not pipeline evidence: shared-runner quota, temporary project-runner
validation and the optional local full-gates runner remain separate
release-readiness evidence concerns.

Each product's people live only in its own project. There is no shared
account, and nothing queries, replicates or keys across projects
([ADR-0002](../adr/0002-identity-and-cross-domain-memory.md), accepted).

## Library's local hosted ciphertext path

Library's hosted `synced` backend is local source only. `library-sync`
registers ciphertext-labelled device ids exactly once, renames or revokes
those registrations through exact-retry device operations, stores wrapped
recovery-code envelopes once per `opId`, admits sealed item/collection writes
once per `opId`, exposes a server-revision feed, exports ciphertext rows plus
ciphertext-only account metadata, and requires an active registered `deviceId`
for those member actions. Revocation stops that current registration's active
access and remains visible in inventory/export, but it does not erase local
files, revoke the Supabase Auth session or change the shared library key; it is
not key-compromise remediation. A revoked id can never be registered again. The
core reconciles authoritative inventory after an active-device rejection,
retires only that local registration triplet, and lets the member finish setup
as a fresh client-generated replacement id under the unchanged key. Registration
treats authenticated revoked inventory before or after its network write as a
replacement boundary, never as evidence that the revoked id recovered; that is
continuity, not key rotation. `library-storage` requires the
same device identity before opening resumable chunk manifests, signing
per-chunk PUT/GET/DELETE object operations, exporting bounded chunk-object
pages, verifying landed sizes or committing deletion. Account erasure is the
one exception: with a verified member session it needs no device identity,
because the leave path must remain available when that device is missing,
revoked, incompatible or unable to open the library key. Neither endpoint receives
plaintext titles, file names, notes, search text, thumbnails, unwrapped
library keys, recovery codes or pairing keys. Registration is
inventory/enforcement, not the ADR-0028 invitation/check-code key transfer.
The committed Auth template sends one bilingual copied sign-in code rather
than a browser-only magic link, so the same activation path works in the web
app and future native shells; the compiled client verifies that code through
Supabase Auth before registration.

Before `library-storage` signs a chunk PUT, `shelf_mark_chunk_sign` records
database-side issuance evidence under the per-user lifecycle lock. The signed
URL is still non-revocable for up to 900 seconds, so deletion rows derived from
that chunk carry a `not_before` boundary 16 minutes after the latest recorded
signing (the extra minute is clock/transport skew margin). This applies to
ordinary chunk deletion, expired-upload cleanup and erasure; deletion workers
cannot claim a row early. Without that boundary, an in-flight PUT could recreate
an orphaned ciphertext object after it was deleted.

Hosted item object cleanup is exact per item rather than inferred from the
user-wide outbox. Replacement admission captures, in the same transaction that
installs the new item record, exactly which prior opaque chunk references are
not carried into the replacement. Tombstone preparation likewise captures a
tombstoned item's mutable references before deleting them. Both paths write
service-only `shelf_item_object_cleanup`; a live item's preparation uses only
pre-captured replacement rows and never captures its current content. Cleanup
rows stay pending behind a live item reference or a still-useful upload, object
DELETE completion marks the matching rows complete, and `delete_item_chunks`
returns the exact `itemRemaining` count beside its batch/backlog counts. A
confirmed DELETE can retire references belonging only to tombstoned items;
live references still block ledger deletion. Completed capture rows are history
rather than permanent suppression: when the item returns with the same
plaintext chunk and is tombstoned again, capture reopens, and a stale exact
retry of the prior finish cannot complete that new evidence just because
deterministic object-key reuse makes the key match. The core's serialized
metadata pass retries replacement/tombstone cleanup until that per-item count
reaches zero, then records local `object_cleanup_done` evidence. First item
admission cannot replace server-side references and starts complete; updates
and tombstones can. Tombstone completion also drops the consumed upload session
so a later return to synced storage must open a fresh manifest instead of
reusing one whose objects may be gone. Live-item completion keeps that upload
evidence because it still proves possession of the current objects. Before
calling the mutation-shaped cleanup endpoint for live rows pulled from another
device, the client reads bounded batched `cleanup_status` evidence (at most 200
items); an ordinary first admission with zero pending rows is marked complete
without spending one object-cleanup call per item.

Library account-data erasure is exact-retry by operation id: the database first
queues the union of ledgered chunks and chunks expected by upload manifests in
the durable deletion outbox and atomically removes the member's product rows.
The union is required because a signed PUT may have landed while its completion
response was lost. `library-storage` confirms due object DELETEs and cancelled
rewrite-generation cleanup, then returns an honest `202`/`objects_pending`
result while rows remain; it finishes the minimal erasure receipt only when the
object outbox and rewrite cleanup rows are empty. At that point the finish RPC
deletes the Supabase Auth user and marks the minimal receipt finished in one
database transaction; injected failure leaves both sides unfinished for retry.
The random operation id is then the bearer retry credential after the session
is gone: it can only finish or acknowledge the globally unique receipt it
names, a different signed-in member is forbidden, and it widens to no other
storage action. The finished receipt still blocks same-identity
re-provisioning even though the Auth user is gone. The native client's
self-serve flow treats only pre-commit refusal or uncertain network effect as
forget-nothing: once the server commits or accepts erasure it wipes and
fresh-key rekeys the device vault, persists that fresh key through the
platform key store, and deletes the external sealed chunk files, reporting
server- or device-incomplete cleanup without telling the person to erase a
second time. Retention/purge of that minimal erasure receipt remains the
separate unresolved decision.

Hosted recompaction is a server-admitted object-generation protocol, not an
overwrite. `sign_rewrite` requires a smaller declared ciphertext size and a
live item reference, then signs a rewrite-specific
`owner/<user id>/chunks/<chunk id>/rewrite/<operation id>` PUT. `complete_rewrite`
HEAD-verifies exact landed size before the database atomically switches the
chunk ledger key/size and queues only the superseded object. The object outbox
is keyed by object key rather than chunk id because several superseded
generations can exist for one logical chunk; only the current generation may
carry ledger deletion. Ordinary uploads deduplicate an already-hosted chunk id
across compression generations instead of overwriting it. Item metadata
admission likewise treats the keyed chunk id, not one generation's sealed byte
length, as chunk identity; migration
`20261217110000_library_item_chunk_generations.sql` corrected that boundary
after the defect was reproduced. Its deletion refusal is also
generation-specific: migration `20261219010000_library_generation_deletion.sql`
aligned admission with the storage path so a superseded generation's pending
cleanup cannot block the live rewrite generation, while deletion of the current
generation still refuses as `chunk_deleting`. Different-sized
first uploads cannot race the canonical object across open upload manifests;
same-length concurrent first uploads may share it because the plaintext chunk id
and accounting length agree. Obsolete canonical duplicates left by an upload
that raced a rewrite are object-only cleanup, never logical chunk deletion.
First-upload admission also reserves quota before a signed PUT exists. Under the
per-member database lock, an unledgered chunk declared in any still-open upload
reserves its sealed bytes once per plaintext chunk id; declaration and the final
pre-signing RPC fail with `quota_exceeded` when ledgered bytes plus those
reservations exceed the fixed decimal 5 GB allowance. Already-ledgered chunks
reserve nothing because hosted deduplication adds no bytes. A completing chunk
moves exactly from reservation into ledgered usage, exact retry of an already
admitted declaration inserts nothing, and committed or aborted uploads no longer
reserve unfinished bytes. Expired uploads that still have state `open` remain a
conservative reservation until the lifecycle worker aborts them; that can delay
reuse, never permit excess synced storage. RLS also lets the member read their
own `shelf_accounts.allowance_bytes` and server-maintained `shelf_usage` row;
the core uses that read only for current quota presentation and never as upload
authorization. That usage row separately measures `metadata_bytes`: the exact
sealed item/collection record ciphertext currently stored, backfilled for
pre-existing rows and maintained by row insert/update/delete triggers. The
measurement is physical stored ciphertext, so retained tombstone rows count
until erasure removes them. It is reported in the member export and usage read
but is not added to `stored_bytes`, does not consume the fixed allowance, and
does not decide the open product policy question about metadata charging.
The core client writes a hosted rewrite operation id and exact replacement
ciphertext into its encrypted vault before first network use. It creates a
rewrite only after a clean admitted item gives the server a live reference,
serializes it with hosted object/metadata sync, exact-retries the same
sign/PUT/complete operation after uncertainty, rotates only after definitive
terminal server evidence, and blocks object-upload declarations for that chunk
while the rewrite is pending. The app's byte carrier writes the replacement
file before reporting it kept; a missing file can be repaired from the durable
vault row during that retry.

`library-sweep` is the local internal lifecycle worker, not a member endpoint.
It is secret-authenticated, prepares bounded expired-open-upload, expired
committed-but-unadmitted-upload and 30-day Recently-deleted work, protects
chunks still used by items or open/still-useful committed uploads, refuses to
let new upload batches depend on chunks already entering deletion, drains
leased deletion rows through signed DELETEs, deletes drained cancelled rewrite
generations, and finishes pending erasure receipts. Item sync admission treats
the manifest's existing 24-hour `expires_at` as the end of its admission
validity; an applied upsert marks the exact manifest `item_admitted_at` in the
same transaction. An expired committed manifest without that evidence is marked
`orphan_cleaned_at` only after the per-account admission serialization point,
then its unreferenced objects enter the durable deletion outbox. This reuses
the existing upload-session expiry; it does not create a separate retention
policy. Migration
`20261217090000_library_sweep_schedule.sql`
installs a private pg_cron/pg_net caller scheduled every five minutes when the
extensions are available; it reads only Vault names `library-sweep-url` and
`library-sweep-secret`, fails closed without a request when they are missing
or malformed, and treats a queued request id only as queue evidence. Deployed
scheduling and production execution evidence remain open.

Loopback browser origins are never implicit production CORS origins; exact
additional origins come from `LIBRARY_WEB_ORIGINS`. Chunks use the keyed
ADR-0029 object path `owner/<user id>/chunks/<chunk id>` for first upload and
its rewrite-specific `.../rewrite/<operation id>` descendants for admitted
recompaction generations. Plaintext HTTP object endpoints are
accepted only for loopback disposable validation; production-shaped
configuration must be canonical HTTPS. `tool/backend_checks_local.sh
library-supabase` is the authoritative local end-to-end drill: `supabase
start`/`db reset`, real GoTrue sign-in, a pinned VersityGW S3-compatible
container for the app-level drill, two registered device identities, an
exact-retry wrapped recovery-envelope write, an interrupted/resumed ciphertext
upload, second-device download, exact shelf@2 decryption, ciphertext export and
row/object erasure. The real-core hosted-object client drill uses the
repository's disposable SigV4-validating flat object server instead, because
filesystem-backed emulation cannot represent both an object key and a second
object key beneath that key's textual prefix; S3/B2 object namespaces are flat.
It is not Supabase Storage, B2, edge-runtime deployment or production evidence.

## Outbound redirect boundary

Server-side outbound calls name their redirect behaviour. Credentialed,
mutating, inference, speech and external-processor calls refuse redirects:
a redirect must not carry member or organization content, a signed URL,
an access token or a provider key to a host the route did not select.
Canonical public market, threat-intelligence, DNS and certificate feeds
also fail rather than silently accepting an unselected host. The law
monitor follows at most three public legislation-page moves manually,
revalidating every target as credentialless HTTPS on the reviewed
law-authority host set before contact and recording the final address;
Press's member-chosen public URL reader follows redirects manually,
revalidating every hop as public HTTP(S) before contact.

## Organization assistant upstreams

Press, Ops and Sentinel dispatch server-side model completions through
their shared `_shared/modelUpstream.ts` shape. Those calls refuse redirects
before a target can receive organization context or a configured bearer
key; the provider authority written in the route row must answer itself.
Successful non-streamed completion responses are read through a 1 MiB
declared/streamed byte ceiling before JSON parsing; oversize, malformed or
unreadable upstream data remains an ordinary upstream failure. This is an
edge memory/cost ceiling for a malformed, compromised or hostile provider,
not an output-length policy. Press's live-web Brave, Google News RSS and Wikipedia responses are
also read through a 256 KiB ceiling before parsing. The public newsroom's
Press RPC reads enforce its 2 MiB answer ceiling while streaming, rather
than buffering the whole body before comparing its length.

Sentinel's public security-evidence upstreams are bounded before JSON
parsing. CISA KEV reads at most 8 MiB, NVD's recent-CVE page at most
16 MiB, GitHub advisories at most 4 MiB, DNS-over-HTTPS answers at most
64 KiB and crt.sh certificate-log answers at most 4 MiB. These are outer
edge-memory ceilings for provider-controlled data, not feed or evidence
policy; oversized data keeps the ordinary stalled-feed or failed-check
path rather than being buffered whole.

Press, Ops and Sentinel member/cron JSON envelopes also have transport
memory ceilings before parsing. `press-ai`, `ops-ai` and `sentinel-ai` read
at most 32 MiB, room for four image data URLs at their existing
7,000,000-character caps plus bounded text/context and routing fields; one
Press kit upload is smaller than that. `sentinel-bot` reads at most 16 MiB,
room for the worst UTF-8 encoding of an nmap report at its existing
five-million-code-unit cap plus ids and small routing fields. `press-desk`
and `ops-sweep` read at most 64 KiB for their action, ids and small routing
fields. `sentinel-probe` reads at most 64 KiB for one asset id and check
kind. Oversize input is 413 `request_too_large`; these are edge-memory
ceilings, not product input-size policies.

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

## HR Advisor execution recovery

Migration `0298_advisor_execution_recovery.sql` separates an Advisor
execution claim from its terminal receipt. Confirmation first moves a valid
pending proposal to `executing`; `consumed` and `failed` are terminal receipts
that a repeated confirmation returns instead of executing again. A fresh
execution lease answers `execution_in_progress`; after it expires, a
compare-update leases exactly one recovery attempt while `consumed_at` keeps
the original execution time. Database, row-conflict or invite uncertainty is
not converted into a terminal failure merely because a response was lost.

Assistant writes that create or update compliance tasks and communications go
through `hr_row_sync_write` with the proposal id as their operation identity.
Created rows use that same id, so exact recovery converges on one row rather
than minting another. A row may carry `agent_proposal_id` only when the edge
proves ownership of the still-executing proposal with a service-only token
from `advisor_agent_execution_tokens`; members cannot type that attribution
into the generic sync RPC. Document approval recovers a missing approval
audit entry after the compare-written status succeeds. Signature sending
first recovers an exact proposal-attributed envelope and recipient when the
atomic envelope RPC committed but its response or the invite step was lost.

## HR signing-invite recovery

Migration `0299_signing_invite_reservation.sql` reserves the initial invite
on the recipient row before the external provider call. A completed
`last_invite_sent_at` receipt is authoritative: retrying the send does not
email that recipient again, even after Resend's 24-hour idempotency retention
expires. Within the retention window a missing completion receipt retries the
recipient/content-bound `Idempotency-Key` stored with the reservation; a retry
whose facts no longer match that key is `invite_unconfirmed`, as is a leftover
older reservation. Neither is permission to send another initial invite, and
the automatic reminder sweep excludes the unresolved recipient. A definite
provider rejection clears the reservation; a network or uncertain failure
leaves it. Same-day reminder mail still uses its own
recipient/content/date-bound idempotency key.

Validation `0130-hr-advisor-live-recovery.md` exercises the real copied Deno
edge handlers against a fully migrated disposable PostgreSQL/PostgREST backend
and a loopback provider double. It proves three narrow boundaries end to end:
an accepted-but-lost provider response recovers through the same idempotency
key with two HTTP posts but one logical provider acceptance; an expired
unconfirmed reservation makes no further provider call and remains
nonterminal; and revoked organization authority blocks even renewal of the
recovery lease without moving the lease or contacting the provider. Two real
concurrent edge clients also produce exactly one success and one
`execution_in_progress`, with one logical provider acceptance. This does not
implement the still-separate expired-reservation reconciliation decision.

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

## Lost-response erasure operation receipts

The native core creates one random `operationId` in the encrypted vault
before the first account-erasure call and reuses that exact id on retry.
The server commits the matching service-role operation receipt in the same
transaction as the auth-account deletion: Invest
`invest_erasure_operations` (migration 0055), Wellness
`portal_erasure_operations` (migration 20261214000200), HR/Careers
`personal_erasure_operations` (migration 0287, moved from `started` to
`account_deleted` by the auth-delete trigger), Press
`press_erasure_operations` (migration 0016), Ops
`ops_erasure_operations` (migration 0013), and Sentinel
`sentinel_erasure_operations` (migration 0014). Thus a lost response is
distinguishable from a pre-commit failure: retrying the bearer operation id
can only finish or acknowledge the erasure receipt it names; it cannot read
member data or delete a different account. `complete` is not an early
request-success marker: for deterministic-prefix storage it is written only
when the final post-token-window sweep is about to retire the cleanup
receipt, and for exact-key/no-storage products only after their committed
cleanup or verification work is done. A replay during the live sweep window
may still answer that the member need not act, but the operation receipt
remains internally incomplete until that final state exists.

How long a `complete` operation receipt itself may be retained is still an
unresolved founder privacy/data-retention decision. Deleting it immediately
would make a very late duplicate indistinguishable from a forged or mistaken
id; retaining it forever keeps operational metadata longer than erasure
requires. Until that decision is made, implementations must not silently
purge or repurpose the receipt.

Those erasure endpoints are `verify_jwt = false` in their product
`supabase/config.toml` files so an expired or already-deleted member JWT can
reach this narrow recovery path instead of being rejected generically at the
gateway. This does not delegate authentication to the gateway: every initial
member action still authenticates the bearer inside the function (and sweeps
use their in-band secrets), while the unauthenticated path is limited to a
high-entropy operation id whose receipt already exists.

## Native handling of incomplete erasure

The products above use `delete_incomplete` only after the auth-account
transaction has committed. The core therefore treats that code as terminal
account closure, not as a retryable refusal: it wipes the device first and
then returns `Rejected("delete_incomplete")` so the app can say what is
still unfinished. The apps show the shared bilingual `ErasureText.serverFinishing`
message: the account is closed, some server files still need deletion, and
the member does not need to try again. The core never turns that state into
success; a pre-commit refusal still leaves the device signed in and its
local records intact.

## Invest internal-tier confirmed identity

Invest's ADR-0036 call and research-idea surfaces are internal-tier only.
Migration `0069_internal_tier_confirmed_identity.sql` makes the database
predicate use the current server-side auth identity: either the caller has
the deliberate admin grant, or its current `auth.users` address is a
confirmed `@dutiva.ca` address. A bearer token's stale `email` claim is not
authority, and ordinary product access does not make an unconfirmed
internal-domain address internal. The edge functions apply the same rule to
the complete auth user object they resolve; a missing or unconfirmed
identity falls to the external tier. Calls and scores remain server-written
verdicts: even an internal holder cannot insert them directly through
PostgREST. The operator grant is evaluated on each request, so demoting an
admin to client removes the exception at once. The disposable
PostgreSQL/PostgREST harness also drives the real Invest-only core export:
confirmed owners receive their internal call, score, theme and idea-card
rows while unconfirmed or stale-identity bearers receive none.

## Invest's edge functions

Invest's server-side model calls refuse redirects before a target can
receive holder context, an image or a configured bearer key; the provider
authority written in the route row must answer the request itself.
OpenAI-compatible/Puter text completions and vision completions are read
through a 1 MiB declared/streamed transport ceiling before JSON parsing.
Bedrock text and vision both use ConverseStream; the adapter accumulates at
most 1 MiB of decoded model text and fails closed beyond it. This is
edge-memory headroom for malformed, compromised or hostile provider data,
not output policy. SDK-managed event/frame decoding before the adapter can
inspect it remains a separate boundary.

Invest's public market and live-web upstreams have separate outer transport
ceilings. Yahoo chart and CoinGecko quote bodies read at most 1 MiB before
decimal-preserving JSON parsing; Google News RSS and Brave result bodies
read at most 256 KiB before extraction; Yahoo's crumb body reads at most
4 KiB and each quoteSummary calendar body at most 64 KiB. CoinGecko quote
calls stop waiting after 15 seconds. These are edge-memory ceilings and
wall-clock backstops for provider-controlled data, not quote, news or
calendar policy; only small shaped quote fields, five results or one
earnings date are used. The cron sweep dispatch likewise stops waiting for
acceptance after 15 seconds, while the internal weekly-ideas generation call
has a 120 second transport backstop rather than generation policy.

## Invest's exact decimal arithmetic

Invest's TypeScript money path (`backends/invest/src/data/fx.ts`) keeps
values as scaled `BigInt` integers with 28 fractional decimal places, the
same fractional-digit ceiling as the core's decimal representation. Text
needing a nonzero twenty-ninth fractional digit is rejected as outside the
representation; it is never truncated into a nearby amount. Trailing zeroes
past the scale may be dropped because that does not change the value. A
multiplication or division whose exact result needs another digit rounds
half away from zero to the 28-place representation; it never truncates the
remainder toward zero. Member-entered grouping and decimal-mark validation
still happens before this representation is built.

PostgREST numeric columns are read together with text casts so JavaScript's
binary number parsing is never the authoritative value. That includes goal
targets and baselines and position target weights, not only cash, quantity
and price columns. Rule and goal verdicts compare those decimal strings
exactly; a price, weight, cash value or target differing only below binary
floating-point resolution still compares as a different number. Verdict
`eval_detail` keeps the observed decimal as text, while display formatting
may round it for the member. Goal pace warnings use the same fixed-decimal
arithmetic even though they are heuristic warnings rather than achievement
verdicts. Rule sanitization and goal acceptance preserve
canonical decimal text and reject precision outside the representation.
Whole-number JSONB criteria stay numeric because exact integers in the
safe range survive both JSON and JavaScript without reinterpretation,
letting pre-decimal-text clients continue to edit them. Fractional JSONB
criteria are text; a client too old to represent that text must leave the
rule uneditable rather than rewrite it through binary floating point.

The calls pass uses the same fixed-decimal path for position aggregation,
cash and sleeve room, entry levels, tranche sizes, trim quantities and the
non-registered gain estimate and the call scorecard. Their JSON payload carries these quantities,
prices and amounts as decimal text; numeric JSON remains readable for rows
written before the change. A tranche opens only on the exact decimal
comparison — there is no floating-point tolerance — and crypto/security
quantities floor by exact integer division. Tally's citation guard may turn
the text back into a number only to recognize a quoted figure; it is not
used to compute the call. The out-of-plan trade gate reads the same exact
marked book: a position at its cost cap stays exactly at it instead of
crossing through binary floating error; the momentum guardrail likewise
compares exact closes with no epsilon. Server-derived market technicals
(moving averages, returns, RSI and volatility) use the same scaled-decimal
arithmetic, including decimal square-root rounding, and their numeric
snapshot columns read through exact text aliases. Provider JSON is parsed
by a decimal-preserving scanner, so the provider's numeric text is not
collapsed to a binary double before canonicalization. The decision log's
trade evidence writes and reads quantity as canonical decimal text, so the
server's audit payload does not reshape a precise order quantity either.
Charter monitor verdicts use the same fixed-decimal path for invested
totals, holding and theme shares, sleeve drift, registered-room use,
drawdowns, pre-commitments and stress-edit triggers. Server evaluation
reads the exact marked book and casts daily snapshot values to text before
comparing them. `eval_detail` still carries legacy JSON-number fields for
display compatibility. Charter projection and signing checks — goal
funding, required-return solving, rehearsal scoring, runway estimation,
fee-drag what-ifs and lint thresholds — use the same fixed-decimal
arithmetic internally, then convert to JSON numbers only at the legacy
display boundary. The Charter body itself still stores plan amounts as
JSON numbers; numeric text a draft cannot preserve exactly in that
representation is refused rather than silently rounded, as is numeric
text in a holder-written clause. Server gates read the marked book only
through exact decimal text; the former numeric live-portfolio projection
adapter is no longer available for that path. Migrating the stored
Charter representation to decimal text is a separate compatibility
decision, not assumed here.

## What the core calls (Invest)

All through `core/dutiva-core/src/supabase.rs`
([Sync](Sync.md#over-supabase) has the request and error handling). Edge
JSON envelopes have transport memory ceilings before parsing: `invest-ai`
reads at most 8 MiB (room for one attachment at its existing
6,000,000-character base64 cap plus bounded text/routing fields), while
`invest-bot` reads at most 256 KiB for its ids, exact decimal text, dates,
notes and small rule/symbol arrays. The public `invest-invite` raw text
envelope reads at most 16 KiB, a conservative byte ceiling derived from its
existing 4,000-UTF-16-unit product cap. Oversize input is 413
`request_too_large`; these are not message-length product policies.

| Call | Endpoint | Body or query |
|---|---|---|
| Request a code | `POST /auth/v1/otp?redirect_to=https://invest.dutiva.ca/app` (encoded) | `{ email, create_user: false }`: invite-only, so unknown emails get no code and no account; `redirect_to` lands the mailed link on the app. GoTrue reads it from the query string only, and falls back to `site_url` when it is not on the allow list |
| Verify a code | `POST /auth/v1/verify` | `{ type: "email", email, token }` |
| Whose tokens | `GET /auth/v1/user` | Bearer the link's `access_token` — `accept_link` checks it before keeping a session |
| Renew a session | `POST /auth/v1/token?grant_type=refresh_token` | `{ refresh_token }` |
| Record cash | `POST /functions/v1/invest-bot` | `{ action: "record-cash", opId, accountId, kind, amount, note }` |
| Accounts | `GET /rest/v1/invest_accounts` | `id, name, kind, base_currency, cash_balance::text, status`, oldest first |
| Cash events | `GET /rest/v1/invest_cash_events` | `id, account_id, kind, amount::text, currency, balance_after::text, note, created_at`, newest first, limit 500 |
| Holdings | `GET /rest/v1/invest_positions` | `id, account_id, asset_class, symbol, quantity::text, avg_cost::text, currency, target_weight_pct::text, last_price::text`, oldest first |
| Prices | `GET /rest/v1/invest_market_snapshots` | `asset_class, symbol, source, price::text, currency:fundamentals->>currency, quote_name, as_of`, for the symbols held (`symbol=in.(…)`); skipped when nothing is held |
| Exchange rates | `GET /rest/v1/fx_rates` | `from_ccy, to_ccy, rate::text, as_of` |
| Daily values | `GET /rest/v1/invest_book_snapshots` | `mark_date, value::text, currency`, the whole book only (`account_id=is.null`), newest first, limit 400 |
| Market index | `GET /rest/v1/invest_benchmark_marks` | `mark_date, close::text` for `XEQT.TO`, newest first, limit 400 |
| Check-ups | `GET /rest/v1/invest_theses` | `id, asset_class, symbol, thesis, thesis_fr, intent, checks, status, eval_detail, last_evaluated_at, reaffirmed_at, broken_since, next_review`, oldest first |
| Answers | `GET /rest/v1/invest_check_answers` | `id, thesis_id, check_id, answer, created_at`, newest first, limit 2000 |
| Goals | `GET /rest/v1/invest_goals` | `id, title, metric, op, target::text, deadline, status, observed:eval_detail->>observed, last_evaluated_at`, oldest first |
| Topics | `GET /rest/v1/invest_scan_items` | `id, theme, direction, symbols, note, last_reviewed_at`, oldest first |
| Alerts | `GET /rest/v1/invest_signals` | `id, symbol, title, body, title_fr, body_fr, status, created_at`, kind `alert`, status `new` or `acknowledged`, newest first, limit 50 |
| Alert rules | `GET /rest/v1/invest_strategies` | `id, name, enabled, cadence`, oldest first |
| Rule runs | `GET /rest/v1/invest_bot_runs` | `id, strategy_id, status, created_at`, newest first, limit 100 |
| Answer a check | `POST /functions/v1/invest-bot` | `{ action: "answer-check", thesisId, checkId, answer }`; answers `{ ok, status }`; an exact retry of the latest answer inside the 24-hour correction window is folded by the database instead of duplicating history, while the evaluation still runs again |
| Questions | `POST /functions/v1/invest-bot` | `{ action: "save-checks", thesisId, checks, reason? }`; answers `{ ok, checks, status }`, or 409 `rewrite_reason_required` |
| Your data | `GET /rest/v1/<table>?select=*&user_id=eq.<me>&order=id.asc&limit=1000&offset=…` | each table of the copy, 1,000 rows a page |
| Erase the account | `POST /functions/v1/invest-bot` | `{ action: "delete-account", operationId }`; see Invest erasure below |
| Charter | `GET /rest/v1/invest_charters` | `id, version, status, body, change_reason, signed_at, signed_name, stress_edit, effective_at, confirmed_at, eval_state, eval_detail, last_evaluated_at, sync_revision`, newest version first |
| Write the Charter draft | `POST /rest/v1/rpc/invest_charter_draft_sync_write` | `{ p_operation_id, p_draft_id, p_base_revision, p_body, p_op }`; compare-writes or compare-deletes the member's one draft and exactly replays the durable receipt; direct member draft writes are closed |
| Decisions | `GET /rest/v1/invest_decisions` | `id, kind, what, why, expected, check_at, outcome, outcome_note, created_at`, newest first, limit 200 |
| Sign, confirm, withdraw, answer | `POST /functions/v1/invest-bot` | `{ action: "sign-charter", draftId, name, reason, baseRevision, body, operationId }`; `{ action: "confirm-charter" \| "withdraw-charter", id, operationId }`; `{ action: "answer-decision", id, outcome, note, operationId }`. All four commit through service-only `invest_charter_lifecycle_commit`, which revalidates state and writes the lifecycle mutation plus durable exact retry receipt atomically; `invest_charter_lifecycle_replay` lets the edge return that receipt before first-time preconditions |
| Conversations | `GET /rest/v1/invest_chat_threads` | `id, title, closed_at, updated_at`, most recent first, limit 50 |
| Messages | `GET /rest/v1/invest_chat_messages` | `id, thread_id, role, content, action, action_undone, sources, feedback, created_at` for those threads, newest first, limit 600; one thread's, oldest first, after a turn |
| Review inbox | `GET /rest/v1/agent_suggestions` | `id, kind, title, title_fr, payload, created_at`, status `pending`, newest first, limit 100 |
| A turn | `POST /functions/v1/invest-ai` | `{ action: "chat", text, threadId }` (never a crisis turn: the device keeps it); answers `{ ok, threadId, messageId, reply, actions, warnings, crisis? }` |
| Reaction, undo, status | `POST /functions/v1/invest-ai` | `{ action: "reaction", messageId, event }`; `{ action: "undo-chat-action", messageId }`; `{ action: "model-status" }` |
| Accept a proposal | `POST /functions/v1/invest-bot` | `{ action: "accept-suggestion", suggestionId }` |
| Dismiss a proposal | `PATCH /rest/v1/agent_suggestions?id=eq.…&status=eq.pending` | `{ status: "dismissed", resolved_at }` |
| Orders | `GET /rest/v1/invest_orders` | `id, account_id, asset_class, symbol, side, quantity::text, mode, order_type, limit_price::text, status, signal_id, strategy_id, requested_price::text, executed_price::text, executed_at, note, error, cooling_until, override_reason, created_at`, newest first, limit 500 |
| Fills | `GET /rest/v1/invest_order_fills` | `id, order_id, account_id, asset_class, symbol, side, quantity::text, price::text, currency, avg_cost_at_fill::text, filled_at`, newest first, limit 2000 |
| Watchlist | `GET /rest/v1/invest_watchlist` | `id, asset_class, symbol, created_at`, oldest first |
| Recurring | `GET /rest/v1/invest_recurring_contributions` | `id, account_id, amount::text, cadence, next_run_on, enabled`, oldest first |
| Scenarios | `GET /rest/v1/invest_stress_scenarios` | `id, name, shocks`, oldest first |
| Draft an order | `POST /rest/v1/invest_orders` or `PATCH ?id=eq.…` | the holder's own row with `user_id`, `Prefer: return=representation`; still online because it can become a verdict-bearing order |
| Approve or cancel | `PATCH /rest/v1/invest_orders?id=eq.…&status=in.(draft,queued)` | `{ status: "queued" \| "cancelled" }`; an empty answer (or `order_not_open`) means it was no longer open |
| Unwatch, stop, forget | `DELETE` on the table `?id=eq.…` | |
| Record a trade | `POST /functions/v1/invest-bot` | `{ action: "execute-order", orderId, fillPrice, quantity: null, reason?, expected?, glass? }`; answers `{ ok }`, `{ ok, status: "cooling", coolingUntil }`, or 409 `charter_out_of_plan`, `charter_reason_short`, `charter_cooling`, `charter_guardrail_*` with `breaks, glass, needs, words, minWords, coolingUntil` |
| A past trade | `POST /functions/v1/invest-bot` | `{ action: "import-fill", orderId, price, quantity, filledAt? }` on a draft filed with note `import` |
| Dividend, split | `POST /functions/v1/invest-bot` | `{ action: "record-dividend", accountId, symbol, amount }`; `{ action: "record-split", accountId, symbol, ratio }`; a split also accepts a client-supplied `opId` |
| Alert triage | `PATCH /rest/v1/invest_signals?id=eq.…` | `{ status, dismissed_at }` (the day only when dismissed) |
| Overnight | `GET /rest/v1/invest_signals` | `id, title, body, title_fr, body_fr, created_at`, kind `insight`, status `new`, in the feed, newest first, limit 5 |

Every request sends the anon key as `apikey`. Reads and writes carry the
member's access token as the bearer, so RLS scopes every row to them.
Sign-in calls use the anon key as the bearer. Browser-facing edge functions
answer through the shared allowlist in `_shared/cors.ts`: preflights and
responses are stamped at the `Deno.serve` boundary with `withCors(req, ...)`,
so the canonical HR and Careers origins receive their own origin rather than
the marketing fallback.


## Invest personal erasure

Invest erasure is the authenticated `POST /functions/v1/invest-bot`
`{ action: "delete-account" }` call. Chat bytes are outside Postgres, so
the function first removes the caller's deterministic `chat/<uid>` storage
prefix and stops before touching the account when that fails. Migration
`0057_atomic_account_erasure.sql` then performs the database erasure in
one `invest_erase_account` transaction (with its 0055 operation receipt): it locks every member-keyed table,
refuses any unknown public table carrying `user_id` as a schema gap,
deletes the rows and the `auth.users` identity together, verifies that no
member-keyed rows remain, and commits only a minimal
`invest_erasure_cleanups` receipt naming the storage prefix.

The post-commit pass sweeps that prefix again, catching a concurrent
device upload admitted just before the database locks. If storage removal
still fails the response is `delete_incomplete` with
`accountDeleted: true`, never success; the durable receipt remains and
every `run-all` sweep retries it for 48 hours after erasure — long enough
to cover the tail of a still-valid access token on another device — and the
receipt is deleted only after a final empty sweep once that window closes;
that final sweep is also what marks the operation receipt `complete`.
A member-facing failure therefore never claims
that bytes or rows are gone when they are not, while the server retains
exactly the minimum operational state needed to finish the erasure.

## Wellness's edge functions

Wellness's server-side inference, embedding, speech and search-provider
calls refuse redirects before a target can receive member text or audio,
a search query or a configured bearer key; the configured provider
authority must answer the request itself. Mira's OpenAI-compatible/Puter
completions and embeddings are read through a 1 MiB declared/streamed
transport ceiling before JSON parsing, and the same ceiling is counted
across streamed SSE bytes before accumulation. This is edge-memory headroom
for malformed, compromised or hostile provider data, not output policy.
Mira's search/fetch provider responses are likewise capped at 256 KiB
before parsing; only short excerpts enter the prompt. Ambient judge
completions and non-Bedrock embedding responses are also read through the
1 MiB model transport ceiling before parsing. APNs, FCM OAuth and FCM
send error metadata are capped at 64 KiB; over-ceiling metadata is absent
evidence, never dead-token evidence. Generated-speech provider audio is
capped at 8 MiB while streaming; a declared over-ceiling body fails before
streaming and a lying stream errors after the ceiling rather than continuing
unbounded. Member-supplied web-push endpoints are not contacted unless they
are public-shaped HTTPS hostnames at most 2,048 characters long, without
credentials, a non-default port, an IP literal, a single-label or obvious
internal host; DNS rebinding remains outside the edge runtime's boundary.
Web-push, APNs, FCM OAuth and FCM send calls stop waiting after 10 seconds;
a stalled provider is transient evidence, not proof that a token is dead.
Mira's Bedrock ConverseStream accumulator counts text and tool arguments
toward one 1 MiB decoded-output ceiling and fails closed beyond it.
SDK-managed event/frame decoding before the adapter can inspect it, and
InvokeModel embedding body buffering, remain separate boundaries.

Journal excerpts in Mira's consent-scoped context use the member-local day
captured when a page was written. A legacy row without that capture is
converted from its stored instant with the request/stored member IANA zone's
historical daylight-saving and date-line rules; it is not dated by the UTC
prefix. Travel before the capture contract cannot be reconstructed, so the
current zone is only the best available legacy interpretation. Lookback
windows subtract calendar days after the member's current day is known, not
fixed 24-hour intervals across a daylight-saving boundary.

`portal-account`, `portal-embed`, `community-submit` and
`community-review` read at most 64 KiB of request JSON. Their legitimate
bodies are operation/source ids, actions, short member or staff text and
small routing fields; community media bytes use storage, not these JSON
envelopes. Oversize input is 413 `request_too_large` before authentication
or database work. This is an edge-memory ceiling, not a product input-size
policy. `community-submit` and `community-review` keep their testable
handlers in `handler.ts`; each `index.ts` is only the thin `Deno.serve`
adapter.

## Wellness personal erasure

Wellness erasure is the authenticated `POST /functions/v1/portal-account`
call. Media bytes are outside Postgres, so the function first removes the
caller's deterministic `member/<uid>` prefix in `community-media` and stops
before touching the account when that fails. Migration
`20261214000100_atomic_member_erasure.sql` makes `erase_member` the whole
database boundary (with its 20261214000200 operation receipt): it locks the member and community tables, refuses any
unknown public table carrying `user_id` as a schema gap (the bot-account
identity column is the recorded exception), deletes member rows and product
sync metadata and the `auth.users` identity together, verifies the
member-keyed and community relationship rows are gone, and commits only a
minimal
`portal_erasure_cleanups` receipt naming the media prefix.

The post-commit pass sweeps the media prefix again, catching a concurrent
device upload admitted just before the database locks. A failure is
`delete_incomplete` with `accountDeleted: true`, never success; the
receipt remains and every secret-called `community-moderate` sweep retries
it. The receipt is likewise kept for the 48-hour post-delete access-token
window and deleted only after a final empty sweep once it closes; that
final sweep is also what marks the operation receipt `complete`.

## HR/Careers personal erasure

HR and Careers share one account in the HR project (ADR-0026). Personal
erasure is the authenticated `POST /functions/v1/delete-personal-account`
edge function. It reads the caller from their bearer token, refuses 409
`last_owner` while they are the only active owner of an organization that
is not already closing, and removes their uid-prefixed personal storage
objects before the irreversible account delete. Most personal rows cascade
with `auth.users`; migration `0266_personal_account_erasure.sql` makes
organization-owned actor references nullable historical attribution
(`ON DELETE SET NULL`) so those records remain with their organizations.
Migration `0274_personal_erasure_auth_trigger.sql` moves the remaining
public-schema removals into the auth-user delete's own database
transaction: Auth's refusal or any row-removal failure rolls the account
delete back together. Migration `0285_personal_erasure_predecessor_rows.sql`
covers predecessor references whose auth constraints are absent. Migration
`0286_personal_erasure_storage_receipts.sql` locks those mutable predecessor
tables during the transaction, verifies their end state, and commits only
two minimal `personal_erasure_cleanups` receipts (one per personal bucket)
with the account deletion. Migration 0287 adds the operation receipt whose
`started` state is committed before storage/auth work and whose transition
to `account_deleted` is atomic with the auth-delete trigger.

After the Auth commit the endpoint sweeps both deterministic uid storage
prefixes again, catching a concurrent upload admitted just before the
database locks. A failure is `delete_incomplete` with
`accountDeleted: true`, never success. The receipts remain and the daily
`purge-organizations` worker retries them through the same 48-hour
post-delete access-token window; each receipt is deleted only after a final
empty sweep once that window closes. The operation receipt becomes
`complete` only when the last of the two bucket receipts is being retired.
Organization-owned operational free text follows
the separate legal-retention decision. The native core calls it through
`hr_delete_account` or `careers_delete_account`; on success, and on the
post-commit `delete_incomplete` state described above, it signs out and
wipes the device.

The 44 legacy Invest/Wellness/PR tables retired by migration 0263 remain
residue, not product storage. Migration `0278_retired_portal_boundary.sql`
closes their anon/authenticated API surface, keeps them service-role-only
for a separately approved archive/erasure decision, and removes the auth
signup triggers that kept writing new access rows.
`backends/hr/scripts/legacy_inventory.sql` is the read-only production
inventory (row counts and best-effort first / last write times) that must
precede any archive/export/delete migration.
`backends/hr/scripts/check_legacy_boundary.py` is the static regression
check: no new `invest_*`, `health_*` or `pr_*` table may be added to HR, no
post-0263 migration may reintroduce the retired portals' cron jobs, trigger
helpers or edge endpoints, and the retired edge-function directories may not
return. `check_legacy_boundary_test.py` mutation-proves that guard. The
disposable full migration replay also proves no retired portal job remains
active in the final database state.

## HR/Careers candidate-agent contract and spend rail

HR and Careers JSON endpoint envelopes have transport memory ceilings before
parsing. `advisor-chat` reads at most 32 MiB, room for four image data URLs
at their existing 7,000,000-character caps plus bounded document text and
routing fields. Support tickets and staff replies read at most 128 KiB for
their existing 20,000-character description/message caps; support analytics
batches read at most 256 KiB for at most fifty small events. The other HR
and Careers JSON endpoints read at most 64 KiB for ids, actions, checkout
or integration choices, bounded operational text and small routing fields.
Oversize input is 413 `request_too_large`; these are edge-memory ceilings,
not product input-size policies.

Raw-text webhook envelopes have the same outer memory boundary before
signature verification or storage. Stripe event objects, inbound-email
metadata and integration event payloads read at most 1 MiB; Resend delivery
event metadata reads at most 256 KiB. The caps are deliberately above the
small signed event envelopes these endpoints are meant to accept; inbound
email content itself is fetched separately and remains separately truncated.
`report-error` already reads its public telemetry envelope through a 64 KiB
cancelling stream. A regression contract forbids direct unbounded
`req.json()`, `req.text()`, `req.arrayBuffer()`, `req.blob()` or
`req.formData()` parsing across product edge functions.

HR's public legislation and job-board upstreams are also bounded before
parsing or decompression. Law-monitor HTML reads at most 2 MiB and Justice
XML fallback bodies at most 8 MiB; Québec zip fallback reads at most
64 MiB, while a zip central directory or compressed entry is refused past
4 MiB and inflated entry output past 8 MiB. Candidate board posting feeds
read at most 8 MiB and one Greenhouse application form at most 256 KiB.
These are edge memory/cost ceilings for provider-controlled input, not law,
job-discovery or application policy.

HR's fixed-provider control-plane responses are bounded before parsing or
log-prefix use. Captcha verdicts, GitHub/GitLab account probes, Stripe
checkout/portal/meter responses, Resend send/error output, Google OAuth
and Calendar output, and support-scanner output read at most 64 KiB. The
Resend inbound-email Receiving API reads at most 4 MiB before its separate
text/HTML storage truncation. Fixed-provider calls stop waiting after 15
seconds; the support scanner keeps its own explicit scanner timeout. The
law monitor's Hugging Face inference calls use the model's 120 second
budget and its zip range fetches use 18 seconds. These caps and
wall-clock backstops bound provider-controlled output/stalls; they are not
provider payload policy or generation policy.

Every routed server-side OpenAI-compatible model completion goes through
`_shared/modelUpstream.ts`. That upstream call refuses redirects before a
target can receive member prompt content or a configured bearer key; only
the provider authority written in the route table may answer the request. Live-web Brave, Google News RSS and Wikipedia responses are read
through a 256 KiB ceiling before parsing; only short snippets enter the
model prompt.
The law monitor's separate fixed Hugging Face inference calls refuse
redirects for the same reason. Plain and server-sent-event completion
responses are read through the same 1 MiB transport ceiling before parsing
or accumulation, and short upstream error diagnostics are capped at 16 KiB
rather than being buffered whole for a log prefix. These are edge memory/cost
ceilings, not output-length policies.

Careers' candidate-facing writes are narrow. `candidate-ai` is the only
writer of server Claire threads/messages; migration
`0271_candidate_server_write_truth.sql` leaves authenticated candidates
read-only on those tables. Discovered jobs are likewise read-only to
clients. Migration `0269_candidate_package_queue_truth.sql` moves legacy
`queued` packages with no reservation back to `needs_review` so a
reservation never strands them outside candidate control.

`candidate-job-agent` scans on demand only after
`claim_candidate_agent_scan` (migration `0270_candidate_agent_scan_rate.sql`,
ten minutes per candidate), scores only successful answers, and submits
exactly a `needs_review` package through the reservation guard. A Greenhouse
submission first reads the public form's required questions: anything beyond
truthful basics is `manual_required`, never invented; definitive Greenhouse
4xx answers settle `failed`, while redirects, throttling/conflict/timeout,
5xx and lost responses settle `unconfirmed`. Migration
`0297_candidate_submission_unconfirmed.sql` makes that uncertainty durable
and visible instead of leaving the package in `queued` forever. The
reservation remains final replay protection, so the agent never sends the
same application twice; the candidate can read the uncertainty and close the
package, but the product does not instruct an automatic resend.

The agent never calls the model unclaimed. Before a discovered posting is
inserted it atomically claims its scoring completion through
`claim_candidate_ai_calls`; before a package it claims the two tailoring
completions. Its rail is capped at 75 model completions on the same
`candidate_ai_usage` day row as the interactive assistant (whose own lower
ceiling is unchanged), and an over-cap claim still counts so a retry burst
cannot spend the budget for free. A posting not yet claimed is not inserted,
leaving it for the next day's scan; the résumé text sent upstream is capped
at 20,000 characters per completion. A scoring failure marks the discovery
`failed`; a score below the candidate's threshold marks it `skipped` rather
than leaving it looking unprocessed.


## Wellness's social-feed contract

The Wellness project owns the community schema and `community-submit`; this
repo owns only the client contract. The feed-specific rules are:

- `for_you_pool(max_age, lim, p_before, p_before_id)` returns published top-level
  square-audience posts in public or joined spaces, plus followed members'
  square posts, newest first with an id tie-breaker and blocked pairs out.
  `p_before` pages older posts; with `p_before_id`, equal-timestamp rows
  strictly behind that id stay included. A legacy bare timestamp call keeps
  timestamp-only semantics. The device, never the server, ranks For you.
- `following_pool(max_age, lim, p_before, p_before_id)` returns top-level posts
  in posting order across the square, joined rooms and followed members,
  with id breaking equal publication timestamps. Followers-only posts enter
  only through a quiet follow. `p_before_id` carries the cursor through an
  equal-timestamp page boundary; a legacy bare timestamp call keeps
  timestamp-only semantics. One client tap asks for one cursor page;
  nothing loads itself.
- `community_set_block(handle, blocked)` resolves the public handle
  server-side, writes the caller's block and drops follows both ways. No
  member id or notification crosses to the blocked member.
- A milestone post is `kind = milestone` with the member-chosen
  `milestone_on` date. `community-submit` accepts it only as a top-level
  post with a valid date; the client marks the vault milestone shared only
  after acceptance.
- `create_handle` requires `adult: true` and writes the declaration with
  its time. Handles made before the gate are treated as `adult_required`;
  submitting the same handle again records the declaration, while every
  other community write fails closed until it is recorded.
- `note_request` accepts either `recipientId` (the post-anchored flow)
  or `recipientHandle` (profiles and shared check-ins). Handle resolution
  happens in the edge function, then the same tier, block, rate-limit and
  moderation pipeline applies.

## The contract the core relies on

- **`invest-bot` applies each operation once.** A resend after a lost
  response must not post twice; the same `opId` with a different account,
  kind, amount or note is 409 `op_id_conflict`. A dividend's key is always
  derived from the entry's account, symbol, amount, note and recording day,
  so older clients' fresh random keys cannot duplicate it. A split without
  a key derives one the same way from its canonical ratio text, and the
  database-owned position write remembers the key that last moved it.
  Accepting a suggestion carries the
  suggestion's own id the same way, so a retry cannot duplicate its cash,
  order, schedule or other single-row write.
- **A fill settles in one database transaction.** `execute-order` hands
  the computed order, cash, fill and position writes to
  `invest_execute_fill`; either the whole settlement exists or none of it
  does. Positions and portfolio history are server-written rows, and a
  client cannot delete an account ledger. A backdated import may append
  behind the position's existing fills, never before them. Cash settlement
  converts the fill through the one exact FX path when the quote currency
  differs from the account currency. Price and stored cost basis must remain
  in one currency: if the symbol's current quote currency no longer matches
  the position's stored cost-basis currency, execution fails closed as
  `fill_currency_mismatch` rather than mixing them. If the quote has no
  currency fact, execution fails closed as `fill_currency_unknown`; the
  position or account currency is never substituted for an unknown quote
  currency. A usable snapshot currency is trimmed and uppercased before
  settlement. Every new fill stores that execution-time currency with its
  price and cost basis; the settlement RPC requires it and rejects a
  mismatched position currency at the database boundary too. Rows written
  before migration 0067 keep `currency` null:
  their execution-time currency was never stored and is not backfilled by
  inference. The annual export carries the key explicitly, including null
  for those legacy rows, and the client refuses unknown or blank currency
  rather than sharing an unlabeled or partial CSV. Currency conversion or
  re-denomination of existing cost basis is not implemented.
  Quantities, prices and split ratios typed by a member are normalized in
  the core from its strict locale rules: grouping separators are accepted
  only in their proper places, and ambiguous fractional text is refused
  rather than guessed. The edge repeats the canonical positive fixed-input
  boundary (never zero or negative, at most 1,000,000,000,000, and at most
  28 fractional digits, including trailing zeros past that width) for
  quantities, prices and split ratios because the
  edge is not the trust boundary. Migration `0071_fill_numeric_bounds`
  repeats magnitude and precision validation for fill quantity/price and
  exact fixed-precision/nonnegative/finite validation for settlement
  numerics
  inside `invest_execute_fill`, so direct callers cannot turn an
  over-precision input into a generic internal error or write rows the
  fixed-precision client cannot represent. Refusals stay stable as
  `invalid_quantity`, `invalid_price`, `invalid_ratio` or
  `invalid_settlement`.
  Migration `0073_split_position_bounds` moves split execution into the
  service-only `invest_apply_split` transaction. The RPC locks the account
  and position in settlement order, requires exactly one matching position
  (an asset-class ambiguity fails closed), repeats the positive member-ratio
  boundary, calculates scale-28 quantity multiplication and average-cost
  division with exact integer-scaled half-away arithmetic, writes the
  operation key, and returns replay evidence for an exact retry. Position
  rows carry nonnegative finite scale-28 quantity/average-cost constraints,
  so a direct service write cannot store numerics the fixed-decimal client
  cannot represent. Existing rows whose extra fractional digits are only
  zeros are canonicalized; truly invalid rows fail migration validation
  closed.
  Member cash entries have the narrower cash contract: positive, at most
  1,000,000,000 and at most two fractional digits, including trailing zeros
  past cents. `record-cash` and assistant-created recurring contributions
  repeat that boundary before ledger arithmetic or row insertion. Migration
  `0072_member_cash_amount_bounds` repeats it inside `invest_post_cash` and
  `invest_post_cash_once`, and constrains direct recurring-contribution row
  writes. Existing rows whose extra fractional digits are only zeros are
  canonicalized without changing value; truly invalid rows fail validation
  closed rather than being repaired by inference. Refusals stay stable as
  `invalid_amount`, while zero and negative postings keep their existing
  `amount_nonpositive` code.
- **Refusals carry a stable code** in `error` (edge functions) or
  `error_code` (GoTrue). The app turns codes into sentences
  ([Invest app](Invest-App.md#failures-into-words)).
- **`ledger_write_failed` and `rate_limited`** mean "try later": the
  core keeps the entry queued instead of marking it rejected.
- **Numerics come back as text** through `::text` casts, so no amount
  passes through a JSON float.
- **Replicated member rows are server-ordered.** Invest migration
  `0039_row_sync` adds the watchlist, recurring-contribution and scenario
  tombstone ledger; `0056_server_ordered_row_sync` makes server stamps and
  `sync_revision` the only ordering authority; `0065_row_sync_exact_receipts`
  binds retry receipts to exact mutation facts; and
  `0068_row_sync_admission_serialization` serializes independent admissions
  for one member row before mutation, keeps legacy direct row writes in the
  same atomic tombstone boundary, and keeps tombstone stamps/revisions
  server-owned while preserving the legacy upsert path without letting a
  late upsert recreate deletion evidence beside a live row. Device clocks
  never decide conflicts.
- **The server computes balances** and writes `balance_after`. The
  device only shows them.
- **Invest expectation research is deterministic before it is modelled.**
  Market sync keeps estimate inputs in `invest_market_snapshots.fundamentals`
  as one dated scrape-owned snapshot, refreshed best-effort and bounded per
  sweep. The public analysis page wins field by field, key statistics fill
  gaps, and the cookie/crumb quoteSummary payload already used for asset
  identity fills omitted inputs; `estimatesSource` records which of those
  Yahoo surfaces contributed rather than hiding the mixed provenance.
  `reverseImpliedShadow`, `bankResidualIncomeShadow`,
  `insurerResidualIncomeShadow`, `reitDistributionShadow`,
  `cyclicalNormalizedEarningsShadow` and `deepGapShadow` there are transitional
  shadow artifacts only; call evaluation reads none of them. Bank-shaped
  equities additionally carry the deterministic
  `bank_residual_income_shadow_v1` artifact and insurer-shaped equities the
  deterministic `insurer_residual_income_shadow_v1` artifact: dated Yahoo
  inputs are translated through explicit residual-income assumptions into
  required return on equity, never fair value, a target,
  evidence, or proof about bank/insurer operations, while the owner-cash-flow
  model remains unsupported for those shapes. REIT-shaped equities carry
  `reit_distribution_shadow_v1`, translating visible distribution yield into
  required perpetual distribution growth without treating distributions as
  FFO/AFFO or proving payout safety. Deep-cyclical equities carry
  `cyclical_normalized_earnings_shadow_v1`, translating market value over at
  least four years of consistently denominated average accounting earnings
  into required perpetual normalized-earnings growth without claiming the
  window spans a full cycle or that accounting earnings are cash flow. Supported
  operating companies additionally carry the deterministic
  `deep_gap_shadow_v2` artifact: dated revenue-growth inputs are translated
  through visible margin and cash-conversion scenario assumptions into a
  low-confidence owner-cash-flow evidence range, then compared with the
  reverse-implied requirement using combined uncertainty. The cautious case
  applies bounded five-year margin/conversion compression; the base and strong
  cases assume stable economics rather than inventing improvement. It is never
  direct cash-flow evidence, proof, a probability, or a call input. Successful
  estimate refreshes also write the
  first frozen row for that date/model into `invest_expectation_snapshots`;
  `invest_expectation_outcomes` later measures those frozen rows at 1, 3, 6
  and 12 months against `XEQT.TO` as research-only calibration evidence,
  including CAD-normalized returns when dated FX history is available.
  `invest_expectation_calibration_reports` stores the derived daily aggregate:
  coverage by model/version and benchmark-adjusted outcome buckets by shallow
  or deep model, gap, confidence and horizon; shallow confidence is explicitly
  `unscored` rather than borrowing the reverse-implied input-fit confidence.
  It is generated deterministically
  from bounded frozen rows, carries explicit research-only limitations, and is
  internal-read/service-write like the source rows. The internal `invest-ai`
  calls read returns the newest same-version report as a server-written JSON
  envelope (`calibrationReport`) beside calls and scores. A read failure or a
  malformed/non-research report is explicit, never silently treated as a good
  report; the device caches the envelope as opaque evidence and does not
  recompute any aggregate or activation rule from it. None of these tables
  contains holder-private positions, theses or notes, and none changes a
  stance. Equity calls use only the shallow expectation gap as
  positioning evidence: a fragile gap stops a fresh entry, a favorable one only
  supports it, and unknown inputs are named missing. Weekly internal ideas
  receive the same deterministic rows before the model turn; their payloads
  carry curated expectation and evidence-input fields, while advice-like
  wording and citations outside the supplied rows are rejected. Official SEC
  8-K guidance excerpts, verified cross-listed Canadian SEC 8-K/6-K excerpts,
  and issuer-verified Canadian GlobeNewswire guidance excerpts may ground
  model-proposed guidance atoms, but atoms survive only when deterministic
  validation proves their citations, shape, independence, horizon, units and
  explicit excerpt numbers. Accepted official document excerpts persist in
  shared internal `invest_guidance_documents` rows with source and extractor
  provenance. When guidance and consensus are commensurate, deterministic code
  may add a low-confidence guidance-minus-consensus divergence atom; it is a
  cited comparison input, never independent evidence, a score, or a call gate.
  PR Newswire, Business Wire and SEDAR+ are not scraped; they require
  authorized full-text access before ingestion.

## Configuration

The apps contain no server address or key. Builds pass them in:

```bash
flutter run --dart-define=SUPABASE_URL=https://<project>.supabase.co --dart-define=SUPABASE_ANON_KEY=<anon key>
```

The anon key is public (the web app ships it too); RLS is what protects
the data. No service-role key, provider key or secret ever goes into a
client.

Public HR intake (beta and support) hashes rate-limit identities with
`PUBLIC_INTAKE_SALT` (or `SUPPORT_NOTIFY_SECRET` during the transition);
without either secret the endpoint fails closed rather than using a known
salt. Its IP identity is the platform-controlled `cf-connecting-ip`, never
the caller-influenced first `x-forwarded-for` entry; where the platform
header is absent locally, requests share the limited `unknown` bucket. Before
commercial public intake opens, operations must set `CAPTCHA_SECRET_KEY`,
`CAPTCHA_PROVIDER` and `PUBLIC_INTAKE_REQUIRE_CAPTCHA=true`: the last flag
makes a missing CAPTCHA secret fail closed, so the control cannot be lost by
configuration drift.

## Status

As of 2026-12-06:

- **Invest's backend implementation is present in `backends/invest`, but
  live rollout is not verified here.** The canonical tree carries
  `record-cash` with `opId` handling in `invest-bot`, the memory vault in
  migration `0030_invest_memory_vault`, its housekeeping schedule in `0034`,
  and `invest-ai` reading `invest_memory_items`. The legacy Invest
  repository is historical reference only. Confirming that these migrations
  and functions are applied/deployed, then running a sync with an invited
  signed-in holder, remains open.
- **Wellness's memory vault is live.** `portal_memory_items` has been
  applied since 2026-11-20 and `mira-chat` reads
  `portal_memory_context`. The housekeeping and device-token migrations
  were applied 2026-11-28. A real native member turn still has not been
  watched end to end.
- **`portal-notify` implements all three push channels.** Web push,
  APNs and FCM all send the same fixed-text wake, with dead tokens
  pruned. Wellness's platform apps now implement owner-scoped token
  registration, rotation refresh and removal; native delivery remains
  inactive until the founder sets the APNs/FCM secrets, supplies
  Android's client Firebase configuration, completes iOS signing and
  verifies a live wake on hardware.
- **AI-gateway controls are implemented but inactive.** Wellness and
  Invest carry provider-chain routing tests, OpenRouter zero-retention
  routing preferences, priced cost telemetry and spend/usage ceiling
  machinery. Cloud provider rows remain disabled, Dutiva cloud AI is off
  under ADR-0018, and live budget/alert behaviour is unverified.

## Planned

From ADR-0001, section 3:

- **Generic sync endpoint consolidation** beyond the implemented
  product-specific compare-and-write RPCs. The inventoried mutable-row
  surfaces now use server-ordered idempotent admission; remaining work is
  architectural consolidation, migration/deployment verification, legacy
  direct-write cutover decisions and any newly discovered feature-specific
  surface.
- **Native push activation**: founder-set Apple/Firebase secrets, the
  Android client Firebase dart-defines, iOS signing-capability
  verification and a live wake on Android/iOS hardware. Token registration
  itself is implemented.
- **Cloud re-enable verification** after the legal/consent gate: active
  budget values, cost alerts, evals, provider enablement and rollback.
