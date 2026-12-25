# Validation 0145: Sentinel enrollment-status polling

Date: 2026-12-20

## Scope

This validation adds proof-bound, read-only enrollment-status polling for the
disposable Sentinel agent laboratory. A device signs a fresh canonical status
request; the dedicated enrollment verifier checks that proof through a real
non-deployed edge handler and disposable PostgreSQL/PostgREST, consumes the
proof identity once, and returns exact scoped control facts. A successful
active response reconciles the server-approved enrollment expiry into the
agent's existing monotonic local renewal schedule.

The evidence uses disposable PostgreSQL 18, PostgREST 14.1 and copied edge
source. It is not production status polling, daemon/service integration,
production transport, deployment evidence, device-health proof, execution
authority or independent host verification.

## Reproduction and root cause

Before implementation, the checkout reproducibly had no status-polling
boundary:

```text
status migration: MISSING
status endpoint: MISSING
agent status proof: MISSING
```

Validations 0143 and 0144 could renew on a schedule, but the agent had no
proof-bound way to ask whether its enrollment was still active, expired or
revoked, whether its organization was pending deletion, or whether its asset
was archived or unsupported. The root cause was an incomplete agent lifecycle
reconciliation implementation, not a defect in the renewal scheduler or service
loop. Implementing this slice exposed no product-code defect in those existing
boundaries.

The first live status attempt failed because the harness incorrectly reused the
renewal service's artificial future clock as the proof issue time. The proof
was legitimately refused as future-dated; the harness was corrected to use the
real clock. That was a test-fixture defect, not endpoint or SQL acceptance
evidence and not a product defect.

## Implemented correction

`tool/sentinel_agent_lab.py` now signs canonical
`DUTIVA-SENTINEL-ENROLLMENT-STATUS-V1` proofs. The exact envelope binds a fresh
status identity, tenant, asset, enrollment, current key fingerprint and a
positive whole-second freshness window no longer than 300 seconds. Python and
Deno share one fixed cross-runtime vector and digest.

`tool/sentinel_enrollment_status_lab.py` validates exact response shape and
state vocabulary, uses the shared HTTPS/loopback-only no-redirect transport
boundary, and implements one read-only poll. Each poll signs a fresh identity.
`transport_failed` covers network failure, refusal and replay without claiming
a server state; a returned but malformed/conflicting response is
`invalid_status`. A successful active/active/active response is passed through
the existing monotonic schedule recorder, so newer server-approved expiry
advances local scheduling while older or duplicate timestamps cannot regress
it. Terminal or unavailable control states are returned without inventing
local deletion, recovery, remediation or service-stop policy.

Migration `0070_enrollment_status_verifier.sql` adds a narrow volatile RPC for
the dedicated `sentinel_enrollment_verifier` only. SQL validates exact scope,
freshness, current-key binding and timestamp shape in the enrollment row lock,
consumes one proof digest in a short-lived replay cache, and refuses even an
exact replay. Because status polling is read-only, there is no mutation whose
exact retry must be reconciled; the device signs a fresh proof instead of
receiving a stale snapshot. Expired replay rows are pruned only after they can
no longer be accepted. The cache is not audit evidence and does not store the
signature.

The RPC returns exactly `status_id`, `enrollment_state`,
`organization_state`, `asset_state` and `enrolled_through`. Enrollment state
is `active`, `expired` or `revoked`; organization state is `active` or
`deletion_requested`; asset state is `active`, `archived` or `unsupported`.
The non-deployed `sentinel-managed-enrollment-status` edge function verifies
the canonical signature and freshness before calling that RPC, validates the
exact five-field RPC outcome, and returns only the reviewed six-field transport
response. Its instance-local and database-backed rate ceilings use the same
enrollment verifier boundary.

## Regression evidence

Focused `sentinel_enrollment_status_lab_test` validation passed 9/9 tests,
covering exact state vocabulary, malformed/oversized responses, fixed
cross-runtime proof/digest, unenrolled no-transport behavior, exact proof
facts, fresh identities, transport failure versus invalid returned status,
input boundaries, the remote-plain-HTTP refusal, schedule advancement and no
schedule regression.

Canonical `bash tool/sentinel_validate.sh python` passed 197/197 tests.

`python3 tool/sentinel_enrollment_status_mutation_test.py` passed its
unmutated control and detected all six mutations:

- reusing rather than freshening status identity;
- accepting the wrong returned status identity;
- inventing proof while unenrolled;
- accepting an unknown enrollment state;
- dropping active-status schedule reconciliation; and
- changing the canonical proof domain.

Canonical `bash tool/backend_checks_local.sh sentinel-sql` passed, including
exact internal public allowlists and privilege counts, no verifier table
privileges, volatile wrapper/implementation markings, active status shape and
expiry, exact replay refusal, wrong-key/scope/stale/future/overlong-proof
refusal, no replay consumption for refused proofs, expired-cache pruning,
truthful deletion-requested/archived/revoked/expired/unsupported states, and
migration rollback/race suites.

Canonical `bash tool/backend_checks_local.sh sentinel-deno` passed 81 tests
(117 steps), including the fixed cross-runtime status vector, tamper/wrong-key
refusal, exact RPC arguments, malformed-transport fail-before-database
behavior, stale-proof refusal before database access, SQL-refusal and malformed
success fail-closed behavior, and both rate-limit layers.

Canonical `bash tool/backend_checks_local.sh sentinel-live` passed against
real disposable PostgreSQL/PostgREST/Deno. The drill printed:

```text
evidence renewal_service exact_retry=true rows=1 sleeps=1 status_poll=true replay_refused=true renewed_through=2027-01-19T18:02:08.239761+00:00
evidence dispatch_transport rollback_observed=true exact_claim_rows=1 execution_recheck=ready/refused duplicate_execution_refused=true post_claim_cancel_refused=true unknown_to_terminal_receipt=true receipt_exact_retry_rows=1 redispatch_refused=true
SENTINEL LIVE DISPATCH TRANSPORT PASSED
SENTINEL LIVE POSTGREST CORE PASSED
```

In that drill, the first manually submitted status proof returned active
organization/asset/enrollment state and exactly the renewed expiry. Repeating
the same proof was refused. The high-level agent poll then signed a distinct
fresh identity, received active status, and PostgreSQL held exactly two replay
cache rows for the enrollment: one for each accepted distinct proof and none
for the replay.

Canonical `bash tool/sentinel_validate.sh native` passed 18/18 isolated
Linux laboratory tests. `python3 tool/sentinel_config_test.py`,
`python3 tool/backend_edge_config_test.py`,
`python3 tool/request_envelope_contract_test.py`,
`python3 tool/sentinel_migration_contract_test.py` and
`python3 tool/migration_contract_scanner_test.py` passed. `deno task check`
passed for the new endpoint along with the existing Sentinel edge surfaces.
Python compilation of the changed harnesses and `git diff --check` passed.
Canonical `bash tool/gates.sh` completed with `== all gates passed` (exit 0).

## Boundary

This is one-shot laboratory status polling, not a production periodic polling
policy or integration of those facts into service supervision. The caller still
chooses when to poll. There is no daemon, installable service, supervisor,
power/wake integration, secure-time source, production timing/fleet-spread
policy, production transport, server-driven recovery policy or deployment
evidence. Status facts do not prove device health, command dispatch, network
connectivity, execution, rollback, uninstall or independent host state.

The replay cache deliberately refuses exact replays instead of returning a
potentially stale snapshot. A lost response therefore requires a newly signed
status proof. This is sound only because polling is read-only; it must not be
generalized to mutation endpoints. Production credential custody,
keychain/hardware-backed storage, signer-pin provisioning/compromise recovery,
production dispatcher/execution channels, independent host verification,
physical-device evidence, production migration, deployment, merge and release
authorization remain open. Managed execution flags remain off.
