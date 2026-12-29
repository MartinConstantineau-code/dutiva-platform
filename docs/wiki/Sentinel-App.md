# Sentinel app

[Lire le survol en français (à réviser)](../fr/Sentinel-App.md)

## Overview

**Dutiva Contrôle** is the [current product name](../brand/product-names.md). The implementation reference below retains the earlier name, Sentinel, used by the code and existing app strings.

**Purpose.** Contrôle helps organizations detect and report security findings.

**What you can do.** Review the security board and its findings. A board with nothing detected is not a guarantee that a system is safe. See [what it shows](#what-it-shows).

**Your information and choices.** The current app and probe path do not change client systems. See [Vigil’s suggestions](#vigils-suggestions) for the assistant’s limits.

**Availability and limits.** The app needs its own server settings to open. Approved future capabilities to manage security settings require implementation, verification and customer permission before use; laboratory authority and receipt code is not a shipped endpoint-management service. See [the product decision](../adr/0054-sentinel.md) and [build and test modes](Testing.md#build-and-test-modes).

For shared information boundaries, see [Privacy and security](../README.md#privacy-and-security). For other shared topics, return to [Understanding Dutiva](../README.md). For deeper product rules, see [the detailed product reference](Core-Sentinel.md).

## More technical details

## Contents

- [Overview](#overview)
- [More technical details](#more-technical-details)
- [What it shows](#what-it-shows)
- [Vigil's suggestions](#vigils-suggestions)
- [Native feel](#native-feel)
- [The web app](#the-web-app)
- [Tests](#tests)
- [Android and iOS](#android-and-ios)

Back to [Home](Home.md). Dutiva Sentinel's Flutter app (`apps/sentinel`,
package `dutiva_sentinel`), the native Sentinel product of
[ADR-0054](../adr/0054-sentinel.md): phone first, a rail on wide
windows, and the same app installed from the browser
([ADR-0043](../adr/0043-platform-public-surface.md)). Self-serve for any organization.
It reads and writes the estate through the core's `sentinel_workspace`
feature (`sentinel.rs` and `sentinel_book.rs`, see
[Core](Core-Sentinel.md#sentinel)); every rule is the core's, every verdict the
server's, and the app shows the core's refusal codes in words
(`SentinelRules.codes`).

Its backend (its own Supabase project) lives in `backends/sentinel`. The app requires its server settings to open. Without them it shows a configuration error; the in-memory fake is injected by tests (`apps/sentinel/test/fake_core.dart`), not a fallback for an ordinary build. See [build and test modes](Testing.md#build-and-test-modes).

Sentinel currently detects and reports. A clean board says "nothing detected"
within the checks that ran, never that anything is safe. The existing app
and probe path do not change client systems. [ADR-0054](../adr/0054-sentinel.md)
records the approved expansion into authorized firewall and encryption
installation, security configuration, maintenance and bounded automated
enforcement. Those capabilities require implementation, verification and
client grants before use; they are not shipped today.

The backend now carries the inert managed-authority boundary
(migrations 0015–0068): one-use enrollment invitations, exact-retry enrollment
reconciliation bound to the consuming invitation, device public-key binding,
authenticated individual grants, exact parameter-bearing digest-bound plans,
an immutable policy registry whose two inert schemas are the disposable
host-firewall laboratory loopback-drop format and its exact rollback format, authenticated approval and
withdrawal, revocation records, an actor-derived review-only reservation, a
customer-controlled emergency stop, tenant-scoped signer trust anchors,
proof-bound enrollment-renewal evidence, administrator-authorized dual-key
rotation invitations/evidence, retry-safe cancellation of outstanding
enrollment/rotation invitations with first-withdrawal actor evidence, command
reservations, retry-safe administrator cancellation evidence for nonterminal
commands and immutable receipt evidence. Separate no-login enrollment,
command, receipt and dispatcher roles keep proof-bearing
enrollment/renewal/rotation, command admission/signer lookup, receipt
device-key lookup/evidence recording and first-dispatch claiming apart.
Command admission is atomic,
one per approved plan, capped at the protocol reference's five-minute lifetime, constrained to the canonical envelope's whole-second
timestamps, and protected against enrollment-wide nonce reuse, command/receipt
replay or conflicting retry facts. Receipt rows are bound to the enrolled
device key and record only the device report, never independent verification.
Grant or approval revocation stops new admission without erasing outcome
evidence for an already admitted command. Command cancellation records only
administrator authority-reduction intent for a future dispatcher: it never
claims that a device stopped or rolled back, a terminal outcome cannot be
cancelled afterwards, and partial/unknown outcomes may still gain truthful
terminal evidence. A dedicated dispatcher principal can atomically make one
first-dispatch claim only while the organization, asset, enrollment, grant,
plan, approval, signer and personnel chain remains current, uncancelled and
without receipt evidence; retries reconcile as `already_claimed`, and any
partial/unknown outcome blocks automatic redispatch; later truthful terminal
evidence can be recorded, but it does not itself authorize retry. The
disposable POSIX laboratory now derives signed receipt outcomes only from its
durable journal, uses a fresh random one-use receipt nonce,
persists exact signed retry state before submission, and reconciles an exact
immutable receipt after enrollment-key rotation; new evidence still requires
the current key. This receipt is device-attributed evidence only, never
independent host verification. The claim is only a database reservation, not
network dispatch or execution. The same dispatcher principal can recheck that claim immediately
before execution; `ready` only means the authority chain was current at that
serialized database instant, and cancellation, pause, revocation, expiry or any
receipt outcome fails closed. For a currently authorized claimed command, the
dispatcher can look up exactly one signed work package: canonical envelope,
signature, approved parameter bytes and public device/signer keys, without
asset network identifiers or broader authority-table access. That lookup is not
dispatch or execution. The disposable Linux firewall laboratory's durable
journal also covers interrupted terminal policy-removal offboarding, exact
retry, and a cross-namespace external-network-loss drill where exact kernel
rule bytes cannot close recovery while management connectivity is absent. It
runs only inside isolated namespaces; it is not production service
uninstall/removal or production external-network evidence. The POSIX agent
laboratory also keeps one disposable hybrid Ed25519 + ML-DSA-65 enrollment identity in a strict
owner-only non-symlink file and signs the exact canonical V2 enrollment, V1
enrollment-renewal, V1 enrollment-rotation and V1 receipt proofs; first
creation is atomic across concurrent laboratory callers. The laboratory also verifies the exact
canonical signed-command transport, including parameter digest, freshness and
the hybrid Ed25519 + ML-DSA-65 release signature (ADR-0046: both halves must
verify, and classical-only material fails closed), before any future dispatch
integration. Verified command
digests are bound to the same private durable journal: exact retries reconcile
without duplicate execution authority, altered reuse is refused and terminal
offboarding blocks new intent. Rotation preparation stores the replacement seed
and cryptographically verified exact proof in one strict owner-only state file;
local custody is atomically replaced only after exact server acceptance, with
crash recovery distinguishing pending, committed and inconsistent states.
Renewal proofs are likewise persisted before submission for exact retry, and
retry state clears only after exact endpoint acceptance. The proof-bound
enrollment endpoint returns the server's `enrolled_through` timestamp through
a narrow verifier-only lookup. The device laboratory persists that exact
server-approved timestamp, tenant, asset and enrollment in owner-only atomic
local state, advancing it before renewal retry state is cleared; older duplicate
timestamps cannot move it backwards. A deterministic laboratory scheduler step
can validate that schedule as unenrolled, not due, due or expired for a
caller-supplied clock and lead time. A strict owner-only scheduler lock
serializes the complete laboratory step, including transport uncertainty and
acceptance commit. It prepares at most one same-scope renewal proof after
rechecking the exact schedule under the lifecycle lock, always retries a
durable pending proof before considering replacement facts, reports expired or
conflicting state without inventing transport authority, and commits only exact
endpoint acceptance. Its bounded disposable
transport requires HTTPS except loopback test HTTP, never follows redirects,
and accepts only the exact renewal identity/timestamp response shape. A
laboratory service loop can automate that step with caller-supplied exact
timing: due wakes are capped, transport uncertainty uses bounded exponential
retry backoff with jitter only on retry, terminal unenrolled/expired/conflicting
states stop, stop requests halt it, and clock regression fails closed.
This is not a daemon, installable service, production timing/fleet-spread
policy, secure-time source or production transport. The laboratory can also
poll enrollment status once with a fresh canonical proof. The dedicated
verifier consumes that proof identity once, binds the current enrolled key and
freshness window, and returns exact scoped facts: active/expired/revoked
enrollment, active/deletion-requested organization, active/archived/unsupported
asset and the server-approved expiry. Because the read has no mutation to
reconcile, exact replay is refused rather than replaying a stale snapshot; a
lost response uses a newly signed proof. A successful active response advances
the same monotonic local renewal schedule, while terminal facts do not invent
local deletion, recovery, remediation or service-stop policy. The disposable
service loop can compose that primitive only through an exactly paired transport
and caller-supplied initial/interval cadence. It reconciles any durable pending
renewal exact retry before terminal status may stop the loop; otherwise fully
active facts are evaluated before new renewal work, non-active control facts stop
automatic renewal truthfully without local remediation, and status transport
failure never blocks renewal because it proves no server state. This remains
caller-driven laboratory timing, never production polling/fleet-spread policy.
A complete signed command work package is
accepted only when its exact dispatcher shape, signer/device public-key
fingerprints, active device key and enrolled tenant/asset/enrollment scope all
match; the signed key identity must also exactly select a tenant-scoped local
signer trust pin holding the same public key and fingerprint. Only then does
canonical verification create durable replay intent. Missing, cross-tenant or
substituted signer trust and wrong-device or correctly re-signed out-of-scope
substitutions fail closed. Pin recording is exact-retry durable and refuses
key overwrite or fingerprint rebinding. Revocation-aware version 2 pins add a
strict monotonic revoked marker: exact revocation retries converge, unknown or
conflicting key material cannot create or alter trust, re-recording the pin
cannot unrevoke it, and valid version 1 pins upgrade with `revoked` false. A
revoked signer cannot begin new work; already journaled identical work may
reconcile only as exact evidence through `allow_new=False`, never as execution
authority. Signed/authenticated revocation artifacts, their distribution,
initial pin provisioning, rotation distribution and complete compromise
recovery remain unresolved.
The disposable dispatcher transport client performs one bounded POST with the
internal service secret, never follows a redirect while carrying it, accepts
only one exact `verified_at_recheck` response for the requested organization
and command, and requires the exact work/envelope field shape. Its output is
only transport input for the agent's independent scope, signer-pin,
cryptographic and replay checks. That shared secret authenticates only the laboratory internal
caller; it is not device identity, customer authorization or execution
permission. In the canonical disposable live harness, the signed rollback
executed through that transport is followed by a durable exact signed receipt
submission through the real non-deployed receipt endpoint: exact endpoint
retries preserve one PostgreSQL receipt row, local retry state commits only
after exact acceptance, and terminal receipt evidence makes a later dispatcher
request fail closed without erasing the original claim. The same drill also
transports a distinct signed command once, cancels it through the real
authenticated administrator RPC before execution, and proves a repeated
dispatcher request is refused while the first claim and immutable cancellation
evidence remain. Cancellation cannot recall bytes already transported or stop
host work already begun. A third transported command is interrupted in a crash model after a real
namespace firewall mutation, reports durable `unknown` evidence through the
receipt endpoint before recovery, blocks redispatch while nonterminal, then
uses exact kernel/connectivity evidence to close without reexecution and add a
distinct terminal receipt. PostgreSQL preserves both evidence rows.
In the disposable Linux laboratory only, a first-begin signed loopback-firewall
package can be parsed against the exact registered forward-drop policy and
applied to real nftables state inside a new isolated network namespace; exact
retry is not execution permission, and exact kernel evidence plus preserved
management connectivity is required before the journal closes. A separately
signed version-2 rollback package can delete that same table only when its
pre-existing contents exactly match the approved loopback drop; extra or
unknown rules inside the laboratory table are refused rather than deleted
outside the approved parameters, an already absent target is not falsely
reported as a performed rollback, and closure requires table absence plus
service and management connectivity. Rollback interruption recovery never
deletes again: verified absence/connectivity can close as observed, verified
continued exact drop can close as failed, and unknown or unverifiable state
remains in its current nonterminal unknown/partial state. A durable partial
outcome can later close only through positive evidence, never reexecution. For
the forward drop, a durable mutation-start marker bounds interruption uncertainty: crash before mutation
can close as failed only with no policy state plus positive connectivity evidence, residual
partial state is rolled back before failed, complete exact state can close as
observed, and absent post-restart kernel state remains unknown when mutation
may have occurred. Recovery never re-executes exact-retried signed work;
execution expiry blocks new command intent but does not erase exact evidence
reconciliation for work already journaled before interruption. A signed
receipt is device-attributed evidence only, never independent proof of
host state. Those primitives are not production keychain custody,
hardware-backed or encrypted-at-rest storage, automatic production network
transport, service-supervised renewal timers/backoff policy,
signer-pin provisioning/authenticated
revocation distribution/compromise recovery,
production dispatch/execution channels, truthful production executor outcome
or receipt reconciliation, production rollback or uninstall,
independent verification, an installable agent or production execution
authority.
Enrollment withdrawal, expiry or asset archival prevents new receipt evidence
from that device identity. Explicit managed-asset
offboarding is a terminal database authority reduction: it archives a host or
device, withdraws its outstanding enrollment/rotation invitations, revokes its
enrollments, preserves membership-only protected audit evidence and prevents
the archive marker from being cleared. It is not proof of agent uninstall,
compromise recovery, network delivery, device stop/rollback or execution.
Verified account erasure removes the erased grantee's inert grant chain and
pseudonymizes other managed-authority personnel references so they fail
closed. Public RPCs are narrow security-invoker wrappers over private
implementations; neither clients nor the broad service role can directly write
those authority tables, consume proof-bearing invitations, admit commands or
record receipts.

The asset screen now exposes that authority boundary to owners and admins for
host and device assets. Through the product core it reads the exact
enrollment/invitation lifecycle state and actionable withdrawal or
cancellation identifier, mints a one-use enrollment invitation, cancels an
outstanding invitation, revokes an active enrollment, or terminally offboards
the asset from managed authority. Offboarding asks first, reaches the server's
exact-retry RPC through the core, then reconciles the server-archived asset
into the local estate. An offboarded asset is shown as terminal and its
ordinary unarchive action is not offered; while terminal state is unknown the
screen fails closed rather than offering unarchive for a managed-capable
archived host or device. The screen never
silently replaces an outstanding invitation: it must be cancelled first, then
a fresh one issued. Each mutation asks first; the invitation secret is shown
once for copying and is never saved by the app or core; the copy action says
so only after the platform clipboard accepts it. It remains visible
even if the follow-up authority reread fails, because the server keeps only
its digest and the secret cannot be recovered later. That failure has an
explicit check-again action rather than leaving stale authority state
actionable. The copy states plainly that these acts change only Sentinel's
authority record: they install nothing, change nothing on the
server or device, and do not prove network reachability, device health,
rollback or execution. Ordinary members, unsupported asset kinds and assets
still waiting for their first server admission do not see the control surface;
a state changed underneath the screen is reread instead of remaining
actionable. An asset is enrollable only when its organization is
not pending deletion and the asset is an unarchived host or device.

The same asset screen has a separate managed-plan review card for owners and
admins. Through the product core it reads bounded newest-first keyset pages of
the exact plan rows the backend exposes: typed forward-drop or rollback
operation and distinct service/management ports, capability and policy version, exact
parameter digest, plan/approval expiry, withdrawal, review reservation, and
enrollment/grant revocation evidence. The core verifies the response's exact
ten-field page shape and 24-field row shape, cursor echo, row ordering,
canonical hexadecimal parameter bytes, SHA-256 digest binding and the exact
version/format/operation pair before any row reaches the screen; a
tampered or unknown shape is refused as `bad_managed_plan_page`. Earlier pages
load only through the exact server cursor. The copy states that these are
database review records: not command admission, network delivery, device
execution or rollback proof. For a pending row the owner/admin may confirm
approval of that exact identifier, digest and immutable plan expiry; for an
approved row they may confirm withdrawal or, until one exists, reserve that
exact identifier and digest for review. The core sends the digest and plan
expiry, making a lost approval response exactly retryable; a repeated exact
review reservation reconciles the same evidence only while authority remains
admissible. Approval, withdrawal and reservation are only database authority or
review evidence: never command admission or recall, network delivery, device
execution or rollback proof. Ordinary members,
unsupported asset kinds and assets still waiting for first server admission do
not see the card. Generated
Flutter bridge and UniFFI surfaces carry the same product methods under the
binding-parity rule.

The source tree also has non-deployed verifier endpoint implementations for
enrollment, enrollment renewal, administrator-authorized key rotation,
internal command admission and device receipt evidence, plus non-deployed
dispatcher-preflight and internal audit-export endpoints, with separate
no-login database roles. SQL does not verify signatures: the proof-bearing
endpoints validate the canonical envelopes before calling the database.
`backends/sentinel/supabase/config.toml` pins `verify_jwt = false` for every
in-band proof/secret-authenticated function because the internal secret,
sweep secret or canonical device proof is the boundary; this source
configuration is not production deployment evidence. The internal
command-admission, dispatcher-preflight and audit-export endpoints each
require their own internal caller secret or one optional previous
rotation-overlap secret. The dispatcher preflight uses the isolated
distributed dispatcher ceiling, claims or reconciles one command, validates
the exact work package and key fingerprints, verifies its canonical
signature/payload/freshness, then rechecks authority immediately before
answering `verified_at_recheck` with the exact signed work package. The
response carries parameters, signature and public keys only because the
dispatcher must transport them; `verified_at_recheck` remains evidence only
about the serialized recheck instant, never network dispatch, execution or
authority at a later execution instant. The audit-export endpoint uses the exporter JWT
and isolated distributed audit-export ceiling, validates the exact bounded
request and export-page shape, writes or reconciles a retry-safe completeness
anchor when explicitly requested on a retrieval, and returns one page through
the exporter database principal. It does not independently verify hashes and
is not an archival schedule, immutable transport or retention policy. The
verifier, dispatcher and audit-export endpoints have database-backed
distributed fixed-minute defensive ceilings behind their instance-local prefilters.
Their shared verifier REST configuration fails closed unless the base URL is
well formed; HTTPS is required outside loopback disposable validation.
Plaintext HTTP is accepted only for loopback validation, while URL
credentials, queries, fragments and non-HTTP schemes are refused. This source
validation is not production TLS termination or deployment evidence.
Migration 0039 adds
append-only hash-chained audit evidence for those dispatcher database actions:
every claim/retry/refusal, recheck outcome and work lookup outcome is recorded
with the machine-boundary principal, linked to the tenant's preceding audit
hash, and closed to direct table or audit-writer access. The evidence is immutable
inside the database boundary and proves only the recorded database outcome, not
network dispatch or execution. Migration 0040 adds a bounded read-only export
of that evidence: tenant owners/admins are limited to their exact
organization, while a separate no-login audit-exporter principal has only a
parallel guarded service RPC without table, sequence or writer access. The evidence rows are
independent of estate cascade deletion. Pages carry exact resume cursors and
the exact detail text needed for independent hash verification;
`tool/sentinel_audit_verify.py` reproduces every row hash and chain link in
Python rather than asking PostgreSQL to check its own evidence; it proves the
supplied ordered pages. Migration 0058 adds retry-safe exporter-written
completeness-anchor rows: because an anchor's previous-hash link commits the
chain head when written, a verified export containing that anchor proves
continuity through it rather than relying only on the server's transient
`has_more` answer. `tool/sentinel_audit_archive.py` is a non-deployed local
archival primitive that requires verified HTTPS outside loopback tests, holds a
per-organization lock, independently verifies each export page before writing
its exact bytes, writes pages and cursor state atomically, resumes after
interruption, records the newest verified completeness anchor in versioned
cursor state, fails closed when a supposedly complete export has no current
verified anchor (newer than the run’s starting cursor, or the unchanged chain
head was already that anchor), and never stores the endpoint secret. It is not
a production scheduler, immutable object store or retention policy. Migration 0041
adds the first non-dispatcher action coverage for grant issuance/refusal and
grant revocation/retry/refusal, atomically with the authority write, truthful
actor classes, and membership-reference rather than auth-user actor details.
Migration 0042 adds the same evidence boundary for plan approval/withdrawal
and makes exact approval retries reconcile the same immutable approval.
Migration 0043 audits plan creation itself. Migration 0044 makes exact
creation and approval retries reconcile their original immutable evidence,
including after later withdrawal or expiry, without treating that
reconciliation as fresh authority. Migration 0045 audits review reservation
and exact retries while truthfully naming the current broad service-role
caller; revocation still supersedes an existing reservation. Migration 0046
audits emergency-pause administration and idempotent retries as database-flag
evidence only, never proof that a device stopped or rolled back. Migration
0047 audits command-cancellation administration and idempotent retries with
the same evidence boundary. Migration 0048 audits device-receipt recording
and exact retries while preserving the rule that receipts are device-claimed
evidence rather than independent verification. Migration 0049 audits signed
command admission and exact retries without copying signer signatures or auth
user identifiers into evidence; later revocation still supersedes admission
retries. Migration 0050 audits enrollment/rotation invitation issuance,
replacement and cancellation without copying invitation secrets, token digests
or auth user identifiers into evidence. Migration 0051 audits invitation
consumption and exact retries without copying secrets, token digests, public
keys or auth user identifiers into evidence. Migrations 0052–0053 audit
enrollment renewal and key rotation without duplicating keys, signatures,
secrets or token digests. Migration 0054 audits enrollment withdrawal and its
invitation side effects without embedding auth user identifiers. Migration
0055 audits successful erasure-triggering managed-authority changes as
aggregate per-tenant counts without copying user or authority-row identifiers.
Migration 0059 audits managed-asset offboarding and its enrollment/invitation
side effects without embedding auth user identifiers. Migration 0060 adds an
administrator-only read-only enrollment/invitation status snapshot for real
product control surfaces: exact lifecycle state, the active enrollment or
outstanding invitation identifier needed for revocation/cancellation, and its
expiry. Migration 0061 keeps `enrollable` false while the organization is
pending deletion, matching invitation issuance. Migration 0062 adds the
terminal managed-offboarding fact to that snapshot so the product never
offers to reopen an authority record the database has made terminal. The snapshot carries no
invitation secret, token digest, public/private key, parameters or execution
capability, and it is never device, network or execution proof. Migration 0063
adds the separate administrator-only managed-plan review read model: bounded
keyset pages of exact immutable plan rows, parameter bytes and digests,
membership-scoped actor/enrollment/grant/approval references, enrollment/grant
expiry and revocation facts, approval, withdrawal and review-reservation facts. It intentionally carries no auth user
identifier, invitation secret, token digest or device key material. It is raw
database evidence for review surfaces only: it authorizes nothing by itself and
is never command admission, network delivery, device execution, rollback or
connectivity proof. Migration 0064 makes review reservation member-facing
through a three-argument authenticated surface that derives its actor from the
verified session rather than caller input. The older four-argument service
surface remains outside member-facing execution; reservation remains review
evidence only and exact retry reconciles it only while current authority stays
admissible. Migration 0065 adds the administrator-only emergency-pause status
snapshot used by product controls: exact organization, paused state and first
pause timestamp, without exposing execution capability. That snapshot remains
database authority evidence only and never proves device stop, rollback,
network delivery or execution. Migration 0068 registers the immutable
version-2 exact rollback policy format; it types parameter bytes only and is
still not rollback execution authority.

The execution-side capabilities remain inert prerequisites, not production
integration. Still absent are
a deployed verifier or dispatcher credential/JWT, production credential
provisioning, custody or a reviewed rotation procedure, verified production
TLS termination/deployment configuration, a reviewed production
edge/WAF/rate-budget policy, rollout budgets, production audit-archival
credentials, scheduling, immutable transport and retention surfaces, an
execution-channel routing design, a production-shaped channel caller,
compromise recovery and actual agent uninstall/removal, unknown-outcome
reconciliation, production per-capability parameter schemas or validation, a
device executor, a native adapter, production operation schemas, production
migration and permission to change a client device. These tables, RPCs and
endpoint implementations do not authorize or perform any client change.

## What it shows

- **Sign-in with an emailed code or, in the browser, its link back to
  `/app`**, then **the door**: a member in no
  organization names one and becomes its owner
  (`sentinel_create_organization`). Waiting invitations are claimed at
  the door. There is no demo. Open in another window or tab, the browser
  says so and offers Use it here (`takeOverVault`).
- **Five destinations**: Watch, Estate, Findings, Intel, Standing. A
  bottom bar on phones (the Cupertino tab bar on iOS), a navigation rail
  on wide windows; each tab keeps its own stack. **Vigil** opens from the
  button at the top of every page; Settings opens from Watch.
- **On a computer**: each place has an address and a tab title
  (`/app/estate`, Settings at `/app/settings`); the rail carries the mark at the
  top and Settings at the bottom, and names its places beside their icons
  from 1280 px; Escape goes back a page, Ctrl+K (⌘K) finds a place, and the wheel scrolls the page from anywhere in the window ([On a computer](Design-System.md#on-a-computer)). Vigil's replies are drawn (lists, bold, links). `test/desktop_test.dart`.
- **Vigil** ("he" / "il"): his conversations (those kept on this device marked so, and
  forgettable), a conversation, and **Where Vigil thinks** (`dutiva`,
  this device, or the member's own model, with the shared widgets of
  `dutiva_device_ai`). A crisis message reaches no model: the core's fixed
  reply and a card to call 988 (911 when someone else is in danger). On
  `dutiva`, what Vigil proposes waits on Watch's review inbox; nothing runs
  from the conversation. A model on this device sees only Vigil's rules and
  the conversation, never the estate. A paperclip attaches up to four
  files (images, and text such as a scan export or a log) through the
  system's picker; each shows as a chip the member can take back. An image
  goes to Vigil on Dutiva only; a model here reads text. The conversation
  keeps the files' names, never their bytes.
- **Watch**: the latest posture mark and its band (a status colour from
  the tokens, always with its word), the change since the mark before,
  what changed in a day, what lapses soon, assets not yet proven, the
  sweep's heartbeat (late after 26 hours) with **Run the checks**, the
  triage queue (reopened above new) and the review inbox (accept goes
  through the server, dismiss is queued). Before the first mark it says
  how one gets made. Hide counts drops the day's numbers; focus mode
  leaves the mark and the queue.
- **Estate**: the register (archived assets on request), each asset with
  its proof: a domain's TXT record or a server's or service's file
  challenge, minted by the server and copied from the screen, then
  **Check now** (`sentinel-bot`'s `verify-asset`); a server's proven
  addresses and their dates; its probe policy and probe log, refused
  attempts included. The asset form puts the identifier in its canonical
  form and fixes it once registered; the server applies the same canonical
  estate shape the core writes. The probe policy is an owner's or
  admin's to widen (the core says so when a member tries). Checks with
  their kind's own settings, what they look at (kinds or assets) and how
  often; a probing check is an owner's or admin's to turn on. The watch
  list (products, vendors, keywords; a lookalike-domain watch waits for a
  source of newly seen names), and importing an nmap XML report the
  organization ran itself.
- **A sync conflict**: the changed row stays visible and offers two
  confirmed choices in the member's language: use Dutiva's version, or try
  this device's change again over the server's revision last read. This is
  the same rule on an asset, check, watch item, finding triage, suggestion,
  control assessment, attestation or Vigil memory; a conflicted deletion is
  tried again as a deletion. The server copy kept for the choice stays on
  the device and is left out of sync writes and exports.
- **Findings**: open and closed, worst first; a finding's evidence
  (observed, expected, the bilingual line), first and last seen, its
  history, and triage (acknowledge or dismiss, with a note). A resolved
  finding offers nothing: it is its check's. Owners and admins accept a
  risk with a reason and a date within a year, and revoke it.
- **Intel**: the items the estate's open findings cite first, with the
  assets they touch, flagged when known to be exploited; then the public
  feed. A feed's English-only title says so in French.
- **Standing**: the last 30 marks as bars (one label reads them out), the
  latest mark's four components, the compliance ledger by framework
  (CyberSecure Canada, Dutiva's set) with each control's state and whose
  it is; an owner or admin assesses, a member reads. Attestations, at most
  90 days.
- **Settings**: the organization and the member's role, switching
  organization, how far Vigil may go for everyone here for owners and
  admins (`sentinel_agent_ceiling`, `record`, `organize` and `verdict`),
  how far probes may go (an owner's or admin's), the team
  and invitations (leaving or removal takes the member's own memories and
  conversations), what Vigil remembers (the member's own; it never hides
  a finding), language, theme, sensory and access, export (the
  estate as JSON, created owner-only (`0600`) on desktop Linux and macOS
  before bytes are written and atomically replacing the chosen copy, with save
  failure said in the app), deleting one's own account (the server checks and deletes it in one serialized transaction, never as a last owner), deleting the organization (an owner, by its name: closed to new work at once,
  still readable for export, queued pre-request writes held for recovery, purged 30
  days on unless taken back with Keep it), leaving (the last owner stays) and
  signing out. For an owner or admin, Settings also reads the emergency
  managed command-admission pause state and asks explicitly before pausing or
  resuming it. The exact server state is reread after the mutation; unavailable
  state is shown instead of guessed. Its copy says pausing is database authority
  only: it can refuse future managed command admission, but it is not proof
  that any device stopped, rolled back, received a network message or executed
  work. Members do not see that control. For an owner or admin the same export
  card offers the managed-authority audit export. The core downloads exact bounded server
  pages from genesis, verifies their page/row shape, cursor, tenant,
  `detail_text`, row hashes and chain links before returning one JSON array,
  and the app saves that verified evidence through the same owner-only export
  path. The copy says this is database outcome evidence only: not network
  delivery, execution, rollback or uninstall proof. Members do not see the
  control; a malformed or tampered server export is refused before saving.

## Vigil's suggestions

[ADR-0047](../adr/0047-ai-speech-autonomy.md); `lib/assistant.dart` over
the shared screens of `dutiva_assistant`, the core's `agent.rs` and
`sentinel_book.rs` (see [Core](Core-Assistant-Autonomy.md#the-assistants-autonomy)). Once
the estate has an asset or a finding, Watch asks once how much Vigil
should do (not in focus). At "Do the legwork for me" Vigil prepares the
renewal of an attestation about to lapse and shows the review queue's
items in the same card ("Do it" accepts on the server, "No, thanks"
dismisses); the queue below lists only what isn't there. The server
  claims a proposal atomically only while unexpired and only against the
  exact organization ceiling and member role it now reads; probe attempts
  reserve their audit row before the budget decision, so concurrent
  attempts cannot spend the same slot. A Dutiva-hosted conversation reserves
  estimated tokens before the provider call and finalizes the measured use,
  so simultaneous calls cannot pass the organization's cap uncounted.
  Accepting a
lapsing risk again (an owner's or admin's) and acknowledging a finding
untouched for a week are verdicts: suggested only on Look now. Settings
hold the level, what Vigil looks at, pause, Look now and "What Vigil did"
with Undo (a renewal removed, a risk-accept revoked).

## Native feel

As every app (AGENTS.md rule 8): the platform's navigation, adaptive
switches, dialogs and progress, haptics on choices and commits,
edge-to-edge drawing, tabular figures for the score and counts, and the
shared look's shapes (pill chips, 16 px cards). Status colours come from
`tokens.status(...)`; Sentinel's words (`verified`, `critical`,
`reopened`, `gap`…) are added to the shared roles in
`packages/dutiva_design/tokens/dutiva.json`.

## The web app

`apps/sentinel/web` is Press's shell renamed: an installable, offline web
app (`tool/check_pwa.dart`), its copy of the estate kept by
`dutiva_web` (window lock, OPFS bytes, a WebCrypto-wrapped key), and
`noindex`: nothing in Sentinel is for crawlers. Its mark is the lantern
(the founder's choice, 2026-11-23): Vigil keeping watch, a cream lantern
with a gold flame on the shared navy. `tool/brand_icons.py sentinel`
draws its favicon and icons, and draws the Android and iOS icons too
once the app has those platforms.

## Tests

`apps/sentinel/test/app_test.dart` drives the whole app over the fake:
the shell at phone and laptop size, every destination in English and
French, light and dark; the door; Watch's mark, queue, inbox and run;
proving a domain; a member refused a wider probe policy and a probing
check; triage that never offers `resolved`; risk-accepts; Vigil's suggestions (asked once then the review queue approved from one card, declined in French and dark, a risk-accept only on Look now); Intel's order;
the ledger and assessments; attestations; settings, the team, the scan
ceiling, the last owner and deleting the organization; Vigil on every
page, a crisis message reaching no model, a proposal waiting on Watch, a
conversation kept on this device, and where Vigil thinks.
sync-conflict acceptance and reapplication, each behind its confirmation in
English and French. `packages/dutiva_l10n/test/sentinel_test.dart` checks the catalogue: both
languages, the same placeholders, no emoji, no unhedged claim, and words
for every refusal the core names.

## Android and iOS

Android store ID: `ca.dutiva.sentinel`. Product mark: lantern
(`tool/brand_icons.py sentinel`). See [shared native packaging](Architecture.md#shared-native-packaging)
for the common build, signing, backup, icon and launch-screen rules. See [shared background sync and suggestions](Sync.md#background-sync-and-suggestions)
for the settings and privacy rules. Product-specific evidence follows. Sentinel's backend project is live; a server-backed
closed look still needs an end-to-end signed-in device run.
