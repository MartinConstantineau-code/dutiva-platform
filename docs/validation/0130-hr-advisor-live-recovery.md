# Validation 0130: HR Advisor live edge recovery

Date: 2026-12-20

## Scope

This validation closes the live edge-level evidence gap left by validations
0036, 0040 and 0041 for one narrow HR Advisor path: approved execution of
`documents.send_for_signature` when the external signing-invite provider
accepts work but the response is uncertain.

The harness is `tool/backend_hr_advisor_live_test.py`, exposed as:

```bash
bash tool/backend_checks_local.sh hr-advisor-live
```

It builds a fresh disposable PostgreSQL 18 database by replaying the HR legacy
baseline and migrations through migration 0299, exposes that database through
bare PostgREST and a local Supabase-shaped auth/rest/function proxy, runs the
real copied `advisor-agent-action` and `send-signing-invite` Deno handlers on
loopback, and replaces only the fixed Resend URL with a deterministic loopback
provider double. It uses synthetic organization, member, document, proposal,
signer and provider data only.

## Evidence gap and reproduction

Validation 0041 proved the database compare-update races, but its boundary
explicitly said that it did not execute the Deno edge function, row-sync
writes, signing-provider calls or real concurrent clients. Before this slice
there was no `hr-advisor-live` mode and no executable edge-level drill for
that boundary:

```text
bash tool/backend_checks_local.sh hr-advisor-live
# previously: unknown mode
```

The first harness rehearsals also exposed two fixture/environment defects,
not product defects:

- the fixture needed an active paid plan because the real free plan correctly
  permits only one lifetime signature envelope; and
- stock PostgreSQL needed the hosted Supabase service-role baseline grants
  reproduced explicitly before the service-role edge client could reach the
  migrated tables.

Those fixture corrections are part of the harness. They do not weaken the
authenticated member path, RLS or product plan enforcement.

## Implemented drills

### 1. Accepted-but-lost provider response

The provider double accepts the first invite request and then closes the
connection without a response. The atomic document envelope has already
committed, so the Advisor answer is transient `invite_failed` and the proposal
remains nonterminal `executing`; it is not written as a false terminal failure.

After the execution lease is synthetically aged past five minutes, exact
recovery uses the same recipient/content-bound Resend idempotency key within
the retention window. The provider sees a second HTTP request but still has
exactly one logical acceptance. The proposal reaches `consumed`, and exactly
one `signing_invite_sent` audit row exists.

Observed output:

```text
evidence idempotent_recovery http_posts=2 logical_accepts=1 signing_invite_audit_rows=1
```

### 2. Expired unconfirmed reservation and revoked authority

A second fixture ages the unresolved initial reservation synthetically beyond
the 23-hour local fail-closed boundary inside Resend's 24-hour idempotency
retention. Recovery does not contact the provider again, does not fabricate a
terminal receipt, and leaves the proposal `executing` for explicit
reconciliation.

While that row is still unresolved, changing the member from owner to member
makes a later recovery attempt fail fresh authority validation with
`not_allowed`. The execution lease is unchanged and no provider request occurs,
proving that revocation blocks even recovery leasing rather than merely the
first claim.

Observed output:

```text
evidence expired_reservation extra_provider_posts=0 revoked_recovery_provider_posts=0 lease_unchanged=true
```

### 3. Concurrent edge-level claim

Two real concurrent HTTP clients execute the same pending proposal while the
provider response is delayed. Exactly one response succeeds and exactly one
returns `execution_in_progress`; the provider receives exactly one request and
records exactly one logical acceptance.

Observed output:

```text
evidence concurrent_claim statuses=200,409 provider_posts=1 logical_accepts=1
HR ADVISOR LIVE RECOVERY PASSED
```

## Regression evidence

Canonical invocation passed:

```bash
env PATH=/home/ubuntu/.nvm/versions/node/v24.22.3/bin:/home/ubuntu/toolchain/deno:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  bash tool/backend_checks_local.sh hr-advisor-live
```

with the three observed evidence lines above and final marker:

```text
HR ADVISOR LIVE RECOVERY PASSED
```

`python3 -m py_compile tool/backend_hr_advisor_live_test.py` and
`bash -n tool/backend_checks_local.sh` also pass.

## Boundary

This is disposable live edge evidence, not production integration evidence.
It does not claim:

- real Resend API behavior, delivery, webhook processing or provider outage
  semantics beyond the harness's explicitly modeled idempotent acceptance;
- production Supabase/GoTrue/PostgREST deployment behavior;
- production member data, provider credentials, network egress or deployment;
- automatic recovery policy for a reservation older than the fail-closed
  boundary;
- a member-facing or operations-facing reconciliation flow for an uncertain
  initial invite whose idempotency window has expired;
- native/browser client UX evidence; or
- merge, deployment or release authorization.

Execution leases and invite reservation ages are advanced directly in the
disposable database to avoid waiting five or twenty-three hours. That is a
time-passed fixture, not production clock manipulation. The exact unresolved
decision remains how an authorized member or operator reconciles an expired,
still-unconfirmed initial invite without inventing automatic undo or duplicate
email authority.
