# Validation 0088: Library revoked-device recovery

Date: 2026-12-19. This record covers recovery of a Library vault after another
key-holding device revokes its current hosted device registration. It builds on
Validation 0087 and uses the same disposable local-stack boundary. It does not
claim production deployment, a production Supabase project, a production object
bucket, a production migration, physical-device evidence, key rotation, or merge.

Recovery here means continuity of access under the same unchanged library key:
the unusable revoked identity is retired locally, and the member can finish
device setup as a fresh client-generated replacement identity. It is not
key-compromise remediation and does not erase local files, revoke the
account-level Supabase Auth session, rotate the shared library key, or make
existing ciphertext unreadable to a key holder.

## Reproduced defects and root causes

Six related defects were reproduced before correction:

1. A core regression registered a device, marked its authoritative inventory
   row revoked, and read inventory. Before correction the core still treated
   the revoked row as registration evidence and marked/kept the local
   registration active. The regression failed at the assertion that the local
   registration had been retired. Root cause: inventory reconciliation carried
   only the current row's ciphertext/label, not its revoked state.
2. A second core regression made a hosted feed answer `device_not_registered`
   while inventory already proved the caller's row revoked. Before correction
   the error returned without reconciling local state. Root cause: the shared
   hosted transport path did not use authoritative inventory when the server
   rejected the presented device, and object transfer can hit that boundary
   before metadata sync or a person-visible inventory refresh.
3. A widget regression reproduced the member-facing result: after the core
   retired the registration during a failed sync, the workspace still published
   the stale active registration. The test failed with a non-null
   `LibraryDeviceRegistration` before the workspace correction. Root cause:
   hosted state was reread only on successful/inventory paths, not after a
   hosted pass that failed while reconciling registration inside the core.
4. A direct exact registration retry whose pre-write inventory already proved
   its row revoked still reused the revoked durable id and returned it as the
   registration answer. The regression failed because the replacement id
   equalled the revoked id. Root cause: registration captured its durable
   identity before inventory reconciliation and never revalidated that the
   same identity still existed afterward.
5. Two registration races had the same boundary defect. A `device_revoked`
   answer after the pre-write inventory returned as a terminal failure, and a
   revocation visible only in the post-write inventory could still be marked
   as the completed local registration. Their regressions failed respectively
   with `Rejected("device_revoked")` and by returning the revoked id. Root
   cause: registration did not treat authenticated post-write/rejection
   inventory as a restart boundary for a fresh replacement identity.
6. A hosted feed first answered `SignedOut`, the core renewed the session,
   and the renewed call then answered `device_not_registered` while inventory
   proved the caller revoked. Before correction the local registration still
   survived. The regression failed at the retirement assertion. Root cause:
   the transport reconciliation examined only the first call's direct error,
   bypassing the same authoritative boundary whenever the rejection came from
   the renewed retry.

## Implemented correction

- Device inventory now carries the current row's revoked state through
  reconciliation. When the row authenticating under this vault's library key is
  revoked, the core transactionally deletes only the four local registration
  meta values: device id, label, label ciphertext and registered marker.
- Hosted content rows, upload/rewrite exact-retry state, device-operation exact
  operation ids, the Auth session and the library key deliberately remain. The
  account and key did not change, and backend receipts are user-scoped exact
  retry evidence that a replacement registration may still need.
- The shared hosted transport helper responds to `device_not_registered` by
  attempting an authoritative inventory reconciliation before returning the
  original rejection, including when that rejection comes from the one retry
  after session renewal. An inventory read failure does not replace the
  original error or discard durable work. If inventory has no row for the
  presented id, the first exact registration evidence is preserved; only
  authoritative revoked-row evidence retires it.
- Because the backend never re-registers a revoked id, finishing device setup
  creates a fresh client-generated replacement id through the existing
  exact-retry registration path. Registration revalidates its durable identity
  after pre-write and post-write inventory reconciliation; a `device_revoked`
  rejection followed by authoritative inventory retirement restarts as a
  replacement. Recovery restarts are bounded so continuous concurrent
  revocation cannot recurse indefinitely. No binding or public API change was
  needed.
- `Workspace.hostedDevices` rereads vault registration state after core
  inventory reconciliation, and every hosted object/metadata pass rereads it in
  `finally`, including when the pass itself fails. The member therefore returns
  to signed-in device setup instead of being stranded behind a stale active
  state.
- Documentation now distinguishes implemented replacement continuity from the
  still-open key-rotation/recovery-envelope decisions.

## Regression and integration evidence

Commands and checks run locally on 2026-12-19 unless noted:

- The first inventory regression failed before correction at
  `library_device_registration().is_none()` and passed afterward. It also proves
  local metadata sync then fails closed as `device_not_registered`, replacement
  registration uses a different id, and the replacement registration is active.
- The transport regression failed before correction at the same retirement
  assertion and passed afterward. A companion regression proves a
  `device_not_registered` answer with no inventory row does not destroy an
  unfinished exact first registration. The renewed-session transport
  regression also failed before correction at the retirement assertion and
  passed afterward.
- Focused hosted-device core validation passed 15/15, covering registration,
  exact first ciphertext, inventory evidence, rename recovery, revocation exact
  retry, revoked-device retirement, replacement registration and the three
  transport-boundary cases.
- Three added registration-boundary regressions failed under a temporary
  pre-fix mutation and pass in the corrected tree: direct retry with revoked
  inventory, a `device_revoked` registration race, and revocation visible only
  after the registration write. Each ends with a distinct active replacement
  registration; the focused post-fix runs passed 1/1 for each test.
- `python3 backends/library/supabase/tests/library_hosted_object_client.py`
  passed with `LIBRARY HOSTED OBJECT CLIENT PASSED`, including a rerun after
  the renewed-session correction. Against disposable
  Supabase/edge/object services, the real first core revoked the real second
  device; the second device's hosted sync received the server rejection and its
  local registration was retired; inventory still showed the old row revoked;
  replacement registration produced a different active id; first-device
  inventory showed old revoked plus replacement active; and replacement metadata
  sync completed with `(pulled, pushed, conflicts) = (0, 0, 0)`.
- `python3 backends/library/supabase/tests/library_supabase_e2e.py` passed with
  `LIBRARY SUPABASE DEVICE REVOCATION PASSED` and `LIBRARY SUPABASE END TO END
  PASSED`. Direct edge evidence now also proves a fresh replacement device id
  registers after revocation and its feed succeeds, while the revoked id remains
  rejected; export carries four device rows with only the revoked target marked.
- The focused widget regression failed before the workspace correction with a
  stale non-null registration and passed afterward: the revoked device returns
  to signed-in setup, the active state is gone, and Finish setup is available.
- Independent browser validation used real headed Chromium at phone size, a
  rebuilt compile-time-configured WASM app on the working tree before the later
  registration/renewal hardening, disposable local Supabase/Mailpit/object
  services, two genuinely independent browser profiles, real emailed codes and
  the real in-app DLT1/DLT2 transfer. It found no product defect; the later
  hardening is covered by the Rust regressions, the final live core drill and
  final-tree gates.
- In that browser drill, A revoked B through the real UI/edge path. B visually
  and semantically returned to signed-in pending device setup, finished setup
  with a distinct replacement label and no new emailed code, became active again,
  and completed manual sync with the exact copy `Encrypted sync is up to date.`
  Old B remained visible as revoked with no actions; replacement B was marked as
  this device; A's inventory showed the same state. Semantics included the
  aria-labelled rows, avoiding the known flattened-`inner_text` extraction
  artifact.
- Browser network/artifacts evidence shows replacement registration used fresh
  device id `2880b8a6…`, distinct from revoked original `16db5779…` (the revoke
  envelope target). Replacement register/feed traffic returned HTTP 200. The
  disposable database corroborated A active, old B revoked and replacement B
  active; database evidence was supplementary, not a substitute for UI evidence.
- The browser run reported zero console errors, zero page errors, zero
  unexpected app/API request failures and zero horizontal overflow. Static
  font/FontManifest aborts were separately classified as the known Chromium
  noise. No UI text claimed key rotation, key-compromise remediation, remote
  erasure or Auth-session revocation.
- In the browser flow no 403 rejection was observed because authoritative
  inventory reconciliation had already retired the registration before B made a
  device-bound call. That is not a missing server-boundary proof: the prior
  revocation validation captured the real HTTP 403, and this slice's live Rust
  drill exercises the rejection-triggered backstop directly.
- The testing agent's validation of the same working tree reported WASM clippy
  clean, Rust hosted tests 89/89 (2 pre-existing ignored), Flutter analyze
  clean, Flutter 122/122, Deno 77/77, docs/binding parity clean across 252
  Markdown files, UniFFI check, 11/11 Library PostgreSQL/RLS suites, edge config
  2/2, product surface/features and OSV clean. These results cover the tree
  before the subsequent absent-row regression, registration recovery
  hardening, renewed-session rejection reconciliation and documentation were
  added; full final-tree gates are recorded separately in the issue evidence.
- Browser artifacts are outside the repository: evidence archive
  `/tmp/library-revoke-recovery-e2e-evidence.zip`, evidence JSON
  `/tmp/library-revoke-recovery-e2e/evidence.json`, screenshots under
  `/tmp/library-revoke-recovery-e2e`, and recording
  `/home/ubuntu/screencasts/rec-d427348c-5b2f-4b39-8d2b-a92c88991e76/rec-d427348c-5b2f-4b39-8d2b-a92c88991e76-edited.mp4`.
  Public attachment links are recorded in the issue evidence.

## Boundaries

This is disposable local-stack and browser evidence only. No production
Supabase project, B2 bucket, deployment, production migration or real member
data is involved. No merge is claimed.

The recovery does not rotate or replace the library key. A person who
legitimately holds that key on another hosted device can still read shared
ciphertext; revocation only removes the revoked registration's ability to use
hosted sync/storage as a device identity. Founder-decided key rotation,
recovery-envelope replacement and cloned-vault semantics remain open.

The browser drill did not force offline-during-revocation timing, sync new
content from replacement B back to A, exercise QR-camera scanning, French
rendering, physical devices or production infrastructure. The exact first
registration preservation and concurrent registration/revocation race cases are
covered in Rust regression rather than browser fault injection. Swift
compilation remains unavailable on this machine and is not claimed.
