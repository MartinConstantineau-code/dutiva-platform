# ADR-0037 integration handoff — managed protection

**Status:** Engineering reference contracts plus an inert backend authority
boundary, not a released managed-protection capability. Platform MR !146 was
the original foundation; canonical decision
[ADR-0037](../archive/adr/0037-sentinel-managed-protection.md). See the
[validation history](0037-sentinel-management-foundation.md). Do not enable
managed execution from this boundary.

## Evidence at consolidation

- Platform source branch: `engineering/sentinel-managed-protection-foundation`.
- Backend: `dutiva-canada/cyber-security`; baseline main
  `9600b2c4782e225de75c1690ec13abe2861c8165060d129401782eb17b6c50f5`.
- 64 Python fixture tests, 47 distinct Node fixture/service tests, two
  actual isolated namespace tests passed locally (113 total).
- Strict native gate failed as intended: one actual nftables test was
  skipped for missing tooling. Twelve Rust tests are unexecuted.
- At consolidation, four PostgreSQL migration candidates and four SQL test
  scripts were unexecuted. No Deno endpoint or real device service has been run.
- GitLab shared CI reports ci_quota_exceeded; backend connector has no
  write permission. No backend changes, native protections, production
  device enrollment or deployment were performed.
- The backend AGENTS and product specs still retain the old detection-only
  wording; update only the managed protection path in accordance with
  ADR-0037. Preserve existing probe and Vigil autonomy restrictions.


## 2026-12-14 implementation update

The inert SQL candidates have been reconciled into this repository's
`backends/sentinel` chain as migrations 0015–0020. Migration 0015's corrupted
key-binding alteration was repaired; public RPCs now follow Sentinel's
security-invoker wrapper/private implementation boundary; authenticated
owners/admins issue/revoke grants, the grantee creates exact digest-bound
plans, and authenticated owners/admins approve/withdraw them. The broad
service role cannot directly insert or rewrite managed authority records or
consume proof-bearing invitations. Disposable PostgreSQL 18 validation passed the full Sentinel suite, including
`managed_protection_test.sql`, and `managed_race.sh` passed an eight-session
one-use invitation race plus concurrent grant revocation/plan creation.

At that stage this was still not a managed-protection capability: there was
no trusted enrollment endpoint, TLS/rate-limit boundary, dedicated scoped
database principal, typed immutable policy registry, actual operation
parameters, signer registry, dispatch/execution recheck, device agent or
native adapter. The remaining gates below continue to apply and are narrowed
only where later updates say so.

## 2026-12-15 command-admission boundary update

Migration 0024 adds the still-inert database half of signed command handling:
a customer-controlled emergency stop, immutable proof-bound command
reservations, immutable receipt evidence, one command per approved plan,
the reference protocol's five-minute command-lifetime cap, whole-second
canonical timestamps, signer-fingerprint replay binding, enrolled-device
receipt-key binding, enrollment-wide nonce uniqueness, exact retry
reconciliation and terminal-outcome protection. Receipt rows store only the
signed device report; independent verification remains separate evidence. SQL does not verify Ed25519; a future dedicated
verifier must validate the exact canonical envelope and signature before
calling admission. No client, authenticated member or broad service role can
admit commands or record receipts, and no current API principal has those
grants.

A follow-up reproduction exposed a rebinding defect in the first admission
boundary: because the RPC accepted only a plan plus opaque digest/signature
artifacts, artifacts representing approval A could be admitted while the
caller named independently approved plan B. In disposable PostgreSQL 18 the
pre-fix probe returned `VULNERABLE: approval-A command artifacts admitted
against plan B`. The corrected RPC now receives every signed authority field
(asset, enrollment, actor, grant, approval, capability, policy version and
parameters digest) and compares them with the server's immutable plan and
approval inside the admission transaction. The post-fix probe returns
`REFUSED: approval-A command artifacts rejected against plan B` and
`ADMITTED: exact plan-B envelope`; final-state regressions cover cross-plan
rebinding and actor/capability/parameters mismatches. This does not verify a
signature by itself: the future trusted verifier must still validate the
canonical bytes, signer registry state and Ed25519 signature before calling
the narrowed RPC.

### 2026-12-15 signer trust-anchor update

A further reproduction showed that the narrowed RPC still admitted an exact
plan envelope carrying an arbitrary signer fingerprint because no signer
registry existed (`VULNERABLE: unregistered signer fingerprint admitted for
exact plan-B envelope`). Migration 0024 now creates
`sentinel_managed_signer_keys`: tenant-scoped key IDs, public Ed25519 keys
only, SHA-256 fingerprint binding and global fingerprint uniqueness so one
key cannot be quietly reused across tenants or identities. `revoked_at`
supports rotation and compromised-key withdrawal; private-key custody,
provisioning and rotation scheduling remain outside the database and are
still unresolved operational gates.

The migration also creates the no-login `sentinel_command_verifier` database
role for the future endpoint. That role can call only the exact active-signer
lookup, command admission and receipt recording RPCs; it has no managed-table
privileges and cannot scan the registry. Command admission now carries the
signed `key_id`, locks the tenant/key row, compares its fingerprint, stores
the key identity in the immutable reservation, includes it in exact retry
reconciliation and fails closed for unknown, mismatched or revoked anchors.
SQL still cannot validate Ed25519; the endpoint must verify canonical bytes,
payload digest, freshness and signature before calling admission.

Disposable PostgreSQL 18 final-state regressions pass for fingerprint/key
binding, duplicate-anchor refusal, exact verifier lookup without table scan,
unknown/mismatched/revoked signer refusal, verifier-principal admission and
exact retry, revocation superseding even an exact retry, and a rotation
successor admitting after its predecessor is revoked. The concurrent
authority race still passes. Live disposable PostgREST 14.1 validation with a
synthetic `sentinel_command_verifier` JWT returned exactly the active rotation
signer, returned no row for a revoked signer, refused registry table scanning
with 403 and refused the same lookup under an `authenticated` JWT with 403.
The post-fix probe now reports `REFUSED: unregistered signer rejected` while
the exact registered plan-B envelope is admitted. At that point no verifier
endpoint existed; the inert source implementation is described below. There is
still no deployed verifier credential/JWT, provisioning service, dispatch
service, executor or production migration.

### 2026-12-15 canonical command verifier update

`backends/sentinel/supabase/functions/_shared/managedCommand.ts` now
implements the reference command envelope in the backend runtime: exact
schema/field order, ASCII LF-delimited `DUTIVA-SENTINEL-COMMAND-V1` bytes,
positive integer timestamps, the five-minute maximum lifetime, capability
allow-listing, exact payload SHA-256 binding, Ed25519 verification and the
SHA-256 command digest admission stores. Deno validation passes the fixed
Node/Python interoperability vector, canonical ordering independent of object
insertion order, tampering in every signed field, wrong payload/key/signature,
half-open freshness, malformed schema/hex/input carriers and the explicit
reminder that successful verification is not replay protection. When this
library landed there was still no endpoint; the inert endpoint implementation
below adds caller authentication and a limited local ceiling, but typed
operation validation, production transport/rate limiting, dispatch and
execution remain absent.

### 2026-12-15 canonical receipt verifier update

`backends/sentinel/supabase/functions/_shared/managedReceipt.ts` now defines
and verifies the canonical device-receipt envelope as ASCII LF-delimited
`DUTIVA-SENTINEL-RECEIPT-V1` bytes in exact field order: receipt, tenant,
command, asset, enrollment, one-use nonce, outcome and integer receipted-at
second. The backend verifier returns the SHA-256 digest that migration 0024
stores, while `tool/sentinel_receipt_contract.test.mjs` pins the independent
Node reference vector. Deno and Node validation pass the same public key,
signature, canonical bytes and digest; cover insertion-order canonicalization,
tampering in every signed field, wrong keys/signatures, malformed schema and
hex carriers; and repeat verification to demonstrate that a valid signature is
not replay protection. `tool/sentinel_validate.sh node` now also runs the
previously omitted command contract. A signed receipt remains device-reported
evidence only, never independent verification. When that library landed there
was still no device endpoint, enrollment key lookup service, receipt submission
API, dispatch or executor.

### 2026-12-15 internal command-admission endpoint update

`sentinel-managed-command` now implements the internal command admission
reference endpoint without enabling dispatch or execution. It requires the
internal caller secret in `SENTINEL_COMMAND_SECRET` using constant-time
comparison, a configured positive `SENTINEL_COMMAND_RATE_LIMIT_PER_MINUTE`
ceiling, a bounded streaming
request body, exact transport fields, lowercase canonical UUID text and at
most 32 KiB of hex-encoded operation payload. It rejects malformed canonical
envelopes before any database call, uses `SENTINEL_COMMAND_VERIFIER_JWT` only
through the narrow `sentinel_command_verifier` PostgREST role, checks the
registered signer fingerprint against its public key, verifies payload digest,
canonical bytes, freshness and Ed25519 signature, then calls migration 0024's
admission RPC. `plan_id` is only a routing hint: it is not signed, but the
unique signed approval identifies one plan and SQL compares the whole immutable
authority chain before reserving anything. The endpoint derives the admission
nonce from the command digest, so a lost-response retry of the same signed
command is exact rather than a new reservation attempt.

Deno regression coverage passes exact verifier-role RPC arguments, wrong or
missing caller secrets before database access, malformed schemas/UUIDs/extra
fields/oversized payloads, wrong payload/key/signature, unknown signers, SQL
refusal, malformed database success and the instance-local request ceiling.
Live disposable validation ran the actual Deno HTTP process against
PostgreSQL 18 and PostgREST 14.1 with a synthetic verifier JWT: a valid signed
command returned `200`, four concurrent exact retries each returned the same
command again, a tampered payload returned `422`, a wrong internal secret
returned `403`, and exactly one command row stored the deterministic
nonce/command digest. This is
still not a production trusted endpoint: the shared secret and verifier JWT
have no production provisioning or rotation path, transport deployment is
unverified, the per-instance ceiling was not yet a distributed rate limit or
rollout budget, operation payloads are opaque until the typed policy registry
exists,
and signer private-key custody is unresolved. It was not deployed.


### 2026-12-15 device receipt-verification endpoint update

Migration 0025 adds only a narrow `sentinel_managed_receipt_device_key` lookup:
given one tenant and admitted command, the no-login verifier role receives the
enrolled public device key and fingerprint without table scan rights. The
lookup deliberately does not filter enrollment currency, because SQL receipt
admission is authoritative and an exact already recorded retry may reconcile
after later revocation without adding a fact.

`sentinel-managed-receipt` now implements the device receipt reference
endpoint without executing or verifying host state. It has no member JWT or
shared device secret: the receipt's canonical Ed25519 signature is the caller
proof. It applies a configured positive
`SENTINEL_RECEIPT_RATE_LIMIT_PER_MINUTE` instance-local ceiling before reading
another body, bounds request and RPC response bytes, requires exact transport
fields, lowercase canonical UUID text, canonical schema and lowercase signature
hex, rejects impossible future receipt timestamps before lookup or date
conversion, looks up the exact enrolled key through the verifier role, checks
the key fingerprint binding, verifies the canonical device signature, then calls
migration 0024's receipt RPC with the signed nonce, digest, outcome, receipted
time and device fingerprint. The stored receipt remains evidence attributed to
that device key only, never independent verification.

Before implementation, disposable PostgreSQL 18/PostgREST 14.1 returned
`404/PGRST202` for `sentinel_managed_receipt_device_key`: no lookup existed.
After migration, the complete Sentinel SQL suite passed the new privilege and
lookup regressions. Deno endpoint coverage passes exact verifier-role RPC
arguments; malformed schemas, uppercase UUIDs, extras, unknown outcomes,
signature carrier errors and out-of-range future timestamps before lookup;
signed-field tampering; wrong keys; unknown commands; SQL refusal; malformed
database success; verifier outage;
and the instance-local ceiling. Live disposable validation first admitted a
real signed command through the actual command endpoint, then ran the actual
receipt endpoint against PostgreSQL 18/PostgREST 14.1: the first signed
`partial` receipt returned `200`; four concurrent exact retries returned the
same receipt; tampered-outcome, wrong-key and unknown-command submissions
returned `422`; exactly one receipt row stored the signed nonce/digest; after
enrollment revocation the exact retry still reconciled with `200` while a new
validly signed terminal receipt was refused with `422`. This validates evidence
admission only. At that point no production deployment, distributed public-edge
rate limit, device provisioning, dispatch service, executor, native adapter,
production migration or permission to change a device existed.

### 2026-12-15 receipt-verifier privilege-separation update

A follow-up privilege reproduction showed that the receipt endpoint's database
credential was the command verifier itself: that one principal could admit
commands, look up command signers and record receipts (`t/t/t`). Migration
0028 now creates the no-login `sentinel_receipt_verifier` role, grants it only
the enrolled-device key lookup and receipt recording RPCs, and removes receipt
authority from `sentinel_command_verifier`. The endpoint uses a distinct
`SENTINEL_RECEIPT_VERIFIER_JWT`; command admission and signer lookup remain
with the separate command verifier.

Disposable PostgreSQL 18 final-state regressions pass the exact split: the
receipt verifier cannot admit commands or look up signers, the command
verifier cannot record receipts or look up receipt device keys, and neither
role has managed-table scan privileges. The post-fix probe reports
`receipt_credential_can_admit_commands: f`,
`receipt_credential_can_lookup_signers: f`,
`receipt_credential_can_record_receipts: t` and
`command_credential_can_record_receipts: f`. Live disposable validation runs
the receipt endpoint with the command verifier JWT deliberately absent: the
first signed receipt returns `200`, four concurrent exact retries reconcile,
tampered/wrong-key/unknown-command submissions return `422`, exactly one row
is stored, and post-revocation exact retry/new evidence behavior remains
`200`/`422`. No production credential, deployment, dispatch or execution
exists.

### 2026-12-15 trusted enrollment-verification prerequisite update

Before the database fix, a reproduced lost-response enrollment retry returned
`retry_lost: true`: the first consumption created enrollment
`4228fdfc-47cc-4d63-a57e-0faff57894e5`, while the exact retry returned no
identity because the one-use invitation was already consumed. Migration 0026
now binds every new enrollment to the exact `(organization, asset,
invitation)` that created it, keeps exact retry reconciliation ahead of
new-fact currency checks, and creates the no-login
`sentinel_enrollment_verifier` database role. That role can call only the
proof-bearing consumption RPC; it has no invitation/enrollment table
privileges, cannot create invitations, and is separate from the command
verifier. Disposable PostgreSQL 18 final-state tests pass exact retry,
conflicting-key refusal, invitation binding, and exact reconciliation after
expiry, asset archival, issuer offboarding or organization-deletion marking,
plus role/schema privileges.

`sentinel-managed-enrollment` now implements the non-deployed reference
enrollment endpoint. It accepts only the exact V2 transport fields
`organization`, `asset`, `invitation`, `token`, `publicKeyHex` and
`signatureHex`; bounds request/RPC bytes; applies a configured positive
`SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE` instance-local ceiling (before
the distributed-ceiling update below); validates
lowercase UUID/hex carriers; verifies the canonical
`DUTIVA-SENTINEL-ENROLLMENT-V2` Ed25519 proof over the exact tenant, asset,
invitation, rehashed key fingerprint and SHA-256 token digest; then consumes
through `SENTINEL_ENROLLMENT_VERIFIER_JWT`. It stores no private key and logs
no token or digest. Enrollment remains inert identity material: it grants no
execution, data access, device control or production connectivity.

Live disposable validation ran the actual Deno HTTP endpoint against
PostgreSQL 18/PostgREST 14.1. A real administrator-issued invitation enrolled
a device key with `200`; four concurrent exact retries returned the same
enrollment; a substituted token and a conflicting device key returned `422`;
the exact retry still reconciled after invitation expiry; exactly one
enrollment row stored the exact public key, fingerprint and invitation id.
The first live run exposed that the new verifier role lacked
`USAGE` on `sentinel_private` (`403 permission denied for schema
sentinel_private`); migration 0026 was corrected and the final-state privilege
regression now covers it. Node and Deno share one fixed seed-12 cross-runtime
proof vector. This is not production endpoint evidence: TLS termination,
deployment configuration, credential provisioning/rotation, production
edge/WAF/rate-budget policy, device provisioning/renewal/offboarding, dispatch,
execution and production migration remained absent at that point. It was not
deployed.

### 2026-12-15 exact operation-parameter persistence update

A live command-admission reproduction exposed that the verifier could validate
an exact signed payload while the database retained only its digest: payload
`{"fixture":"firewall-live"}` was admitted with `200`, but no plan column
could recover the operation bytes (`payload_recoverable: false`). Migration
0027 stored the then-opaque exact parameter bytes on the managed plan by
rehashing them inside plan creation, rejecting malformed/oversized/mismatched
payload and digest pairs, and enforcing the same SHA-256 binding in the table
itself. Because digest-only rows cannot be backfilled with bytes that were
never stored, the migration refuses to proceed if any pre-existing managed
plan is present; this branch has no production migration or production rows.
A disposable pre-0027 chain carrying one digest-only plan was validated to
fail with `digest-only managed plans cannot be migrated without their exact
parameters` rather than silently continuing.

Disposable PostgreSQL 18 final-state regressions cover malformed hex,
digest/payload mismatch, oversized payload refusal, exact stored bytes, digest
binding and verifier/service-role privilege separation. The concurrent managed
authority race still passes. Live disposable PostgreSQL 18/PostgREST 14.1/Deno
validation creates a parameter-bearing plan through the actual RPC, stores and
reads back the exact hex bytes, admits a valid signed command with `200`,
reconciles four concurrent exact retries, refuses a tampered payload with
`422`, and keeps exactly one command row. At that point the bytes remained
opaque; migration 0029's typed registry follows below and still does not
create a dispatch service, executor, production deployment or production
migration.

### 2026-12-15 immutable laboratory parameter-schema update

A focused reproduction then showed that migration 0027 still accepted arbitrary
opaque bytes as a host-firewall plan: a digest-matched 32-byte payload with no
operation meaning returned a plan (`untyped_payload_accepted: t`). Migration
0029 now adds `sentinel_managed_policy_definitions`, an immutable product-side
registry with no runtime table access and update/delete/truncate refusal. Its
only entry is `host_firewall` policy version 1, bound to the disposable native
laboratory's narrow loopback service-drop format. This is a validated schema
contract only; it is not a production firewall policy, adapter release or
execution authority.

The first format is canonical LF-delimited ASCII rather than JSON, so duplicate
object keys and parser-specific object ordering cannot reinterpret the exact
bytes. It fixes the schema line, operation line, field order and trailing LF;
`service_port` and `management_port` must be decimal without leading zeroes,
in range and distinct. Plan creation derives capability and policy version
from the current server grant, validates the exact stored bytes against that
current registry entry, and the managed-plan table trigger applies the same
check to privileged fixture/migration writes. Grants for undefined capability
or policy versions now fail closed. Existing pre-0029 plans whose exact bytes
cannot validate are not reinterpreted: migration 0029 refuses to proceed with
`untyped managed plan parameters cannot be migrated`.

Disposable PostgreSQL 18 regressions pass for the pre-fix opaque payload
(`untyped_payload_accepted: f` after the correction), empty/non-UTF-8 bytes,
missing trailing LF, extra or reordered fields, noncanonical numeric spelling,
out-of-range/equal ports, unknown registry versions, registry immutability and
direct table insertion of untyped bytes. Valid exact bytes still round-trip
through plan creation. A disposable pre-0029 chain carrying one untyped plan
was validated to fail migration rather than silently continuing. The managed
authority race still passes, and live PostgreSQL 18/PostgREST 14.1/Deno command
and receipt endpoint validation still passes with valid typed parameter bytes:
the actual create-plan RPC stores valid bytes and returns SQL null for a
digest-matched opaque payload, while command first/retry `200/200`, tampered
`422`, four concurrent exact retries,
exactly one command; receipt first `200`, four concurrent exact retries,
tampered/wrong-key/unknown-command `422`, exactly one receipt, and
post-revocation exact/new behavior `200/422`. Final validation for this slice
passed Sentinel SQL, Deno typecheck and tests (`50 passed (37 steps), 0
failed`), Python `64/64`, Node `58/58`, strict native laboratory `8/8`, backend
integrity `952/952`, Rust aggregate `1115 passed / 0 failed / 17 ignored`, and
the complete `tool/gates.sh`. No production operation schema, adapter release,
delegation semantics, dispatch service, executor, production migration or
deployment exists.

### 2026-12-15 distributed verifier-ceiling update

A focused reproduction then exposed that the verifier endpoints'
instance-local ceilings reset with the verifier process. With the enrollment
limit set to one, a proof-invalid request returned `422` before an edge
restart and the same request after the restart again returned `422`; a
distributed ceiling should have refused the second request before proof
validation. Migration 0030 adds atomic database-backed fixed-minute counters
with independent enrollment, command and receipt buckets. Each verifier
endpoint keeps its instance-local prefilter, then counts each locally admitted
attempt through its own role-scoped RPC; any transport, SQL or malformed
counter result fails closed. These are only shared defensive ceilings, not
production rollout budgets, WAF rules or deployment decisions.

Disposable PostgreSQL 18 regressions pass for role/table least privilege,
bucket-pinned private implementation grants, first/second/refused-third
requests in one minute, independent command and receipt buckets, no counter
rewrite after a refused over-limit request, the next minute's independent
window, unknown-bucket and null/zero failure, and
an eight-session race in which exactly three of eight concurrent enrollment
requests were allowed with the stored count exactly three. Live disposable
PostgreSQL/PostgREST/Deno validation reproduced the corrected boundary: the
first proof-invalid enrollment request returned `422`, while the same request
after an edge-process restart returned `429` (`rate_limited`). The full
enrollment flow still passes with four concurrent exact enrollments
reconciling to one stored enrollment, wrong-token/conflicting-key refusal and
exact retry after expiry. The command endpoint still passes first/exact retry
`200/200`, tampered `422`, wrong-secret `403`, typed-parameter refusal and
four concurrent exact retries with one stored command; the receipt endpoint
still passes first `200`, tampered/wrong-key/unknown-command `422`, four
concurrent exact retries with one stored receipt and post-revocation
`200/422` exact/new behavior. The ceilings count requests, including exact
retries; they are not permission, identity or proof validation. Production
TLS/WAF/rate-budget configuration, credential provisioning/rotation,
deployment, device rotation/cancellation/recovery/offboarding, dispatch and
execution remain absent.

### 2026-12-15 enrollment-renewal lifecycle prerequisite

A pre-fix probe of the migrated database found no renewal evidence table; its
hypothetical challenge/commit RPC probes were also absent
(`renewal_rpc_exists: f`, `renewal_commit_exists: f`) while two active
enrollments existed. Enrollments therefore had only their original 30-day
lifetime: a continuing device could not prove possession of its current key
and renew the same enrollment identity, so expiry forced a replacement
enrollment and broke the authority chain anchored to the old enrollment id.

Migration 0031 adds immutable `sentinel_managed_enrollment_renewals` evidence
and an atomic guarded renewal RPC. The correction deliberately uses a
device-signed short-lived envelope rather than a server challenge. The new
non-deployed
`sentinel-managed-enrollment-renewal` endpoint accepts only an exact envelope,
public key and signature. It verifies the canonical ASCII LF-delimited
`DUTIVA-SENTINEL-ENROLLMENT-RENEWAL-V1` envelope over `renewal_id`,
`tenant_id`, `asset_id`, `enrollment_id`, `key_fingerprint`, `issued_at` and
`expires_at`; enforces lowercase UUID/hex carriers, whole-second positive
lifetime bounded to five minutes, key-fingerprint binding and Ed25519; then
passes every signed fact through the dedicated enrollment verifier principal.
SQL enforces freshness for first admission, compares the fingerprint with the
enrolled key, revalidates current organization/asset/enrollment state and
revocation, consumes the signed renewal identity/digest, stores the signature
evidence and extends the same enrollment to at least 30 days from admission in
one transaction without shortening a longer existing lifetime. Exact already
recorded retries return the original renewal id and `renewed_through` without
extending again, even after proof expiry or later revocation; conflicting
reuse is never success. Renewal is identity maintenance only and does not
authorize dispatch, execution, data access or a device change.

Disposable PostgreSQL 18 regressions pass for table/function least privilege,
wrong-key, zero-lifetime and future-issued refusal, first admission, exact retry without a
second extension, evidence/lifetime agreement, conflicting identity reuse,
post-expiry/post-revocation exact reconciliation, preservation of a longer
existing lifetime and new-proof refusal. An eight-session race of one exact
renewal produced eight identical outcomes and one row. Deno and Node share the fixed seed-12 cross-runtime vector
(`renewalDigest` `8676b77030cebfc779732052dfd7d36aae0fad30304e78a1cc41531223ae356e`)
and cover substitutions, malformed shape, oversized lifetime and freshness
boundaries. Sentinel Deno validation is now `52 passed (51 steps), 0 failed`.
Live disposable PostgreSQL 18 + PostgREST 14.1 + actual Deno validation
enrolled a real proof-bearing device through the existing endpoint, renewed it
with first `200`, reconciled four concurrent exact retries to identical
responses and one row, returned `422` for tampered/wrong-key/expired proofs,
kept exact retry `200` after revocation and refused a new post-revocation
proof with `422`. Device cancellation, recovery, offboarding beyond
the existing administrative withdrawal, deployment, credential provisioning,
dispatch and execution remain absent.

### 2026-12-15 administrator-authorized enrollment-key rotation prerequisite

A pre-fix probe reproduced the missing boundary: neither rotation-invitation
nor rotation-commit RPC existed (`rotation_invite_rpc_exists: f`,
`rotation_commit_rpc_exists: f`), the rotation evidence relation was absent,
and active enrollments had no administrator-authorized way to replace a device
key while preserving the enrollment identity. Without that boundary, routine
key replacement would force a new enrollment and break the authority chain, or
worse encourage reuse of a retired key.

Migration 0032 adds digested one-use rotation invitations and immutable
`sentinel_managed_enrollment_key_rotations` evidence. Only an authenticated
owner/admin can request an invitation for a current enrollment; requesting a
replacement withdraws prior outstanding invitations, and enrollment withdrawal
also withdraws them. The non-deployed
`sentinel-managed-enrollment-rotation` endpoint verifies the canonical ASCII
LF-delimited `DUTIVA-SENTINEL-ENROLLMENT-ROTATION-V1` envelope over rotation,
tenant, asset, enrollment, invitation, old/new key fingerprints, invitation
token digest and integer timestamps. It requires a positive whole-second
lifetime no longer than five minutes, validates the plaintext invitation token
only as a digest, binds both public keys to their fingerprints and verifies
both the current/old-key and replacement/new-key Ed25519 signatures before
calling SQL through the enrollment verifier principal.

SQL remains the stateful authority. It compares the current enrollment key,
invitation digest and exact immutable facts; enforces first-use proof and
invitation freshness; revalidates organization, asset, enrollment, revocation
and issuer administrator state; refuses key reuse from active enrollments or
rotation history; consumes the invitation; installs the replacement key; and
stores evidence in one transaction. Exact already recorded retries reconcile
without rotating twice, even after proof expiry or later enrollment
revocation, while conflicting reuse and retired-key reintroduction are never
success. Rotation preserves enrollment identity only: it is not compromise
recovery, cancellation, offboarding, dispatch, execution or data access.

Disposable PostgreSQL 18 regressions pass for least privilege, wrong token,
wrong current key, future proof, admission, exact retry, immutable evidence,
conflicting rotation identity, retired-key reintroduction, exact retry after
proof expiry, never-admitted expired proof, exact reconciliation after
enrollment withdrawal and withdrawal of outstanding invitations. An
eight-session exact-rotation race produced eight identical outcomes, one row
and the replacement current key. Deno and Node share the fixed cross-runtime
vector (`rotationDigest`
`003bbc9f9b720b16f569e9958cbdb478d68dbdf37f8ac273e83bb58eebc52b23`) and cover
token/key/signature/field substitution, malformed shape, oversized lifetime
and freshness boundaries. Live disposable PostgreSQL 18 + PostgREST 14.1 +
actual Deno validation enrolled a real seed-12 device, rotated it to seed-13
with first `200`, reconciled four concurrent exact retries, refused tampered,
wrong-token, wrong-key and rotate-back requests with `422`, kept exact retry
`200` after revocation, refused a new post-revocation rotation with `422`,
and stored exactly one rotation. A subsequent canonical renewal signed by
the replacement seed-13 key returned `200` and stored one renewal, confirming
that rotation preserves the enrollment's identity-maintenance chain. Device
cancellation, compromise recovery, offboarding beyond administrative
withdrawal, deployment, credential provisioning/rotation, dispatch and
execution remain absent.

### 2026-12-15 managed invitation-cancellation prerequisite

A pre-fix probe reproduced the gap: neither cancellation RPC existed
(`withdraw_invite_rpc_exists: f`,
`withdraw_rotation_invite_rpc_exists: f`), neither invitation table had a
`withdrawn_by` column, and a newly issued enrollment invitation remained
outstanding with no least-privilege way to cancel it except replacement or
withdrawing an enrollment. Replacement is not cancellation semantics, and
enrollment withdrawal is disproportionate when only an unused invitation must
be withdrawn.

Migration 0033 adds first-withdrawal actor evidence and explicit
security-invoker cancellation RPCs for enrollment and rotation invitations.
Only a current owner/admin may cancel. The functions lock organization, asset,
enrollment where applicable and invitation in order; consumed invitations
cannot be cancelled; an already withdrawn invitation returns success without
rewriting the first withdrawal actor or timestamp, making lost-response
retries safe. Replacement invitations and enrollment withdrawal now record
the administrator who caused their automatic withdrawals. Cancellation only
reduces unused invitation authority: it is not device uninstall, enrollment
withdrawal, command cancellation, compromise recovery, dispatch or execution.

The same migration corrects a newly confirmed erasure defect in the rotation
slice. Replaying the committed chain through migration 0032 with an outstanding
rotation invitation showed verified account erasure succeeding while
`rotation_inviter_left_after_erasure` remained `1`: rotation invitation
`issued_by` values were neither pseudonymized nor covered by the completeness
check. Account erasure now pseudonymizes rotation invitation issuers plus
enrollment/rotation invitation withdrawal actors, locks the rotation invitation
table and verifies none of those fields still names the erased member.

Disposable PostgreSQL 18 regressions pass for function least privilege,
ordinary-member/foreign refusal, administrator cancellation, retry without
rewriting evidence, consumed-invitation cancellation refusal,
cancelled-enrollment-invitation consumption refusal,
replacement-withdrawal actor evidence, cancelled-rotation-invitation admission
refusal, enrollment-withdrawal actor evidence and erasure pseudonymization.
Concurrent races pass with four identical successful cancellation outcomes and
one first-withdrawal record for each invitation kind. Live disposable
PostgreSQL 18 + PostgREST 14.1 validation issued real RPC invitations with an
authenticated owner JWT, returned `false` for an ordinary member, `true` for
owner cancellation and retry, preserved the owner as `withdrawn_by`, refused
consumption of the cancelled enrollment invitation, and refused rotation
admission after rotation-invitation cancellation. At that point, command
cancellation, device recovery/offboarding, deployment, dispatch and execution
remained absent.

### 2026-12-15 inert command-cancellation evidence prerequisite

A pre-fix probe reproduced the missing boundary: `cancel_command_rpc_exists: 0`
and `cancellation_table_exists: 0` despite three admitted fixture commands, and
calling `public.sentinel_managed_cancel_command(uuid,uuid)` failed with
`function ... does not exist`. There was therefore no authoritative way even to
record that an administrator had cancelled an admitted but nonterminal command.
Replacement approval or revocation is not command cancellation semantics, and
deleting evidence would be audit corruption.

Migration 0034 adds immutable tenant-scoped cancellation evidence for admitted
commands and a narrow security-invoker owner/admin RPC. The function locks the
organization, asset, enrollment and command in order, requires a current
owner/admin, treats an existing cancellation as the same final state without
rewriting its first actor/timestamp, refuses cancellation after a terminal
`refused`/`succeeded`/`failed` outcome, and records cancellation for
nonterminal `partial`/`unknown` states. Cancellation is only
authority-reduction evidence for a future dispatcher. It is not proof that a
device stopped, that in-flight effects were rolled back, dispatch, execution
or data access. Consequently, truthful terminal receipt evidence remains
admissible after cancellation; hiding it would make the audit less accurate.
The same migration extends verified account erasure so command-cancellation
actors are pseudonymized and covered by the completeness check.

Disposable PostgreSQL 18 regressions pass for least privilege,
ordinary-member/foreign refusal, administrator cancellation, retry without
rewriting evidence, one final-state row, exact unknown-outcome retry,
terminal-first cancellation refusal, terminal receipt evidence after
cancellation and erasure pseudonymization. Concurrent cancellation races pass
with four identical successful outcomes and one first-cancellation row. Live
disposable PostgreSQL 18 + PostgREST 14.1 validation returned `false` for an
ordinary member, `true` with HTTP 200 for owner cancellation and retry,
preserved the owner as `cancelled_by`, recorded a terminal receipt after
cancellation, and returned `false` when cancellation was first attempted after
a terminal outcome. Dispatcher enforcement, rollout budgets, device execution,
production deployment and merge remained absent at that point.

### 2026-12-15 atomic first-dispatch claim prerequisite

A pre-fix probe reproduced the missing boundary: `dispatch_rpc_exists: 0`,
`dispatch_table_exists: 0` and `dispatcher_role_exists: 0`; setting the
dedicated role failed and calling `public.sentinel_managed_begin_dispatch`
failed because the function did not exist. Command admission and cancellation
therefore had no atomic handoff that a future dispatcher could use without a
time-of-check/time-of-use gap.

Migration 0035 adds a dedicated no-login `sentinel_dispatcher` principal,
immutable first-dispatch claim evidence and the guarded
`sentinel_managed_begin_dispatch(uuid,uuid)` RPC. The dispatcher cannot admit
commands, record receipts, enroll devices, cancel commands, inspect signer
anchors or scan managed tables. Its only new authority is this claim boundary.
The function locks the authority chain in parent-to-child order, revalidates
organization deletion/pause, asset state, enrollment/grant/plan/approval
currency, revocation/withdrawal, signer-anchor currency, current owner/admin
personnel, command expiry, cancellation and receipt absence inside the same
transaction as the claim insert. `claimed` records the first reservation;
`already_claimed` reconciles a lost response without adding a fact, even after
later revocation or expiry; `refused` adds no fact. Any existing receipt,
including nonterminal `partial`/`unknown`, blocks a new automatic claim until
an explicit reconciliation design exists. The migration deliberately does not
invent that reconciliation policy.

A claim is not network dispatch, device execution, data access, device
stop/rollback or production connectivity. Cancellation after a valid claim is
still truthful authority-reduction evidence but cannot undo possible in-flight
effects. The claim boundary also does not implement rollout budgets,
accepted/refused-action audit, an actual dispatcher service or the separate
immediately-before-execution recheck.

Disposable PostgreSQL 18 regressions pass for dispatcher least privilege,
refusal of cancelled commands, refusal of partial/unknown-outcome commands,
signer-revocation refusal, emergency-stop refusal, first claim, exact retry,
single-row evidence and exact reconciliation after later grant revocation.
Concurrent validation passes with six dispatcher sessions producing exactly
one `claimed`, five `already_claimed` outcomes and one claim row. Live
disposable PostgreSQL 18 + PostgREST 14.1 validation returned HTTP 403 for an
ordinary member, `claimed` then `already_claimed` for the dispatcher JWT,
stored one row, and returned `refused` for both a cancelled command and an
unknown-outcome command. Deployment, production dispatcher credentials,
network dispatch, execution and merge remained absent at that point.

### 2026-12-15 dispatcher-only pre-execution recheck prerequisite

A pre-fix probe reproduced the missing boundary:
`execution_recheck_rpc_exists: 0`, and calling
`public.sentinel_managed_recheck_execution(uuid,uuid)` as the dispatcher failed
because the function did not exist. A first claim alone could not satisfy the
ADR's separate requirement to revalidate authority immediately before execution.

Migration 0036 factors claim-time authority validation into one internal SQL
implementation, preserves migration 0035's exact claim retry semantics, and
adds the dispatcher-only `sentinel_managed_recheck_execution(uuid,uuid)` RPC.
The shared helper is not directly executable by the dispatcher. Rechecking an
unclaimed command returns `refused`; a currently authorized claimed command
returns `ready`; cancellation, emergency stop, grant revocation, signer loss,
expiry or any receipt outcome returns `refused`. `ready` is only a serialized
database check at that instant. It is not network dispatch, execution, device
effect, rollback or production connectivity, and it does not remove the need
for a real dispatcher to call it immediately before execution.

Disposable PostgreSQL 18 regressions pass for least privilege, unclaimed
refusal, claimed readiness, emergency-stop refusal and re-evaluation, exact
claim retry reconciliation, cancellation after claim, partial receipt after
claim and grant-revocation refusal. The existing concurrent first-claim race
still passes after the shared-validation refactor. Live disposable PostgreSQL
18 + PostgREST 14.1 validation returned HTTP 403 to an ordinary member for both
dispatcher RPCs, `refused` before claim, `claimed`/`already_claimed`/`ready`
for the dispatcher, and `refused` after cancellation or partial outcome
evidence. Deployment, production dispatcher credentials, network dispatch,
execution and merge remained absent at that point.

### 2026-12-15 exact claimed-work lookup prerequisite

A pre-fix probe reproduced the missing boundary: `dispatch_work_rpc_exists: 0`,
and calling `public.sentinel_managed_dispatch_work(uuid,uuid)` as the
dispatcher failed because the function did not exist. The dispatcher could
claim and recheck a command but had no least-privilege way to obtain the exact
signed work package without broad authority-table access.

Migration 0037 adds the dispatcher-only `sentinel_managed_dispatch_work` RPC.
It reuses the shared current-authority validation, refuses unclaimed,
cancelled, paused, revoked, expired or receipt-bearing commands, and returns
one JSON work package only for a currently authorized claimed command. That
package contains exactly the canonical command envelope fields, command
signature, approved parameter bytes, current enrolled device public key and
signer public key/fingerprint. Asset network identifiers are deliberately
absent because execution-channel routing remains undecided. SQL does not
verify Ed25519; the future dispatcher must still verify the signature and
parameter digest before handing work to any execution channel. The lookup is
not network dispatch, execution, data access or production connectivity.

Disposable PostgreSQL 18 regressions pass for dispatcher least privilege,
unclaimed/cancellation/partial-outcome/emergency-stop/grant-revocation refusal,
exact canonical field reconstruction, exact parameter/signature/key carriage,
whole-second timestamps and the absence of asset routing identifiers. The
managed race still passes. Live disposable PostgreSQL 18 + PostgREST 14.1
validation returned `null` before claim, an exact package after claim, and
`null` after cancellation or partial outcome evidence; ordinary members receive
HTTP 403 from the dispatcher boundaries. Deployment, a production dispatcher,
execution-channel routing, execution and merge remain absent.

### 2026-12-16 inert dispatcher preflight prerequisite

A pre-fix probe reproduced the missing orchestration boundary:
`dispatch_preflight_endpoint_exists: 0` and
`dispatcher_rate_limit_rpc_exists: 0`. Claim, work lookup and recheck RPCs
existed, but no backend caller demonstrated their required ordering or verified
the returned package before rechecking.

Migration 0038 extends the distributed fixed-minute defensive ceilings with an
isolated `dispatcher` bucket and a pinned `sentinel_dispatcher_rate_limit` RPC
for the existing no-login dispatcher principal. It shares the verifier counter
table without sharing allowance across buckets; it is not a production rollout
budget or WAF policy. The source-tree, non-deployed
`sentinel-managed-dispatch` edge endpoint requires its own internal caller
secret, applies instance-local plus database-backed ceilings, accepts exactly
one organization/command pair, calls `begin_dispatch`, accepts `claimed` or
exact-retry `already_claimed`, obtains the exact work package, validates its
schema and key fingerprints, verifies the canonical Ed25519 signature, payload
digest and freshness, then calls `sentinel_managed_recheck_execution` before
answering. A successful response is only
`{status: "verified_at_recheck", command_id}`: it carries no parameters,
signature or device keys and does not mean dispatch, execution or continuing
authority after that instant.

Deno unit tests pass for exact RPC ordering, exact-retry continuation, wrong
caller secret refusal before database access, malformed input, claim/work/
recheck refusals, malformed work shape/key material/signature/payload, database
unavailability and local/distributed rate-limit failure. Fresh PostgreSQL 18
validation passes the new bucket privileges, independent bucket behavior and an
eight-session concurrent dispatcher-rate race with exactly three admissions for
a limit of three. Live disposable PostgreSQL 18 + PostgREST 14.1 + Deno
validation passed with wrong-secret HTTP 403, preflight HTTP 200
`verified_at_recheck` over a real signed package, a post-preflight direct
claim reconciling as `already_claimed`, one claim row, exact work verification,
and cancellation/partial-outcome refusal. Deployment, production dispatcher
credentials, execution-channel routing, a device executor, unknown-outcome
reconciliation, execution and merge remain absent.

### 2026-12-16 dispatcher action audit prerequisite

A pre-fix probe reproduced the missing evidence boundary:
`managed_audit_table_exists: 0` and `dispatch_actions_audited: 0`. Dispatcher
claims, rechecks and work lookups could therefore commit without protected
evidence of the accepted or refused database action.

Migration 0039 adds an append-only hash-chained `sentinel_managed_audit_events`
table for the dispatcher database boundary. Each row carries organization,
optional command, action/outcome, machine-boundary principal, object detail,
timestamp, previous hash and canonical row hash. Direct table and sequence
privileges are revoked from public, member, broad-service, verifier and
dispatcher roles; the dispatcher cannot call the private writer directly.
Update, delete and truncate triggers refuse rewriting. The three dispatcher
RPCs audit `begin_dispatch` as `claimed`, `already_claimed` or `refused`,
`recheck_execution` as `ready` or `refused`, and `dispatch_work` as `returned`
or `refused`; audit failure aborts the privileged action's transaction. These
rows are evidence only. They do not authorize dispatch or prove network
delivery, device execution, stop/rollback, data access or production
connectivity.

Migration 0040 adds bounded read-only audit export RPCs. Tenant owners and
admins can export only their exact organization; a separate no-login
`sentinel_audit_exporter` database principal can use a parallel guarded
service RPC without membership. Neither principal receives table, sequence or
audit-writer privileges. The evidence rows deliberately have no estate foreign
key, so service export can preserve them after cascade deletion. Pages carry
at most 100 rows in sequence order, an exact resume cursor, the hash domain
and every field needed for independent canonical-hash verification. Ordinary
and foreign members, the dispatcher, verifier roles and the broad service role
cannot export.

Fresh disposable PostgreSQL 18 validation passed the exact dispatcher action
order/outcomes for a claimed command, canonical row-hash recomputation,
per-organization previous-hash linkage, machine-boundary actor attribution,
immutability, privilege closure and rollback of a first claim when audit
writing is forced to fail. It also passed owner/admin/export-role parity,
member/foreign refusal, cursor/limit validation, exact page shape, resume-link
evidence, read-only export behavior and service export of audit evidence after
the fixture organization row was deleted. The managed race now also proves that
six concurrent first-dispatch calls produce six audit rows with one `claimed`
and five `already_claimed` outcomes while the organization hash chain remains
linked. Live disposable PostgreSQL 18 + PostgREST 14.1 + Deno validation
passed with exact endpoint/direct-RPC audit order, dispatcher actor
attribution, linked chain evidence, owner/exporter export parity, dispatcher
export refusal and independent Python recomputation of an exported row hash.
Still absent are production archival credentials, scheduling, secure transport
and reviewed retention/purge semantics. Execution-channel routing, a
production dispatcher, unknown-outcome reconciliation, execution and merge
remain absent.

### 2026-12-16 grant administration audit prerequisite

A pre-fix probe after the complete migrated fixture reproduced the missing
non-dispatcher coverage: `grant_issue_audit_rows: 0` and
`grant_revoke_audit_rows: 0` even though the fixture had exercised foreign,
ordinary-member, invalid-policy, accepted, revocation and idempotent-retry
paths.

Migration 0041 expands the audit action/outcome constraint and instruments
the existing grant administration functions themselves, so direct private-RPC
use cannot bypass evidence. Every tenant-scoped refusal is recorded together
with the target asset/enrollment/grant and capability/policy version when
those inputs are present. Successful issuance records the durable grant row;
first revocation is distinguished from an exact `already_revoked` retry. Audit
failure aborts grant revocation in the same transaction. The actor class is
truthful (`tenant_admin`, `tenant_member`, `authenticated_caller` or
`unknown_caller`), while details use membership-row identifiers for
actor/subject attribution and tests prove they do not embed the caller's auth
user UUID. Implementing those assertions exposed a fixture defect: Mia was
still described as an ordinary member after the team-lifecycle test had her
leave, so the managed fixture now restores both Adam's admin membership and
Mia's ordinary membership before exercising managed authorization. The audit
attribution is deliberately minimal and pseudonymous: long-term actor identity
semantics, erasure interaction and retention remain part of the unresolved
privacy decision.

The same migration corrects a verification defect found once details became
non-empty: a decoded JSON object is not the exact PostgreSQL `jsonb::text`
hash preimage. Audit export rows therefore now carry both `detail` and exact
`detail_text`; independent verifiers must use `detail_text` in the canonical
hash preimage.

Fresh disposable PostgreSQL 18 validation passed with exact grant outcome
counts/order, actor-class and membership-reference attribution, evidence-row
references, canonical chain recomputation, export key shape/detail-text
parity, audit-writer rollback of revocation and the complete managed race,
including four concurrent exact revocation retries. Live disposable
PostgreSQL 18 + PostgREST 14.1 validation passed an ordinary-member issue refusal, owner
issuance, first revocation, exact retry, absence of auth user IDs in detail
and independent exported-row hash recomputation.

Still absent is audit coverage for the remaining non-dispatcher managed
actions: review reservation, enrollment invitation, consumption, renewal,
rotation, cancellation and withdrawal; plan creation; emergency pause; command
admission, receipt and cancellation; and erasure-triggering authority changes.
Production archival credentials, scheduling, secure transport and reviewed
retention/purge semantics also remain absent.

### 2026-12-16 managed plan creation audit prerequisite

The pre-fix probe reproduced `create_plan_audit_rows: 0`: the database accepted
or refused managed plan creation without durable evidence in the protected
audit chain.

Migration 0043 instruments the existing creation function. `create_plan`
records `created` or `refused` atomically with authority evaluation and plan
insertion. Details carry membership-row actor/subject references, target
asset/enrollment/grant, exact parameters digest, capability/policy version and
the durable plan evidence row on success; they never embed auth user UUIDs or
raw parameter bytes. A forced audit-writer failure rolls back both the plan
and any partial audit row.

Fresh disposable PostgreSQL 18 validation passed exact outcome counts,
foreign/ordinary-member refusals, actor/subject membership attribution,
target/policy/evidence references, canonical chain/export validation and the
complete managed race. The race now requires every one of six concurrent
creation attempts racing revocation to have exactly one `created` or `refused`
audit row, with created-audit count matching successful responses exactly.
Live disposable PostgreSQL 18 + PostgREST 14.1 validation passed an
ordinary-member refusal, owner creation, exact outcome order/evidence detail
and independent exported-row hash recomputation.

At that point this was mutation evidence, not exact retry reconciliation.
Migration 0044 closes that residual below; the audit row alone must not be
read as idempotency evidence.

### 2026-12-16 plan approval audit prerequisite

The same pre-fix probe reproduced `approve_plan_audit_rows: 0`,
`withdraw_approval_audit_rows: 0` and `exact_approval_retry_reconciled: false`.
A lost response therefore left even an exact approval retry unable to
reconcile the immutable approval it had already created.

Migration 0042 instruments approval and withdrawal in the existing functions.
`approve_plan` records `approved`, exact-retry `already_approved` or `refused`;
`withdraw_approval` records `withdrawn`, exact-retry `already_withdrawn` or
`refused`. An exact retry reconciles only when the existing approval has the
same caller and expiry; a second or different approval remains refused.
Details carry target plan/asset/enrollment/grant, parameters digest,
capability/policy version, approval evidence and membership-row actor/subject
references rather than auth user UUIDs. Audit failure is fatal to the action
transaction through the same protected append-only writer.

Fresh disposable PostgreSQL 18 validation passed exact outcome counts/order,
negative foreign/ordinary-member withdrawal refusal, evidence references,
actor/subject membership attribution, canonical chain/export validation,
forced-writer-failure rollback of an approval withdrawal and the complete
managed race. The race now has four concurrent exact approval calls
reconcile one approval with one `approved` and three `already_approved`
audit rows. Live disposable PostgreSQL 18 + PostgREST 14.1 validation passed
ordinary-member approval refusal, owner/admin approval, exact retry,
withdrawal, withdrawal retry, exact audit outcome order and independent
exported-row hash recomputation. The post-fix probe reconciles the exact
approval retry (`exact_approval_retry_reconciled: true`).

### 2026-12-16 exact managed plan retry reconciliation

Two concrete retry defects were then reproduced before correction. Two
identical plan-creation calls with the same digest and expiry committed two
plan rows (`exact_create_retry_reconciled: false`, `exact_create_rows: 2`).
An exact approval retry also returned null after the original approval had
been withdrawn (`post_withdraw_exact_retry_reconciled: false`), even though
retrying the already committed write creates no new authority.

Migration 0044 enforces one immutable plan for the same tenant grant, actor,
canonical parameter digest and expiry. Exact create retries reconcile that
plan and audit `already_created`; concurrent exact retries use the unique key
rather than time-of-check state. Exact approval reconciliation now happens
before current expiry/revocation/withdrawal authority checks and audits
`already_approved`. This is evidence reconciliation, not fresh authority:
review reservation, command admission, dispatch and execution checks still
enforce current withdrawal, revocation, expiry, cancellation and emergency
state independently. If legacy duplicate exact plans ever exist, index
creation fails the migration closed for review rather than silently choosing
one.

Fresh disposable PostgreSQL 18 validation passed serial exact create/approval
retries, post-withdrawal approval reconciliation, no duplicate rows,
preservation of a distinct operation when its expiry differs, exact audit
outcomes/evidence references and the complete race. The race now runs four
concurrent identical plan-creation calls and reconciles one UUID with
one `created` and three `already_created` audit rows. Live disposable
PostgreSQL 18 + PostgREST 14.1 validation passed exact create retry,
post-withdrawal approval retry and independent export/hash verification. The
post-fix probes reconcile both retries (`exact_create_retry_reconciled:
true`, `exact_create_rows: 1`, `post_withdraw_exact_retry_reconciled: true`).

### 2026-12-16 managed review-reservation audit prerequisite

The pre-fix probe reproduced `reserve_review_audit_rows: 0` even though the
same service calls returned `reserved_for_review` and then `already_reserved`.
Review consumption therefore had no protected evidence.

Migration 0045 instruments the existing reservation function. It records
`reserved_for_review`, exact-retry `already_reserved` or `refused` atomically
with the reservation decision. Details carry target plan/asset/enrollment/
grant, parameters digest, capability/policy version, approval evidence, the
reservation's plan key and the plan actor's membership-row reference. Because
the present caller really is the broad service role, the audit actor is
truthfully `service_role`; this is evidence of the current boundary, not a
production credential or trust design. Direct person auth UUIDs are not
embedded.

Exact reservation retries reconcile only while authority remains admissible.
The pre-existing authority rule is deliberate: after revocation, even an
existing reservation is superseded and a later call is `refused` rather than
misrepresented as currently usable authority. The regression preserves that
order as `reserved_for_review>already_reserved>refused` for the same plan.

Fresh disposable PostgreSQL 18 validation passed exact outcome counts (8
reserved, 1 exact retry, 2 refused), service actor attribution, membership
subject attribution, target/policy/evidence references, canonical chain/export
validation and the complete managed race. The race now runs four concurrent
identical reservation calls and requires one `reserved_for_review` plus three
`already_reserved` responses and audit rows. Live disposable PostgreSQL 18 +
PostgREST 14.1 validation passed service reservation, exact retry, exact audit
order/detail and independent export/hash verification.

### 2026-12-16 emergency-pause audit prerequisite

The pre-fix probe reproduced `pause_audit_rows: 0` while owner calls returned
`true` for pause, exact pause retry and resume. Emergency-stop administration
therefore had no protected evidence.

Migration 0046 instruments the existing authenticated control. It records
`paused`, `already_paused`, `resumed`, `already_resumed` or `refused`
atomically with the organization-state decision. Details carry the target
organization, requested state, previous/current paused-at evidence, truthful
actor class and membership-row actor reference rather than auth user UUIDs.
The rows prove only administration of the database emergency-stop flag. They
do not prove device stop, rollback, network delivery, execution, data access
or production connectivity.

Fresh disposable PostgreSQL 18 validation passed exact counts (3 `paused`, 1
`already_paused`, 3 `resumed`, 1 `already_resumed`, 2 `refused`), exact first
outcome order, foreign/ordinary-member actor classes, paused-at preservation
across idempotent retry, resume evidence shape, membership attribution,
canonical chain/export validation and the complete managed race. The race
also serializes concurrent pause and resume pairs into exactly one first
outcome and one idempotent outcome for each direction. Live disposable
PostgreSQL 18 + PostgREST 14.1 validation passed ordinary-member
refusal, pause, exact pause retry, resume, exact resume retry, exact order
`refused>paused>already_paused>resumed>already_resumed` and independent
export/hash verification.

### 2026-12-16 command-cancellation audit prerequisite

The pre-fix probe reproduced `cancel_audit_rows: 0` while four cancellation
evidence rows existed. Administrator cancellation therefore had no protected
evidence.

Migration 0047 instruments the existing administrator control. It records
`cancelled`, `already_cancelled` or `refused` atomically with the cancellation
decision. Details carry the target command, organization, asset, enrollment,
plan and approval references, exact first cancellation timestamp, truthful
actor class and membership-row actor reference rather than auth user UUIDs.
Command-related rows now also populate the audit row's command reference.
Cancellation remains authority-reduction evidence only: it does not prove
device stop, rollback, network delivery, execution, data access or production
connectivity, and truthful terminal receipt evidence remains admissible after
cancellation.

Fresh disposable PostgreSQL 18 validation passed exact counts (3 `cancelled`,
1 `already_cancelled`, 3 `refused`), exact outcome order
`refused>refused>cancelled>already_cancelled>cancelled>cancelled>refused`,
foreign/ordinary-member actor classes, target-chain references, exact first
timestamp preservation across retry, membership attribution, forced
audit-writer rollback and the complete managed race. The cancellation race
serializes four concurrent calls into one `cancelled` and three
`already_cancelled` audit rows while preserving one immutable cancellation
record. Live disposable PostgreSQL 18 + PostgREST 14.1 validation passed
first cancellation, exact retry reconciliation, order
`cancelled>already_cancelled`, dispatcher refusal after cancellation and
independent export/hash verification.

### 2026-12-16 receipt-recording audit prerequisite

The pre-fix probe reproduced `receipt_audit_rows: 0` while six immutable
device-receipt evidence rows existed. Receipt recording therefore had no
protected evidence.

Migration 0048 instruments the existing narrow verifier database boundary. It
records `recorded`, `already_recorded` or `refused` atomically with the receipt
decision. Details carry target command/organization/asset/enrollment/plan and
approval references, receipt nonce/digest/device-claimed outcome, provided and
matched device-key fingerprints, exact database recording evidence and exact
retry reconciliation. Signature bytes are not duplicated into audit detail.
Receipt rows remain device-claimed outcome evidence, never independent
verification; audit rows do not prove network delivery, device execution,
device stop/rollback, data access or production connectivity. Exact retry
reconciliation remains evidence reconciliation rather than fresh authority,
including after later enrollment withdrawal.

Fresh disposable PostgreSQL 18 validation passed exact counts (6 `recorded`,
4 `already_recorded`, 6 `refused`), exact outcome order, machine-boundary
actor attribution, command references, target-chain references, matched-key
evidence, exact recording timestamps, wrong-key refusal shape, forced
audit-writer rollback and the complete managed race. The receipt race
serializes six concurrent exact retries into one stored receipt, one
`recorded` audit row and five `already_recorded` rows. Live disposable
PostgreSQL 18 + PostgREST 14.1 validation passed first recording, exact retry
reconciliation, order `recorded>already_recorded`, narrow verifier
attribution, recording evidence without duplicated signature bytes and
independent export/hash verification.

### 2026-12-16 command-admission audit prerequisite

The pre-fix probe reproduced `admission_audit_rows: 0` while nine immutable
command reservations existed. Signed-command admission therefore had no
protected evidence.

Migration 0049 instruments the existing narrow verifier database boundary. It
records `admitted`, `already_admitted` or `refused` atomically with the
admission decision. Details carry target command/organization/plan/asset,
enrollment/grant/approval references, capability/version and parameters digest,
signer identity/fingerprint, command nonce/digest and envelope timestamps,
subject membership-row attribution and exact admission evidence. Auth user UUIDs
and signature bytes are not copied into audit detail. The rows remain inert
admission evidence only: no dispatch authorization, network delivery, device
execution, device stop/rollback, data access or production connectivity.
Admission deliberately differs from receipt reconciliation: revocation,
withdrawal, emergency stop or expiry still supersedes even an exact admission
retry, so `already_admitted` is evidence reconciliation only while current
authority remains admissible.

Fresh disposable PostgreSQL 18 validation passed exact counts (8 `admitted`,
1 `already_admitted`, 19 `refused`), exact outcome order, machine-boundary
actor attribution, command references, target-chain references, membership-row
subject attribution without auth-user UUIDs, exact admission timestamps,
signer/digest evidence, wrong-key/rebinding/expiry/refusal coverage, forced
audit-writer rollback and the complete managed race. The distinct-command race
serializes six competing admissions into one stored command, one `admitted`
row and five `refused` rows. A separate exact race serializes four identical
first-admission calls into one stored command, one `admitted` row and three
`already_admitted` rows. Live disposable PostgreSQL 18 + PostgREST 14.1
validation passed first admission, exact retry reconciliation, order
`admitted>already_admitted`, narrow verifier attribution, membership-row
subject attribution without auth-user UUIDs or signature duplication and
independent export/hash verification.

### 2026-12-16 invitation-administration audit prerequisite

The pre-fix probe reproduced `invitation_audit_rows: 0` while six enrollment
invitations and five rotation invitations existed. Invitation issuance,
replacement and cancellation were therefore invisible to protected evidence.

Migration 0050 instruments enrollment-invitation and rotation-invitation
administration. Issuance records `issued` or `refused`; cancellation records
`withdrawn`, `already_withdrawn` or `refused`. Replacement issuance also audits
each superseded outstanding invitation and names the replacement invitation.
Details carry target organization/asset/enrollment/invitation references,
membership-row issuer/caller attribution and exact issuance/expiry/withdrawal
evidence. Invitation plaintext secrets and token digests are never copied into
audit detail, and auth user UUIDs are not duplicated. The rows remain inert
administration evidence only: no proof validation, device possession, key
rotation, dispatch, execution, device stop/rollback, data access or production
connectivity.

Fresh disposable PostgreSQL 18 validation passed exact Maple counts (4 issued
and 3 refused enrollment invitations; 2 withdrawn, 1 already-withdrawn and
3 refused enrollment-invitation withdrawals; 4 issued and 2 refused rotation
invitations; 2 withdrawn, 1 already-withdrawn and 3 refused rotation-invitation
withdrawals), exact cancellation/replacement order, exact timestamp evidence,
membership-only attribution, refusal evidence boundaries, forced audit-writer
rollback and the complete managed race. Concurrent exact cancellation races for
both invitation kinds serialize four calls into one `withdrawn` row and three
`already_withdrawn` rows. Live disposable PostgreSQL 18 + PostgREST 14.1
validation passed ordinary-member refusal, first issuance, explicit cancellation
and retry, replacement withdrawal, rotation replacement/cancellation order,
secret/digest non-disclosure and independent export/hash verification.

### 2026-12-16 invitation-consumption audit prerequisite

The pre-fix probe reproduced `consumption_audit_rows: 0` while two consumed
invitations and two enrollments existed. Enrollment creation was therefore
invisible to protected evidence.

Migration 0051 instruments the narrow enrollment-verifier database boundary.
Consumption records `consumed`, `already_consumed` or `refused` atomically with
the database decision. Details carry target organization/asset/invitation and
enrollment references, membership-row issuer attribution, invitation timing,
the device-key fingerprint and exact enrollment/consumption/expiry evidence.
Invitation plaintext secrets, token digests, public-key material and auth user
UUIDs are not copied into audit detail. The rows remain inert database evidence
only: they do not prove that the verifier validated device possession correctly,
and they do not prove dispatch, execution, device stop/rollback, data access or
production connectivity. Exact reconciliation remains evidence reconciliation,
including after invitation expiry, asset archival, issuer offboarding or the
start of organization deletion; it does not create fresh authority.

Fresh disposable PostgreSQL 18 validation passed exact Maple counts (1
`consumed`, 5 `already_consumed`, 3 `refused`), exact outcome order, narrow
verifier attribution, exact timestamps/fingerprint evidence, membership-only
issuer attribution, refusal evidence boundaries and forced audit-writer
rollback. The distinct-key race serializes eight callers into one `consumed`
and seven `refused` rows. A separate exact race serializes four identical
first-consumption calls into one enrollment, one `consumed` row and three
`already_consumed` rows. Live disposable PostgreSQL 18 + PostgREST 14.1
validation passed wrong-secret refusal, first consumption, exact retry, narrow
verifier attribution, exact evidence and secret/digest/public-key/auth-user
non-disclosure.

### 2026-12-16 enrollment-renewal audit prerequisite

The pre-fix probe reproduced `renewal_audit_rows: 0` while three immutable
renewal rows existed. Enrollment lifetime maintenance was therefore invisible
to protected evidence.

Migration 0052 instruments the narrow enrollment-verifier renewal boundary.
It records `renewed`, `already_renewed` or `refused` atomically with the
database decision. Details carry target organization/asset/enrollment/renewal
references, the device-key fingerprint, renewal digest, proof timing, exact
recording time and renewed-through evidence. Signature bytes are not duplicated
into audit detail. The rows remain inert database evidence only: they do not
prove that the verifier validated device possession correctly, and they do not
prove dispatch, execution, device stop/rollback, data access or production
connectivity. Exact reconciliation remains evidence reconciliation even after
proof expiry or enrollment withdrawal; it does not create fresh authority.

Fresh disposable PostgreSQL 18 validation passed exact Maple counts (2
`renewed`, 3 `already_renewed`, 6 `refused`), exact outcome order, narrow
verifier attribution, exact recording/renewed-through evidence, digest and
key-fingerprint evidence, signature non-duplication, refusal evidence
boundaries, no-shortening behavior and forced audit-writer rollback. The exact
renewal race serializes eight identical calls into one immutable renewal row,
one `renewed` row and seven `already_renewed` rows. Live disposable
PostgreSQL 18 + PostgREST 14.1 validation passed first renewal, exact retry,
narrow verifier attribution, exact evidence and signature non-disclosure.

### 2026-12-16 enrollment-key-rotation audit prerequisite

The pre-fix probe reproduced `rotation_audit_rows: 0` while two immutable
rotation rows existed. Enrollment-key replacement was therefore invisible to
protected evidence.

Migration 0053 instruments the narrow enrollment-verifier rotation boundary.
It records `rotated`, `already_rotated` or `refused` atomically with the
database decision. Details carry target organization/asset/enrollment/
invitation/rotation references, old/new key fingerprints, rotation digest,
proof timing, exact rotation time and installed-key evidence. Public keys,
signatures, invitation secrets and token digests are not duplicated into audit
detail. The rows remain inert database evidence only: they do not prove that
the verifier validated either device signature correctly, and they do not
prove dispatch, execution, device stop/rollback, compromise recovery,
offboarding, data access or production connectivity. Exact reconciliation
remains evidence reconciliation even after proof expiry or enrollment
withdrawal; it does not create fresh authority.

Fresh disposable PostgreSQL 18 validation passed exact Maple counts (1
`rotated`, 3 `already_rotated`, 7 `refused`), exact outcome order, narrow
verifier attribution, exact rotation timestamp and installed-key evidence,
old-key/digest evidence, key/signature/secret/token-digest non-duplication,
refusal evidence boundaries and forced audit-writer rollback of the rotation
row, installed key and invitation consumption. The exact rotation race
serializes eight identical calls into one immutable rotation row, one
`rotated` row and seven `already_rotated` rows. Live disposable PostgreSQL 18
+ PostgREST 14.1 validation passed first rotation, exact retry, narrow verifier
attribution, exact evidence and key/signature/secret/token-digest
non-disclosure.

### 2026-12-16 enrollment-withdrawal audit prerequisite

The pre-fix probe reproduced `withdrawal_audit_rows: 0` while one immutable
enrollment-revocation row existed. Administrative withdrawal of enrollment
authority was therefore invisible to protected evidence.

Migration 0054 instruments authenticated enrollment withdrawal. It records
`revoked`, `already_revoked` or `refused` atomically with the database
decision. Details carry target organization/asset/enrollment references,
membership-only actor attribution, durable enrollment evidence and exact
revocation timing. Outstanding enrollment/rotation invitation withdrawals
caused by the same transaction are audited as invitation evidence as well,
with membership-only actor and issuer attribution and exact withdrawal
timestamps. Auth user identifiers are not copied into audit detail. The rows
remain database evidence only: withdrawal reduces future database authority;
it does not prove device uninstall, compromise recovery, network delivery,
device stop/rollback, dispatch, execution, data access or production
connectivity.

Fresh disposable PostgreSQL 18 validation passed exact Maple counts (1
`revoked`, 1 `already_revoked`, 1 `refused`), exact outcome order,
tenant-admin/tenant-member attribution, exact revocation evidence, refusal
evidence boundaries, side-effect invitation evidence and forced audit-writer
rollback of the revocation and invitation effects. Four concurrent exact
withdrawal calls converge on one immutable revocation row, one `revoked` row,
three `already_revoked` rows and one side-effect rotation-invitation withdrawal
row. Live disposable PostgreSQL 18 + PostgREST 14.1 validation passed ordinary
member refusal, first withdrawal, exact retry, membership-only attribution and
side-effect evidence.

### 2026-12-16 erasure-triggering authority audit prerequisite

The pre-fix probe reproduced `erasure_audit_rows: 0` even though verified
account erasure deleted or pseudonymized managed-authority rows. The same
probe showed that a directly inconsistent review-reservation row naming the
erased member made erasure fail closed. Current admission rules already bind a
reservation actor to the cascading plan actor, so that row is not treated as
evidence of a reachable production defect; migration 0055 closes the field in
the strict schema sweep as defense-in-depth.

Migration 0055 audits successful erasure-triggering managed-authority changes
once per affected tenant as `erase_managed_authority:applied`. Detail is
aggregate: target organization plus exact counts of deleted grants and
pseudonymized enrollment, grant, approval, revocation, withdrawal,
review-reservation, invitation and command-cancellation personnel references.
It does not copy the erased auth user id, membership ids, authority-row ids,
secrets, keys or signatures. No audit row is written when no managed-authority
field changes; failed erasure admissions do not create tenant authority
evidence. The rows prove only database deletion/pseudonymization. They do not
prove device uninstall, compromise recovery, network delivery, dispatch,
execution, data access or production connectivity.

Fresh disposable PostgreSQL 18 validation passed exact fixture counts (one
deleted grant; one pseudonymized enrollment; two grant issuers; one approval
withdrawal; two enrollment invitations; one rotation invitation; one command
cancellation), service actor attribution, target-organization evidence, exact
user/authority-row non-disclosure, review-reservation closure in the strict
schema sweep, and forced audit-writer rollback of auth deletion, grant deletion
and pseudonymization. Live disposable PostgreSQL 18 + PostgREST 14.1 service
validation passed account erasure, auth deletion, pseudonymized enrollment and
grant issuer fields, one `applied` audit row, and user/authority-row
non-disclosure. The post-fix probe reports protected erasure evidence and no
remaining review-reservation actor or auth row for the reproduction fixture.

This completes the currently inventoried managed-action audit coverage.
Long-term actor identity correlation, immutable audit interaction with
erasure, erasure-operation receipt retention/purge, production archival
credentials/scheduling/transport and reviewed retention semantics remain
unresolved privacy/operational decisions rather than implemented production
controls.

### 2026-12-16 independent audit-export verifier prerequisite

The audit export already carried PostgreSQL's exact `detail_text`, but the
validation evidence still recomputed hashes inside PostgreSQL. That did not
independently protect an archive or an exported page from a database-side or
export-pipeline implementation defect.

`tool/sentinel_audit_verify.py` now verifies ordered export pages with
Python's SHA-256 implementation: exact page/row contract keys, cursor bounds
and continuity, lowercase UUID shape, detail/detail-text correspondence,
integer-microsecond timestamps, actor/hash shape, genesis handling, per-row
canonical hash reproduction and hash-chain linkage. Verification is strict by
default from the chain genesis; `--allow-middle` explicitly labels a partial
export. The verifier proves only the supplied ordered pages. It cannot know by
itself whether rows after the final exported cursor exist, and it never proves
dispatch, execution, connectivity or rollback.

Regression coverage in `tool/sentinel_audit_verify_test.py` passes 14/14 and
includes tampered row hash, whitespace-only canonical detail tampering,
detail mismatch, broken chain link, page cursor gaps, middle-export refusal,
genesis previous-hash refusal, wrong domain, out-of-order rows, organization
mismatch and uppercase-UUID canonicalization resistance. The complete Sentinel
Python validation mode passes 78/78. A live disposable PostgreSQL 18 service
export of 80 rows verified as a genesis chain with terminal hash
`fad37aa78d5cece71adaf61beeb21377adaae5b8e6b3aebb7d9fda34b14db50c`; a
whitespace-only `detail_text` tamper in that exported copy failed with `row
hash does not reproduce independently`.

Production archival credentials, scheduling, secure transport, immutable
retention/purge semantics and a completeness anchor remain absent. This is a
verification prerequisite only.

### 2026-12-16 internal audit-export endpoint prerequisite

Before implementation, the pre-existing schema probe reported
`to_regproc('public.sentinel_audit_export_rate_limit(integer)') is null` and
`to_regproc('sentinel_private.sentinel_audit_export_rate_limit_at(integer,timestamptz)') is null`
as `t|t`, and the source tree had no internal audit-export endpoint. The
least-privilege export RPC existed, but there was no production-shaped machine
caller boundary for a future archival service.

Migration 0056 adds an isolated `audit_export` bucket to the distributed
fixed-minute counter implementation, pinned private/public rate-limit wrappers
and grants only to `sentinel_audit_exporter`. The non-deployed
`sentinel-managed-audit-export` endpoint requires its own internal caller
secret, uses `SENTINEL_AUDIT_EXPORTER_JWT`, enforces the instance-local and
distributed ceilings before parsing, requires exact lowercase UUID/integer
transport fields, calls only `sentinel_managed_audit_service_export`, validates
the exact bounded export-page/row shape and cursor ordering, and returns that
one page. It does not independently verify hashes and is not an archival
schedule, immutable transport, retention policy or completeness anchor.

Fresh disposable PostgreSQL 18 validation passed the complete migration chain
and privilege/deterministic rate-window regressions. The managed race passed,
including eight concurrent audit-export ceiling calls admitting exactly three
under a limit of three with no over-limit counter rewrite. Deno validation
passed `deno task check` and `56/56` tests (`82` steps), covering success,
secret refusal, malformed input, method refusal, RPC failure/null, malformed
or mismatched pages, broken cursors/ordering, isolated distributed-ceiling
ordering/refusal and missing configuration. Live disposable PostgreSQL 18 +
PostgREST 14.1 + Deno validation passed: a wrong internal secret returned 403
without consuming the bucket; two valid two-row pages and two exact retries
consumed exactly four allowed requests; a fifth returned 429; page one matched
the direct service RPC exactly; the independent Python verifier validated the
continuous four-row genesis chain with terminal hash
`237c49d91953f2d199dc56307bf4e2614c51d63b28060df47b926f8cafd866f5`; and a
whitespace-only exported detail tamper failed closed.

Production archival credentials, scheduling, immutable transport, retention
semantics and a completeness anchor remain absent. This endpoint is only a
non-deployed machine-caller prerequisite.

### 2026-12-16 local audit-archive primitive

Before implementation, the exporter endpoint could answer verified pages only
for the duration of one HTTP response: the source tree had no consumer-side
durable cursor, crash-safe page write, overlap exclusion, resume mechanism or
archive tamper check. That made even a correct endpoint insufficient evidence
for a future archival service.

`tool/sentinel_audit_archive.py` is the non-deployed local archival primitive.
It requires verified HTTPS except loopback test transport; rejects endpoint
URLs with credentials, query strings or fragments; reads the internal secret
only from the operator's environment; holds a nonblocking per-organization
`fcntl` lock; bounds response size; rejects redirects and non-200 answers;
independently verifies each page's shape, hashes, cursor ordering,
partial-page/`has_more` consistency and continuity with the locally archived
terminal hash before writing; stores the exact response bytes under a
content-digest filename with private permissions; writes cursor state
atomically; adopts valid already-written pages after interruption; treats the
page budget as fail-closed but resumable; and never writes the endpoint secret.
Empty poll responses are not archived as rows. This is still not a production
scheduler, immutable object store, retention policy or completeness anchor.

Focused validation passed 8/8 archive tests: multi-page archive and later-row
resume, no duplicate write on an empty poll, adoption of a verified page
written before a simulated crash while discarding an interrupted temporary
write, independent hash tampering refused before any write, broken middle-chain
continuity refused before any write, plaintext non-loopback/credentialed
transport, redirects and missing/wrong secrets refused, overlapping archiver
exclusion, fail-closed resumable page budgets and malformed partial-page
consistency. The complete Sentinel Python discovery suite passed
86/86 after the change. Live disposable PostgreSQL 18 + PostgREST 14.1 + Deno
endpoint validation archived 217 rows in three exact response pages through
the real internal endpoint; independent verification reported `217 row(s)
verified` for the genesis chain with terminal hash
`3507b92ada45801a0e6406ac5bd1442091a4131ac2876fb5bbb07c1c9817dea1`. A second
run fetched one empty page, wrote no duplicate and retained the same cursor
and terminal hash. The internal secret did not appear in the archive, page and
state files were mode `0600`, and a byte-level archive tamper with an unchanged
filename failed on digest verification before reuse.

Production archival credentials, scheduling, immutable transport, reviewed
retention/purge semantics and a completeness anchor remain absent.

### 2026-12-16 concurrent invitation and authority-loss coverage

The remaining Gate B concurrency gap was missing real multi-session evidence
for replacement invitations and for authority loss overlapping invitation
administration. `managed_race.sh` now runs four independent administrator
sessions against replacement invitations for one asset. Validation requires
four unique invitation rows, exactly one outstanding invitation, four issuance
audit rows, three withdrawal audit rows and a non-branching supersession chain
whose terminal edge is the one outstanding invitation.

The same race suite now starts overlapping role-removal,
organization-deletion and asset-archival transactions that hold their row
locks while an administrator attempts an invitation. Each invitation attempt
must fail closed after the competing authority change commits: no invitation
row, no issuance audit row and exactly one refusal audit row. These cases cover
the authority-change-first overlap; they do not claim that the reverse ordering
must refuse an invitation that completed before authority was lost. Existing
single-session evidence separately covers exact enrollment retry after issuer
offboarding, organization-deletion marking and asset archival, and existing
multi-session evidence covers concurrent enrollment withdrawal.

A fresh disposable PostgreSQL 18 run of the complete `sentinel_test.sql`
suite followed by the updated `managed_race.sh` passed. This is validation
coverage only; it does not add dispatch, execution, deployment or production
migration readiness.

### 2026-12-16 pgcrypto extension-schema correction

Removing the test stand-in's pre-installed pgcrypto reproduced a fresh-chain
failure at migration 0018: `function extensions.digest(bytea, unknown) does
not exist`. The root cause was migration 0001 using unqualified
`create extension if not exists pgcrypto`, which leaves the extension in
whatever schema the database chooses while managed migrations resolve
`extensions.digest` explicitly. The test stand-in had masked that mismatch by
installing pgcrypto correctly before running the migrations.

Migration 0001 now creates the extensions schema when needed, installs
pgcrypto there, or moves an existing installation there. Migration 0015
reasserts the same invariant before the managed chain because existing
Sentinel projects may already have applied the pre-correction 0001. The test
stand-in no longer installs pgcrypto itself, and the SQL suite explicitly
asserts that the final extension schema is `extensions`.

Validation passed on fresh disposable PostgreSQL 18 both with no pre-installed
pgcrypto and with pgcrypto deliberately pre-installed in `public`; in the
second drill the extension schema changed from `public` to `extensions` and
the complete suite passed. `managed_race.sh` also passed after the correction.
This is schema-compatibility evidence only. No production migration was
applied, and none is authorized.

### 2026-12-16 migration transaction rollback hardening

A focused drill reproduced the migration-runner rollback defect before the
fix. The drill opened a simulated runner transaction, applied migration 0022,
injected a later runner/history failure and requested rollback. Because 0022
embedded its own `COMMIT`, the rollback could not undo the migration:
`function_missing=f`, two guard triggers remained and the probe route stayed
`inactive`. This matches Supabase's current guidance that embedded transaction
control can defeat runner-managed atomicity and leave partial schema without a
recorded migration.

The four Sentinel migration files with embedded transaction control
(`0008`, `0014`, `0022` and `0023`) no longer contain `BEGIN` or `COMMIT`;
the migration runner owns atomicity. `tool/sentinel_migration_contract_test.py`
now fails any Sentinel migration containing transaction control or the known
pipeline-incompatible statement families, and the complete Sentinel Python
discovery suite passed 90/90. The Supabase stand-in is shared as
`supabase_standin.sql` so the main suite and migration drill use the same
assumptions. `managed_migration_rollback.sh` applies migrations 0001–0021 to
a fresh disposable database, injects the same runner failure around migration
0022, requires the guard function/triggers and route update to roll back, then
applies 0022 normally and verifies its intended guard and inactive route. The
drill now passes and is wired into the local `sentinel-sql` backend check.

The same validation exposed a test defect in the exact command-admission race:
each concurrent session minted its own `now()` timestamp, so sessions crossing
a one-second boundary were not exact retries. The race now captures one
canonical issued/expiry timestamp pair before spawning the retry sessions. A
fresh disposable PostgreSQL 18 run then passed the complete `sentinel_test.sql`,
`managed_race.sh` and `managed_migration_rollback.sh`. A repeated race run in
the same database is not valid evidence because device-key fingerprints are
globally unique fixtures; each race run requires a fresh disposable database.

This is rollback/failure behavior evidence only. No production migration was
applied or authorized.

### 2026-12-16 internal role, security-definer and API exposure review

The Gate B catalog review reproduced three hardening defects before the fix.
The five internal principals (`sentinel_command_verifier`,
`sentinel_enrollment_verifier`, `sentinel_receipt_verifier`,
`sentinel_dispatcher` and `sentinel_audit_exporter`) still had PostgreSQL's
default `INHERIT` attribute. The test stand-in also lacked Supabase's
`authenticator` role, so the grants that let the API become those principals
were not represented in disposable validation. Finally, the security-definer
`sentinel_private.sentinel_row_sync_write` function still ran with
`search_path=public` even though its dynamic object names are schema-qualified.

Migration 0057 now makes the five internal principals `NOINHERIT` and gives the
row-sync writer an empty fixed search path. The stand-in includes
`authenticator`; the conditional role grants therefore execute in validation as
they would in Supabase. Regression assertions now require the internal
principals to be terminal (no memberships and no inheritance), require
`authenticator` to hold the five intended Sentinel role memberships, require
all security-definer functions in `public`/`sentinel_private` to share
the migration owner and use an empty fixed search path, and pin the exact
PostgREST-visible public wrapper allowlist for authenticated callers and each
internal principal. A new endpoint or privilege now fails the disposable suite
unless the API review changes deliberately.

The foreign-key lock review found no additional defect. Child rows can cause
PostgreSQL to take key-share locks on referenced parents, so the managed RPCs
explicitly serialize parent rows before child writes in the consistent relative
order organization, asset, enrollment, grant, plan, approval and then the
command, invitation or evidence row being written. Functions that need only a
prefix of that chain keep the same relative order. Protected audit evidence is
deliberately outside that estate foreign-key lock graph; a regression assertion
now requires `sentinel_managed_audit_events` to have no foreign keys. The
existing multi-session race covers overlapping authority loss, admission,
receipts, cancellation, renewal, rotation, dispatch claiming, revocation and
plan creation. It validates ordering evidence in disposable PostgreSQL; it is
not production concurrency proof.

Validation passed on fresh disposable PostgreSQL 18: the complete
`sentinel_test.sql` suite and `managed_race.sh` both passed after the change.
The post-fix catalog shows all five internal principals as `noinherit`, exact
one-way `authenticator` memberships into those roles, and no security-definer
function with a non-empty search path. Authenticator-shaped disposable
PostgREST 14.1 validation also passed: a command-verifier signer lookup
returned 200, direct registry scan and authenticated verifier lookup returned
403, and every one of the five internal roles returned `200 true` through its
own rate-limit RPC. No production migration was applied or authorized.

### 2026-12-16 audit-export completeness anchor

The remaining audit-archival completeness defect was structural: an archiver
could verify every exported row and chain link, but `has_more=false` was only
the server's assertion at the response instant. If the export ended before the
real chain head, no later row existed in the export to reveal the omission
through its `previous_hash` link.

Migration 0058 adds the `anchor_export` audit action and a narrow
`sentinel_managed_audit_anchor_export` RPC granted only to
`sentinel_audit_exporter`. The RPC uses the same per-organization chain lock as
the audit writer. It appends a privacy-minimized machine row whose detail is
only the target organization and anchor version; while the current chain head
is already an anchor, exact retries reconcile that row instead of duplicating
it. Once newer evidence exists, a new anchor is appended. Because the anchor's
own `previous_hash` commits the chain head at the write instant, a verified
export containing it proves continuity through that anchor rather than relying
on `has_more` alone. It is evidence only, not dispatch, execution, immutable
transport or retention proof.

The non-deployed audit-export endpoint now requires an explicit boolean
`anchor` transport field. On the first retrieval of an archive run the local
archiver passes `anchor=true`; subsequent pages use `false`. The endpoint
validates the exact anchor RPC result before exporting. The archiver records
the newest verified anchor sequence/hash in version-two cursor state, recovers
anchor metadata from already durable pages when upgrading a version-one state
file, treats a supposedly complete export without a current verified anchor as
fail-closed, and still never stores the endpoint secret. Current means the
anchor is newer than the cursor at the start of the run, or the unchanged
chain head was already that anchor; a stale anchor does not cover newly
exported tail rows.

Validation passed on fresh disposable PostgreSQL 18 for the complete
`sentinel_test.sql` suite and `managed_race.sh`. The race included six
concurrent exact anchor calls: exactly one appended, five reconciled the same
sequence/hash, one anchor row existed afterward, and the audit chain had no
broken link. Endpoint unit validation passed in Deno `56/56` tests (`84`
steps), including exact anchor-success, unavailable/malformed-anchor refusal
before export, and the existing rate/page shape coverage. The focused archive
suite passed `11/11`, covering anchored multi-page archive/resume, crash
adoption, version-one state recovery, stale/unanchored-completion refusal,
tamper and overlap behavior; the complete Sentinel Python discovery suite passed
`93/93`, and the migration contract passed `4/4`. The migration rollback
drill passed, backend blob integrity verified `952/952`, and full
`tool/gates.sh` passed.

Live disposable PostgreSQL 18 + PostgREST 14.1 + Deno validation passed with
the authenticator-shaped exporter principal. Twenty synthetic fixture rows plus
their completeness anchor were archived through the real internal endpoint; the
first run wrote three exact pages, appended/reconciled the anchor, ended at
global sequence `277` despite only 21 tenant rows (confirming tolerance
for sequence gaps), reported the terminal hash as the verified
completeness-anchor hash
`9999598a130336a5f2baf24f5fe7c6dd4bc6cda639cf2d9d38715a801990e16c`, and the
second run fetched one empty page without duplicate writes. Independent Python
verification reported `21 row(s) verified` for the genesis chain with the same
terminal hash. The internal secret did not appear in the archive and evidence
files remained mode `0600`.

Production archival credentials, scheduling, immutable transport and reviewed
retention/purge semantics remain absent. No production migration or deployment
was applied or authorized.

### 2026-12-16 internal-secret rotation-overlap prerequisite

Before this change the internal command-admission, dispatcher-preflight and
audit-export endpoints each read only their active shared-secret environment
variable. There was no zero-downtime overlap format for rotating those caller
secrets.

The endpoints now accept the active secret plus one optional
`*_SECRET_PREVIOUS` value. Every configured candidate is compared without
revealing which one matched; an unlisted secret is refused before any database
call; an empty active secret fails closed even when a previous value exists;
and a previous value can never become the primary configuration by itself. The
overlap is deliberately only a transport primitive: the previous secret must be
retired by the operating rotation procedure after callers move, and the change
does not provision production credentials, rotate verifier JWTs or define
custody/retirement schedules.

Endpoint validation passed in Deno `57/57` tests (`90` steps), including
active/previous acceptance and unlisted-secret refusal for the command,
dispatcher-preflight and audit-export endpoints, plus fail-closed behavior
when only a previous audit-export secret exists. `deno task check` passed.
Live disposable PostgreSQL 18 + PostgREST 14.1 + Deno validation then used the
real audit-export endpoint and archiver: the first archive run authenticated
with the active secret and wrote three exact pages covering 20 synthetic
fixture rows plus their completeness anchor; the second run authenticated with
the previous secret, fetched one empty page and made no duplicate writes.
Independent Python verification reported `21 row(s) verified`; neither secret
appeared in the archive and evidence files remained mode `0600`. Full
`tool/gates.sh` passed.

Production credential custody, provisioning, verifier-JWT rotation, reviewed
retirement timing, secure deployment configuration, dispatcher service
identity, dispatch, execution, production migration and merge remain absent or
unauthorized.

### 2026-12-16 managed-function gateway-authentication configuration

A new regression reproduced the deployment defect before the fix:
`tool/sentinel_config_test.py` failed because
`sentinel-managed-audit-export`, `sentinel-managed-enrollment-renewal` and
`sentinel-managed-enrollment-rotation` did not have `verify_jwt = false` in
`backends/sentinel/supabase/config.toml`; review of the same boundary then
reproduced the missing setting for internal `sentinel-probe` as well. Supabase
deployment reads that file; without the explicit setting, a future functions deploy could put the gateway
JWT check in front of endpoints whose actual boundary is an internal secret or
canonical device proof, making the non-deployed implementations unreachable in
their intended deployment shape.

The configuration now marks every in-band proof/secret-authenticated function
`verify_jwt = false` with the reason for its own authentication boundary: all
`sentinel-managed-*` functions, internal `sentinel-probe` and already covered
`sentinel-bot`. The regression requires every managed function directory plus
`sentinel-bot` and `sentinel-probe` to have that exact setting and fails stale
managed-function entries. This does not bypass authentication: those functions
still require their own internal secret, sweep secret or canonical device
proof inside the function.

Validation passed with the focused regression and the complete Sentinel Python
discovery suite at `94/94`. Full `tool/gates.sh` passed. No production
function deployment occurred; production gateway behavior, TLS/WAF/rate-budget
policy, credential provisioning, dispatch, execution and merge remain
unverified or unauthorized.

### 2026-12-16 managed-asset offboarding prerequisite

The remaining device-lifecycle database gap was reproducible in the pre-fix
migration chain: after migrations through 0058, the catalog probe returned
`f|f|f` for the offboarding evidence table, the public offboarding RPC and any
`offboard_asset` audit action. Owners could withdraw one enrollment or cancel
one invitation, but there was no terminal managed-asset authority-reduction
boundary.

Migration 0059 adds explicit managed-asset offboarding evidence. An owner or
administrator can call the narrow authenticated wrapper once per asset; the
private implementation requires read-committed isolation, current owner/admin
membership, an undeleted organization and a host/device asset, then takes the
same parent-before-child lock order as the other managed authority functions.
The first success writes one membership-attributed offboarding row, archives
the asset, revokes every unrevoked enrollment, withdraws outstanding
enrollment and rotation invitations, and writes protected audit evidence for
the offboarding and each side effect atomically. Exact retries preserve the
first timestamp and reconcile as `already_offboarded`; ordinary members,
foreign callers, missing assets and unsupported asset kinds are refused with
audit evidence. A trigger prevents clearing the archive marker while the
offboarding row exists. Secrets, token digests, public keys, signatures and
auth user identifiers are not copied into audit detail. This is terminal
database authority reduction only: it does not prove agent uninstall,
compromise recovery, network delivery, device stop/rollback, dispatch,
execution, data access or production connectivity.

Regression validation passed in fresh disposable PostgreSQL 18. The complete
Sentinel suite covered direct table privilege denial, forced audit-writer
failure rolling back evidence/archive/audit, owner acceptance, ordinary-member
and foreign-caller refusals, retry-safe preservation of the first timestamp,
membership attribution, archival, one enrollment revocation, withdrawal of one
enrollment invitation and one rotation invitation, refusal to unarchive with
SQLSTATE `23514`, refusal of new enrollment/rotation invitations, exact audit
outcome ordering and one audit row per side effect. The complete managed race
then passed, including four concurrent exact offboarding calls converging to
four true responses, one offboarding row, one `offboarded` audit row, three
`already_offboarded` retries, one enrollment revocation, one withdrawal of
each invitation kind, one archived asset and one audit row per side effect.
Live disposable PostgreSQL 18 + PostgREST 14.1 validation also passed: the
owner RPC returned `200 true`, exact retry returned `200 true`, a foreign
authenticated caller returned `200 false`, direct table access returned
`403/42501`, and the database held exactly one offboarding row, an archived
asset and the audit sequence `offboarded,already_offboarded,refused`.

Production agent uninstall/removal, compromise recovery, channel routing,
unknown-outcome reconciliation, dispatcher execution, deployment, production
migration and merge remain absent or unauthorized.

### 2026-12-16 persistent local offboarding laboratory prerequisite

The remaining Gate D laboratory gap was reproducible before implementation:
`Journal` had no `begin_offboarding_fixture` or
`record_offboarding_observation_fixture`, and the Linux firewall laboratory had
no restart-offboarding scenario (`False` for all three focused probes). The
journal could recover interrupted apply intent, but nothing durable represented
terminal local offboarding or blocked later work after an interrupted removal.

The POSIX journal fixture now has one private, durable offboarding lifecycle
row. Offboarding cannot begin while an apply/unknown operation is unresolved;
the same removal digest is an exact idempotent retry, including after restart
recovery leaves the outcome `unknown`; a conflicting digest is refused; and
ordinary operations are blocked while offboarding is in progress, unknown or
terminal. Restart recovery marks incomplete offboarding `unknown` rather than
success. Only exact removal evidence closes it as `offboarded`; false or
missing evidence leaves it unresolved. This remains a local journal fixture,
not service uninstall, compromise recovery or production agent evidence.

The disposable Linux firewall laboratory now drives that journal against real
nftables kernel state inside the isolated namespace. In one drill the helper
removes the table and crashes before recording the outcome; restart recovery
requires exact removal evidence before terminal closure. In the other the
helper crashes before removal; the remaining policy cannot close offboarding,
ordinary retry is blocked, an exact offboarding retry removes the policy, and
only then does exact evidence close the terminal state. Both drills verify
restored loopback service/management connectivity and that terminal
offboarding blocks a later ordinary operation.

Strict validation passed all ten `NativeLab` tests with no skips
(`bash tool/sentinel_validate.sh native`). The focused journal suite passed
`10/10`; Sentinel Python discovery passed `97/97`; Node fixture/service tests
passed `64/64`; and the Rust management laboratory passed `12/12`. Production
service uninstall/removal, production-agent crash recovery, physical or
production external-network loss, kernel/power interruption, independent
remote observation outside the cross-namespace laboratory, deployment,
execution and production migration remain absent or unauthorized.

### 2026-12-16 verifier transport configuration hardening

The internal verifier transport boundary was reproducibly permissive before
implementation: `verifierRestConfig` accepted
`http://db.example.com/rest/v1` with a configured verifier credential
(`plaintext_remote_accepted=true`). That misconfiguration could have placed
verifier credentials and managed proof traffic on plaintext non-loopback
transport if a deployment or local environment supplied the wrong base URL.

The shared source-tree configuration now parses and validates the exact REST
base before any managed verifier endpoint uses it. HTTPS is required outside
loopback; plaintext HTTP is accepted only for loopback disposable validation
(`127.0.0.0/8`, `localhost` or `::1`). Credentials, query strings, fragments,
surrounding whitespace, malformed URLs and non-HTTP schemes are refused, and
the same validation applies whether `SUPABASE_REST_URL` is explicit or the
REST address is derived from `SUPABASE_URL`. The focused probe now reports
`plaintext_remote_accepted=false`; the new transport regression suite passes
five direct cases plus a command-endpoint regression proving no database call
occurs after insecure configuration, `deno task check` passes, and the
complete Sentinel Deno suite passes `58/58` tests (`96` steps). This is
configuration validation in source, not evidence of production TLS
termination, certificate chains, edge routing, credential custody or a
reviewed deployment/WAF policy.

Before implementation, the migrated Sentinel database had no command-admission
function or command/receipt tables (`f|f|f` in the pre-fix probe). After the
migration, disposable PostgreSQL 18 passed the complete Sentinel suite,
including emergency-stop refusal, unreviewed-plan refusal, malformed signature,
signer-key retry conflicts and device-key mismatch refusal, exact admission retry
reconciliation, conflicting nonce/plan rejection, exact receipt retry
reconciliation, receipt nonce reuse rejection within and across commands,
fractional-timestamp refusal, grant-revocation outcome evidence,
enrollment-withdrawal receipt rejection, terminal-outcome conflict rejection
and direct service rewrite refusal for the emergency stop. The
updated managed race passed: six concurrent distinct admissions produced
exactly one stored command, and six concurrent exact receipt retries all
reconciled to one stored receipt.

Before the signer trust-anchor follow-up above, this boundary had no
signature-verification endpoint, canonical command envelope implementation,
tenant-scoped signer registry or dedicated scoped principal. At that point the
endpoint was absent. The canonical verifier libraries, signer registry,
no-login database principals, internal command-admission endpoint, device
receipt endpoint, tenant-bound enrollment verifier endpoint and dedicated
enrollment database principal now exist only as inert prerequisites. There is
still no deployed
verifier credential/JWT, dispatch service, device executor, native adapter,
production migration or permission to change a client device. SQL cannot
verify either Ed25519 signature itself.

## 2026-12-15 native firewall laboratory update

The disposable Linux firewall laboratory now exercises real nftables kernel
state only inside a fresh user/network namespace. In addition to the original
parent-namespace refusal, baseline loopback and exact rule apply/restore
checks, it covers validation refusal of a syntactically invalid batch before
kernel mutation, refusal of a management-port-blocking rule before apply,
abrupt helper-process termination after a real applied mutation, an injected
partial firewall state followed by the same abrupt termination, and a
fault-injected extra rule that removes the loopback management path.

Restart recovery starts from durable intent marked `unknown`. An applied rule
is closed only when exact kernel rule evidence exists and no extra rule is
present. The partial and management-loss states cannot be closed as success,
block retry and are rolled back without leaving policy state or damaging
service/management connectivity.

This runner now has the required unshare, iproute2, nftables and Rust tools.
Strict native validation executed all eight `NativeLab` tests with no skips.
The companion validation modes passed 64 Python fixture tests, 47 Node
fixture/service tests and the 12 Rust management-laboratory tests. These are
laboratory results, not production adapter evidence: the network namespace
has no external network, the interruption is an abrupt helper-process exit
rather than a kernel, power or production-agent crash, and the partial state
is injected. Windows and macOS are unvalidated, and there is still no signed
dispatch, device agent, production firewall adapter, persistent offboarding
drill or permission to change any client or host.

## 2026-12-19 managed-enrollment status read model

Migration 0060 adds the first real product-facing read model for managed
enrollment control. An owner or administrator can read one point-in-time
authority snapshot for a host or device: whether it is enrollable, the newest
enrollment's lifecycle state (`none`, `active`, `expired` or `revoked`), the
newest invitation's lifecycle state (`none`, `outstanding`, `expired`,
`withdrawn` or `consumed`), and only the active enrollment or outstanding
invitation identifier needed for withdrawal or cancellation plus its exact
expiry. Ordinary members, foreign callers, signed-out callers, the broad
service role and the internal verifier/dispatcher/exporter principals receive
no access. Missing assets are hidden rather than enumerable; direct
foreign-asset isolation is now product-integration evidence in validation 0106.

The read model deliberately omits invitation secrets, token digests, public
or private keys, command parameters and execution capability. It is database
authority state only: it does not claim network reachability, device health,
agent installation, dispatch, rollback or execution. Asset, enrollment and
invitation facts are read in one SQL statement inside explicitly stable
wrapper/implementation functions, so they share one read-committed snapshot
rather than being assembled from different committed instants. Expiry values
remain RFC 3339 JSON text for client parsers. Migration 0061 corrects
`enrollable` so an organization pending deletion is not offered as enrollable,
matching invitation issuance.

## 2026-12-19 managed product-control integration

Validation 0106 adds the first end-to-end product slice over that read model:
Sentinel core methods, both binding surfaces, owner/admin asset-screen
status/actions, bilingual copy and disposable live PostgreSQL/PostgREST proof.
The real core mints, reads, cancels and reissues invitations and revokes an
active enrollment with exact retry; a foreign tenant's asset is not
enumerable. The one-time secret is never persisted and stays visible if the
post-mint status reread fails. The active enrollment in that drill is still a
direct disposable SQL fixture because the proof-bearing enrollment endpoint
and device agent remain non-deployed. This slice does not prove device key
generation, agent installation, network delivery, dispatch, rollback,
execution, offboarding uninstall, production credentials/TLS/WAF or physical
devices.

## 2026-12-19 managed offboarding product control

Validation 0107 extends the first product-control slice to terminal managed
asset offboarding. Migration 0062 exposes the terminal offboarding fact in the
same administrator-only status snapshot; the core offboards through the real
RPC, treats the operation as exact under retry, and synchronizes the
server-archived asset back into the encrypted local estate. The asset screen
shows offboarding as terminal authority state and does not offer ordinary
unarchive for an offboarded host or device. Disposable PostgreSQL/PostgREST
evidence proves exact repeated offboarding, one immutable evidence row,
archival, revocation/invitation withdrawal and local reconciliation. This is
still database-authority reduction only: it does not prove agent uninstall,
compromise recovery, network delivery, device stop/rollback, dispatch,
execution, production credentials/TLS/WAF or physical devices.

## 2026-12-19 tenant-visible managed-audit export

Validation 0108 integrates the managed-audit export into the product. The
core downloads bounded tenant pages from genesis, verifies exact page/row
shape, cursor continuity, PostgreSQL `detail_text`, SHA-256 row preimages and
chain links, and returns one JSON array of exact server pages. Sentinel
Settings exposes it only to owners/admins, with bilingual copy that limits
the claim to database evidence and saves through the owner-only export path.
The independent Python verifier accepts that product file and verified 12
real rows produced through disposable PostgreSQL/PostgREST/core integration.
This closes only tenant-visible database-evidence export access. It does not
prove network delivery, execution, rollback, uninstall, production archival
credentials/scheduling/transport/retention, large-archive streaming,
production deployment or physical devices.

## 2026-12-19 managed-plan review read model

Validation 0109 adds migration 0063, an administrator-only bounded keyset read
model for exact managed-plan review evidence. It exposes immutable plan,
parameter, policy, membership-scoped provenance, enrollment/grant expiry and
revocation, approval, withdrawal and review-reservation facts without direct
authority-table access, auth user identifiers, secrets or device key material.
Disposable SQL, concurrent pagination, rollback and live PostgREST evidence
passed. This is only the backend read-model prerequisite for plan approval
surfaces: it is not core/binding/UI integration, an approval action surface,
command admission, dispatch, execution, deployment or release authorization.

## 2026-12-19 managed-plan review product surface

Validation 0110 integrates migration 0063's read model into the product. The
owning Sentinel core strictly validates exact page/row shape, cursor ordering,
parameter bytes/digest and the sole typed loopback-drop payload before typed
review records reach Flutter bridge, UniFFI or the asset screen. The bilingual
surface shows exact plan/operation/expiry/digest/approval/withdrawal/reservation
evidence and pages through server cursors without exposing secrets or auth-user
identifiers. Disposable live PostgreSQL/PostgREST/core evidence passed.
Validation 0111 adds confirmed approval/withdrawal actions binding the exact
reviewed identifier, digest and immutable plan expiry, with exact retry and live
disposable evidence. Validation 0112 adds the confirmed review-reservation
product action for an exact approved plan, still evidence only. These remain
database authority mutations only: command admission, dispatch, execution,
deployment and release remain separate.

## 2026-12-20 emergency managed-execution pause product control

Validation 0113 adds migration 0065 and integrates the administrator-only
emergency-pause status/control surface through Sentinel core, both binding
surfaces and Settings. The status snapshot carries only the exact organization,
paused state and first pause timestamp. The confirmed pause/resume action uses
the pre-existing exact-retry server control and rereads server state after a
mutation. Disposable PostgreSQL/PostgREST evidence proves initial unpaused
state, exact pause retry timestamp preservation, resume, exact resume retry,
foreign-caller denial and protected audit outcomes. This is database authority
evidence/control only: it is not command admission integration, dispatch,
network delivery, device stop, rollback, execution, deployment or release
authorization.

## 2026-12-20 disposable agent enrollment key custody and proof

Validation 0114 adds the POSIX agent laboratory's first reusable device-key
custody primitive. It keeps one Ed25519 device identity in a strict owner-only
non-symlink file, converges concurrent first creation atomically, validates the
stored public key against the seed, and signs the exact canonical V2 enrollment
proof. Disposable PostgreSQL/PostgREST/Deno endpoint evidence used that object
rather than harness-inline proof construction and proved concurrent exact
enrollment convergence plus wrong-token/conflicting-key refusal. Pinned
`cryptography==51.0.1` is now a documented Sentinel Python validation
dependency. This remains a disposable laboratory primitive only: it is not
production keychain custody, hardware-backed storage, renewal/rotation signing,
network transport, an installable agent, execution, deployment or release
approval.

## 2026-12-20 disposable agent enrollment-renewal proof

Validation 0115 extends the laboratory device key with canonical
enrollment-renewal proof generation. Disposable PostgreSQL/PostgREST/Deno
evidence enrolled a fresh random key, then used the implemented agent object
rather than harness-inline proof construction: concurrent exact renewals
reconciled to one response, a tampered envelope and never-admitted stale proof
were refused, and an exact post-expiry retry reconciled without extending the
enrollment twice. This remains signing only. Renewal scheduling/persistence,
production key custody, key rotation, network transport, an installable agent,
execution, deployment and release approval remain open.

## 2026-12-20 disposable agent signed-receipt proof

Validation 0116 extends the same laboratory device key with canonical
signed-receipt generation. Disposable PostgreSQL/PostgREST/Deno evidence
admitted a real signed command, loaded a fresh random device identity through
owner-only custody, and submitted the implemented object's receipt transport:
the first receipt recorded, concurrent exact retries reconciled, tampered,
wrong-key and unknown-command submissions were refused, post-revocation exact
retry reconciled, and new post-revocation evidence was refused without adding
a row. This remains receipt signing only. Command dispatch/execution,
independent host verification, truthful executor outcomes, renewal scheduling,
rotation, network transport, an installable agent, deployment and release
approval remain open.

## 2026-12-20 disposable agent signed-command verification

Validation 0117 adds fail-closed agent-side verification of the canonical
signed-command transport: exact envelope/carriers, parameter digest, freshness
window and Ed25519 signature. Disposable PostgreSQL/PostgREST/Deno evidence
verified the exact live command before admission, refused tampered
capability/parameters and expired evaluation, then admitted through the real
endpoint with concurrent exact-retry reconciliation. This remains
cryptographic transport verification only. Signer-registry authority, replay
consumption, dispatch, execution, independent host verification, network
transport, an installable agent, deployment and release approval remain open.

## 2026-12-20 disposable agent verified-command replay state

Validation 0118 binds verified command digests to the laboratory's durable
journal. Restart, thread and process evidence converges one exact command to
one persisted intent, exact retries report the persisted state without
duplicate execution authority, altered validly signed reuse is refused, and
terminal offboarding blocks new intent. Disposable endpoint evidence used a
real signed command admitted through PostgreSQL/PostgREST/Deno. This remains
local replay state only. Dispatch, execution, signer authority lookup,
independent verification, truthful executor outcomes, renewal scheduling,
rotation, network transport, an installable agent, deployment and release
approval remain open.

## 2026-12-20 disposable agent enrollment-rotation proof

Validation 0119 extends the laboratory device key with canonical dual-signed
enrollment-rotation proof generation. Disposable PostgreSQL/PostgREST/Deno
evidence used the implemented object for enrollment, rotation and renewal:
concurrent exact rotation retries reconciled, tampered/wrong-token/wrong-key
submissions were refused, key reuse was refused, post-rotation renewal by the
replacement key succeeded, post-revocation exact retry reconciled and new
post-revocation rotation was refused. This remains rotation signing only. Safe
local custody replacement, lost-response recovery, renewal scheduling,
dispatch, execution, network transport, an installable agent, deployment and
release approval remain open.

## 2026-12-20 disposable agent rotation custody replacement

Validation 0120 adds crash-aware rotation custody state to the POSIX
laboratory. Preparation stores the replacement seed and cryptographically
verified exact proof in one strict owner-only state file before submission;
exact preparation retries converge, pending proofs survive interruption, commit
requires exact endpoint acceptance before atomic active-key replacement, abort
removes only a matching uncommitted replacement, recovery distinguishes
none/pending/committed/inconsistent, and orphaned temporary files are cleaned
under the lifecycle lock. Disposable endpoint evidence committed custody,
reloaded the replacement key and renewed with it. This remains laboratory
custody only. Production keychain/hardware-backed custody, automatic network
transport/retry scheduling, operator abort policy, renewal scheduling,
dispatch, execution, installable-agent integration, deployment and release
approval remain open.

## 2026-12-20 disposable agent durable renewal retry

Validation 0121 adds durable exact-retry state for renewal proofs. Preparation
atomically stores the cryptographically verified proof before submission;
repeated preparation converges, pending proofs survive interruption and key
rotation, exact endpoint acceptance is required before retry state clears,
abort removes only the matching proof, recovery distinguishes
none/pending/inconsistent, and malformed explicit-zone timestamps cannot clear
state. Disposable endpoint evidence committed renewal state and preserved all
exact-retry/refusal behavior. Automatic scheduling, durable schedule storage,
service loops, server status polling, production custody, dispatch, execution,
installable-agent integration, deployment and release approval remain open.

## 2026-12-20 enrollment expiry scheduling input

Validation 0122 adds migration 0066 and returns `enrolled_through` from the
proof-bound enrollment endpoint. The expiry lookup is stable, exact-scoped and
executable only by the dedicated enrollment verifier; endpoint failure or
malformed timestamp evidence fails closed, while exact consumption retry still
reconciles. Disposable PostgreSQL/PostgREST/Deno evidence matched the response
to PostgreSQL expiry at microsecond precision. This is scheduling input only.
Agent-side schedule storage/due calculation, automatic service loops, server
status polling, production custody/transport, dispatch, execution,
installable-agent integration, deployment and release approval remain open.

## 2026-12-20 durable enrollment renewal schedule input

Validation 0123 records the server-approved enrollment expiry in strict
owner-only atomic local state and orders renewal acceptance reconciliation so
that state advances before retry state is removed. Exact retries reconcile,
older duplicate timestamps cannot regress the record, conflicting enrolled
scope fails closed, and disposable endpoint validation proved the initial and
renewed timestamps end-to-end. This is durable scheduling input only. There is
still no automatic due-timing policy, timer, backoff/jitter, daemon, service
loop, status polling, production custody/transport, dispatch, execution,
installable-agent integration, deployment or release approval.

## 2026-12-20 enrollment-renewal scheduler step

Validation 0143 adds the deterministic laboratory scheduler step and bounded
non-deployed renewal transport. The step validates the durable server-approved
schedule, serializes the complete laboratory step, prepares at most one
same-scope proof, retries durable pending exact evidence before any replacement
facts, reports expired/conflicting state without inventing authority, and
commits only exact endpoint acceptance. Live disposable
PostgreSQL/PostgREST/Deno evidence dropped one successful response deliberately,
retried the same proof, preserved exactly one renewal row and reached `not_due`
without further transport. This remains a manual deterministic primitive: there
is still no daemon, installable service, wake/timer strategy, backoff/jitter or
production timing policy, secure-time solution, production transport/custody,
dispatch, execution, deployment or release approval.

## 2026-12-20 enrollment-renewal service loop

Validation 0144 adds a disposable service loop above the deterministic renewal
step. A caller-supplied exact timing policy caps due wakes, retries transport
uncertainty with bounded exponential backoff and retry-only jitter, stops for
unenrolled/expired/conflicting states, halts on an explicit stop predicate and
fails closed on clock regression. Live disposable PostgreSQL/PostgREST/Deno
evidence dropped one successful response, recorded exactly one one-second retry
sleep, automatically retried the same proof and preserved exactly one renewal
row. This remains laboratory automation only: production timing/fleet-spread
policy, daemon/installable service supervision, power/wake integration,
secure-time source, production transport/custody, dispatch, execution,
deployment and release approval remain open.

## 2026-12-20 enrollment-status polling

Validation 0145 adds proof-bound read-only enrollment-status polling. The
laboratory device signs a fresh canonical status identity; the dedicated
enrollment verifier validates current-key/freshness/scope under SQL, consumes
the proof digest once and returns exact enrollment, organization, asset and
expiry facts. Exact replay is refused because no mutation needs a stale
snapshot reconciled; a lost response uses a newly signed proof. Successful
active responses reconcile server-approved expiry into the monotonic local
renewal schedule. Live disposable PostgreSQL/PostgREST/Deno evidence proved an
active response matching the renewed expiry, replay refusal, a fresh high-level
poll and exactly two accepted replay-cache rows. This remains one-shot
laboratory polling: production periodic policy, service integration,
daemon/installable supervision, secure time, production transport/custody,
dispatch, execution, deployment and release approval remain open.

## 2026-12-20 renewal service status integration

Validation 0146 composes proof-bound enrollment-status polling into the
disposable renewal service loop. Polling requires an exactly paired transport
and caller-supplied initial/interval cadence; no production timing policy is
invented. A durable pending renewal exact retry is reconciled before terminal
status may stop the loop. Otherwise fully active status facts reconcile expiry
before new renewal work, non-active control facts stop automatic renewal without
local deletion or remediation, and transport failure does not block renewal.
Live disposable PostgreSQL/PostgREST/Deno evidence used the service's own fresh
status proof, completed the dropped-response exact renewal retry, proved replay
refusal and preserved exactly three accepted replay-cache rows after service,
manual and high-level polls. Production periodic policy, daemon/installable
supervision, secure time, power/wake integration, production transport/custody,
dispatch, execution, deployment and release approval remain open.

## 2026-12-20 command-work enrolled-scope binding

Validation 0124 binds complete dispatcher work packages to the disposable
agent's active device key and validated enrolled tenant/asset/enrollment scope
before canonical signature verification and durable replay consumption. A real
disposable PostgreSQL/PostgREST/Deno command chain produced one work package
after preflight/recheck; the agent began it once, reconciled exact retry and
refused a correctly fingerprinted wrong-device substitution. This remains local
intent only. There is still no authenticated production transport, execution-time
server revalidation integrated into an execution channel, signer-pin provisioning/
compromise recovery, command execution, receipts for executed work,
independent host verification, production custody, installable-agent integration,
deployment or release approval.

## 2026-12-20 signed loopback-firewall laboratory execution

Validation 0125 connects the real disposable command chain to the Linux
firewall laboratory. The admitted dispatcher work package is scope/device-bound,
consumed only through first-begin intent, parsed against the exact registered
loopback-firewall policy, applied to real nftables state inside a new isolated
network namespace, and closed only after exact kernel evidence plus preserved
management connectivity. Exact retry reconciles but is not execution permission;
duplicate isolated execution was refused. This is a major disposable-lab proof,
not production execution. Truthful outcome taxonomy/reconciliation, receipt
submission, rollback/uninstall, kernel/power interruption drills for this newly
connected path, production transport/custody/service supervision, installable
agents, deployment and release approval remain open.

## 2026-12-20 truthful executor outcomes and signed receipt lifecycle

Validation 0126 connects the disposable signed-work chain to truthful local
executor outcomes and durable signed receipt retry state. Executor truth is
now recorded as refused/failed/partial, restart uncertainty remains unknown,
and only positive independent observation closes work as observed. Receipt
preparation derives its outcome from that journal, generates a fresh random
one-use nonce rather than consuming the command digest, persists the exact
signed proof before submission, and requires exact endpoint acceptance before
commit. Migration 0067 and the receipt endpoint now reconcile exact immutable
receipt retries after enrollment-key rotation from historical rotation key
evidence while still requiring the current key for new evidence. Disposable
live evidence covers success, unknown-to-succeeded progression, partial
evidence, exact retry, redispatch blocking and post-rotation reconciliation.
This is not production transport/custody/execution, independent remote host
verification, rollback/uninstall, interruption proof for the signed-work path,
or release approval.

## 2026-12-20 signed-work interruption recovery

Validation 0127 adds disposable signed-work crash and power-loss-model drills.
Recovery never treats exact retry as permission to execute again. A durable
mutation-start marker now distinguishes work that never entered mutation from
work whose post-restart absence is uncertain. Crash before mutation closes as
failed only after no policy state plus service/management connectivity are
positively verified; complete apply reconciles to observed only with exact
kernel/service/management evidence; partial apply rolls back before failed;
and the power-loss model remains unknown when mutation may have occurred but
reboot-cleared nftables state cannot prove whether apply happened before
reboot. Exact retry of already journaled work reconciles after execution
expiry without becoming execution authority; new expired commands remain
refused. Signed receipts are prepared from those journal outcomes. This is
still not production host power-loss evidence, production supervision,
managed rollback/uninstall, independent remote verification, production
transport or release approval.

## 2026-12-20 local signer-trust pinning

Validation 0128 fixes the reproduced self-authorizing package defect: a
correctly fingerprinted substituted signer previously reached `begun`. The
disposable agent now keeps strict owner-only tenant-scoped public signer pins
and requires the work package's key identity, public key and fingerprint to
match one exactly before canonical verification can create replay intent.
Exact pin recording converges, key overwrite and fingerprint rebinding are
refused, and malformed/cross-tenant/missing trust fails closed. Disposable
live command-chain evidence reran successfully with the pin provisioned in
the laboratory. This is only the local enforcement primitive: initial pin
provisioning authority, rotation distribution, signer compromise recovery,
production transport/custody/execution, independent verification and release
approval remain open.

## 2026-12-20 local signer revocation

Validation 0129 adds the disposable agent's monotonic local signer-revocation
primitive. Revocation-aware version 2 pin state keeps exact tenant/key/public-
key/fingerprint bindings, upgrades valid version 1 pins, refuses conflicting
key material and has no unrevoke operation. Re-recording an exact revoked pin
cannot clear the marker. A revoked signer cannot begin new command work, but
already journaled identical work can still reconcile as exact evidence with
`allow_new=False`; that reconciliation is not execution authority. This is not
a signed revocation artifact, compromise-detection proof, distribution channel,
pin replacement procedure, production custody/transport/execution or release
approval.

## 2026-12-20 signed loopback rollback laboratory evidence

Validation 0131 registers immutable host-firewall policy version 2 and proves
one exact signed rollback inside the disposable isolated nftables laboratory.
The adapter deletes the laboratory table only when its contents exactly match
the approved loopback service drop; extra or unknown laboratory-table rules
are refused rather than removed outside the approved parameters. Exact retry
cannot execute again, an already absent target cannot be falsely reported as a
performed rollback, closure requires table absence plus service/management
connectivity, and interruption recovery reconciles verified truth without
deleting again. A reproduced defect that stranded durable partial forward-drop
and rollback outcomes is fixed: later positive evidence can close them without
reexecution, while unverifiable state remains nonterminal. The backend now has
disposable SQL evidence for version-2
grant, typed plan, approval, review reservation, proof-bound command admission
and exact retry. This remains laboratory evidence only: production rollback,
uninstall, agent removal, complete host-firewall classification, production
transport/custody/execution, independent remote verification and release
approval remain open.

## 2026-12-20 disposable dispatcher transport

Validation 0132 makes the non-deployed dispatcher-preflight endpoint return the
exact signed work package only after its existing claim, cryptographic
validation and immediate authority recheck, and adds a bounded disposable
transport client that never follows redirects while carrying the internal
service secret. Live disposable PostgreSQL/PostgREST/Deno evidence carried one
version-2 rollback package into the POSIX agent laboratory, executed it inside
the isolated namespace, preserved one exact dispatch claim across transport
retry and refused duplicate execution. Validation 0133 extends that same
canonical drill through the real receipt endpoint: exact signed receipt retry
stores one terminal row, local retry state commits only after exact acceptance,
and terminal receipt evidence blocks a later dispatcher request without erasing
the original claim. Validation 0134 adds the post-claim cancellation boundary:
one distinct signed command is transported once, owner cancellation is recorded
before execution, and a repeated dispatcher request is refused without erasing
the claim or cancellation evidence. Cancellation cannot recall transported
bytes or stop host work already begun. Validation 0135 adds interrupted-work
evidence progression: a real namespace mutation is interrupted before outcome
recording in the crash model, durable `unknown` receipt evidence is accepted and blocks
redispatch, exact kernel/connectivity recovery closes without reexecution, and
a distinct terminal receipt is appended without erasing the nonterminal row.
The shared secret is only internal caller authentication.
This is not production transport, service identity, execution-channel routing,
TLS/deployment evidence, independent host verification or authority at a later
execution instant.

## Gate A — repositories and runners

Obtain backend Developer access with permission to create a branch and MR,
and restore shared CI or provision the existing platform local runner.
Use dedicated disposable Linux lab hosts with a supported kernel, Python,
the pinned cryptography primitive recorded in the toolchain table, iproute2,
unshare and nftables. Do not run native tests against production
hosts. Provision Rust matching the platform toolchain and PostgreSQL
matching the backend environment, plus Deno for backend tests. On the
platform, the dedicated lab runner must carry tag sentinel-disposable-lab;
set SENTINEL_NATIVE_LAB_RUNNER=1 only after provisioning.

From a checkout of the engineering branch:

```sh
bash tool/sentinel_validate.sh local
bash tool/sentinel_validate.sh rust
bash tool/sentinel_validate.sh native
```

The last command must pass every current test, not skip any. Run normal
platform gates too (Rust, Dart, docs, bindings, assistant and wording).
A green fixture run does not permit native release.

## Gate B — backend transfer and validation

The candidate transfer is complete in `backends/sentinel` as migrations
0015–0067; no separate candidate SQL copy remains the source of truth. The
complete-chain test is `backends/sentinel/supabase/tests/managed_protection_test.sql`,
included by `sentinel_test.sql`, and `managed_race.sh` is run by the local
`sentinel-sql` backend check. Keep validating on a fresh disposable database
with the product's normal `sentinel-sql` check. Do not apply any migration to
production.

Concurrent multi-session coverage now includes replacement invitations,
overlapping role removal, organization deletion and asset archival, and
enrollment withdrawal. Migration transaction rollback/failure behavior is
covered by the static migration contract and `managed_migration_rollback.sh`.
Role inheritance, security-definer ownership/search paths, privileges,
foreign-key lock behavior and Supabase API exposure are reviewed and pinned by
catalog assertions through migration 0065. Gate B's disposable backend-transfer
review is therefore complete; it is not production migration, deployment or
execution approval. Existing enrollment rows must never be silently migrated
across incompatible key or proof formats.

## Gate C — close authorization gaps before dispatch

The following are blockers, not future optional polish:

1. The source-tree verifier endpoints now have bounded parsing/proof or
   secret checks, instance-local prefilters, database-backed distributed
   fixed-minute defensive ceilings and dedicated database principals validated
   against disposable PostgreSQL/PostgREST; enrollment, renewal and rotation
   verify their exact canonical proofs. Source configuration now pins
   `verify_jwt = false` for every in-band proof/secret-authenticated function,
   but that is not deployed evidence. Source configuration now also refuses
   plaintext non-loopback verifier REST transport, while still requiring
   verified production TLS termination/deployment configuration,
   production credential provisioning/custody and a reviewed rotation
   procedure, a reviewed production edge/WAF/rate-budget policy and the
   remaining device lifecycle:
   provisioning hardening, compromise recovery and actual agent
   uninstall/removal. Proof-bound renewal, administrator-authorized rotation,
   invitation cancellation, command-cancellation evidence and terminal
   database offboarding now exist only as validated non-deployed prerequisites.
   The broad service role has no proof-trusting consumption grant; keep it that
   way. Keep private keys on the device.
2. Define and evidence production per-capability policy schemas before any
   adapter uses them. Migration 0029 implements the immutable registry and one
   inert disposable-laboratory host-firewall format; production firewall and
   every other capability still have no released schema. Policy capability and
   version are already derived from the current server grant, not caller input,
   and exact bytes are validated in plan creation. Still required: reviewed
   production semantics, administrator or expressly delegated authority rules,
   tenant-pause treatment at every relevant stage, device binding, grant
   bounds and expiry. Delegated semantics are not implemented or invented.
3. Build dispatch and recovery on top of the inert atomic admission boundary.
   Migration 0024 now covers unique command/approval identities, exact retry,
   one-use nonces, authority-chain locking, five-minute freshness and
   concurrent admission/receipt/revocation evidence. Migration 0035 adds an
   atomic first-dispatch claim that revalidates current authority, cancellation,
   signer state, expiry and receipt absence in the claim transaction; partial
   or unknown receipts fail closed rather than being automatically retried.
   Migration 0036 adds the dispatcher-only pre-execution authority recheck;
   `ready` is only a serialized database check at that instant. Migration 0038
   and the non-deployed preflight endpoint now validate the required claim,
   exact work-package verification and immediate recheck ordering in disposable
   integration, plus a distributed dispatcher defensive ceiling. Validation 0132
   adds one bounded disposable internal transport client and live proof that the
   endpoint's exact signed work package reaches the laboratory agent;
   validation 0133 extends that drill through exact signed receipt acceptance
   and post-receipt redispatch refusal, and validation 0134 proves post-claim
   owner cancellation makes a repeated dispatcher request fail closed, and
   validation 0135 proves nonterminal receipt evidence blocks redispatch while
   still permitting later truthful terminal evidence. Validation 0137 adds a
   separate least-privilege disposable execution-precheck channel that never
   claims or carries work and proves ready/cancelled authority immediately
   before the laboratory execution decision. Still required: rollout budgets,
   production audit-archival credentials, scheduling, immutable transport and
   retention surfaces, production dispatcher credentials/service identity, a
   production execution-channel routing design, a production channel caller
   that performs the same verification/recheck atomically enough for its
   transport, and explicit unknown-outcome reconciliation before any retry. Migration 0034 records cancellation
   evidence and preserves truthful terminal outcomes, but no deployed
   dispatcher or execution channel acts on it. Reservation for review is not
   permission to execute, and neither a database claim nor a `ready` recheck
   is network dispatch or device execution.
4. Establish scoped release trust, production service identity, distributed
   rate limiting, credential rotation and secure transport. The tenant-scoped
   signer registry, canonical command/receipt verifier libraries, internal
   command-admission endpoint, device receipt endpoint and enrollment endpoint
   with separate command/receipt/enrollment database principals now exist only
   as inert prerequisites; freshness and SQL replay detection are implemented.
   Internal command, dispatcher-preflight and audit-export callers now have a
   one-previous-secret rotation-overlap primitive, and their shared REST
   configuration fails closed for plaintext non-loopback transport. Production
   credential custody, provisioning, JWT rotation, retirement timing and
   verified TLS termination/deployment transport are not established. Keep
   audit metadata minimal; do not store secrets.
   Tenant-isolated tamper-evident export independent of estate cascade
   deletion, the non-deployed exporter endpoint, independent verifier, local
   archival primitive and completeness anchor are prerequisites only. Still
   establish production archival credentials, scheduling, immutable transport
   and reviewed retention/purge semantics.

## Gate D — native firewall first

Implement the smallest supported native firewall adapter in the actual
agent. Use typed operations, minimum privilege, durable intent, exact
snapshot, management connectivity, verified recovery and independent
post-apply observation. Verify native package provenance, compatibility
and rollback floor. The disposable Linux laboratory now covers exact
apply/restore, management-connectivity preflight refusal, invalid-input
refusal, abrupt-process restart recovery, loopback management-loss recovery,
injected partial-state rollback and one signed exact loopback rollback in a
real namespace. Its durable journal
now also covers interrupted terminal policy-removal offboarding, exact retry
and evidence-bound closure. A separate cross-namespace drill covers external
service loss while preserving management connectivity, loss of that management
path, fail-closed unknown-state recovery and rollback; it still proves only
those laboratory behaviors. Still required before any adapter claim:
production-agent crash recovery, production
service uninstall/removal, physical or production external-network-loss
evidence, independent remote observation outside the cross-namespace
laboratory, package provenance/compatibility evidence and production-shaped
privilege separation. Validation 0127 adds signed-work crash/power-loss-model
recovery drills in the disposable namespace, but production-agent crash
recovery, physical host power interruption and production service recovery
remain unproven. Do not enable encryption until the firewall vertical
slice is verified and an independent native encryption recovery and
interruption laboratory passes. Other control families follow ADR-0037
dependency order, not a blanket release.

## Gate E — product integration and release

Add real enrollment and managed-control status surfaces to Sentinel with
bilingual accessible strings, clear approval, revocation and recovery
states; never show fixtures as customer data. Validation 0106 completes the
first managed enrollment/invitation status, cancellation and revocation
slice, including disposable tenant-isolation evidence. Validation 0107 adds
client product control for terminal database-authority offboarding with exact
retry and local archive reconciliation. Validation 0108 adds tenant-visible
managed-audit export with client and independent hash-chain verification.
Validation 0109 adds the backend read-model prerequisite, validation 0110 adds
its strictly validated review/read product surface, validation 0111 adds its
confirmed approval/withdrawal product actions, validation 0112 adds its
confirmed review-reservation product action, and validation 0113 adds the
administrator-only emergency-pause status/control surface. Validation 0114 adds
the disposable POSIX laboratory's owner-only enrollment-key custody and
canonical enrollment proof primitive; validation 0115 adds its canonical
renewal-proof signing, validation 0116 adds canonical signed-receipt
generation, validation 0117 adds agent-side signed-command transport
verification, validation 0118 binds verified commands to durable local
replay state, and validation 0119 adds canonical dual-signed enrollment
rotation proofs, while validation 0120 adds crash-aware POSIX-lab rotation
custody replacement, and validation 0121 adds durable exact-retry renewal
state, validation 0122 exposes server enrollment expiry, validation 0123
persists that server-approved expiry as local scheduling input, and validation
0124 binds complete signed command work packages to enrolled scope/device replay
intent, and validation 0125 proves one signed loopback-firewall package in the
isolated native laboratory. Validation 0126 adds truthful disposable executor
outcomes, durable signed receipt exact retry, nonterminal-to-terminal receipt
progression and post-rotation exact receipt reconciliation. Validation 0127
adds signed-work interruption recovery and power-loss-model truthfulness in
the disposable namespace. Validation 0128 adds local tenant-scoped signer-pin
enforcement for command-work acceptance, validation 0129 adds monotonic
local signer revocation while preserving exact evidence reconciliation without
new execution authority, validation 0131 adds disposable signed exact
loopback rollback/recovery evidence, validation 0132 adds authenticated
disposable dispatcher transport of that exact signed work package into the
laboratory agent, validation 0133 extends the same drill through exact
signed receipt acceptance and post-receipt redispatch refusal, and validation
0134 adds post-claim cancellation transport refusal, validation 0135 adds
interrupted-work nonterminal-to-terminal receipt progression, validation 0137
adds the separate disposable execution-time recheck channel, and validation
0143 adds the deterministic enrollment-renewal scheduler step, validation
0144 adds its disposable service-loop timing automation, validation 0145
adds proof-bound one-shot enrollment-status polling, and validation 0146 adds
its caller-timed disposable service integration. They do not complete
production/installable custody integration, production automatic transport or
renewal scheduling policy/timers, production dispatch/execution channels,
production rollback/uninstall, signer-pin provisioning/compromise recovery,
independent host verification, production key custody, production archival
credentials/scheduling/transport, large-archive streaming,
managed enrollment execution, operator/native uninstall or offboarding
recovery, signed updates or the physical/browser matrix. Connect independent
verification to existing finding rules without changing the read-only probe
path or model verdict restrictions. Test tenant isolation, operator/native
offboarding recovery, absence/error handling and signed updates. Operator/native uninstall,
compromise recovery and device-side offboarding evidence remain separate
release prerequisites.
Run normal product/backend CI, native platform tests and documented
smoke checks; review evidence against ADR-0037. Merge reviewed code through
the normal MRs only after relevant checks pass. Keep all execution feature
flags off until the corresponding capability's release evidence exists.
No actual client changes are authorized by an architecture decision or
this handoff alone.

## Execution brief for the next coding agent

Work from MR !146 and the backend baseline above. Complete Gates A–E in
dependency order without asking for routine approval between steps.
Make small reviewable commits, test the real backend and native agent
rather than expanding disconnected simulations, report actual results
and blockers, and never claim a skipped gate passed. Escalate only
missing access, infrastructure or materially new client authorization.
Do not bypass CI or deploy candidate SQL to live tenants. Stop at an
unresolvable gate rather than fabricate execution evidence.
