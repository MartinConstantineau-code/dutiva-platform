# Validation 0137: Sentinel execution-time precheck channel

Date: 2026-12-20

## Scope

This validation adds the missing separate execution-time authority recheck
channel required by ADR-0037. The dispatcher preflight endpoint remains the
only channel that claims or carries signed work. The new execution-precheck
boundary never claims a command, never returns parameters or signed work, and
returns only whether one already claimed command was currently authorized at
one serialized database instant.

The evidence is disposable PostgreSQL 18, PostgREST 14.1, copied non-deployed
Deno edge source, the real dispatcher transport drill, and the isolated Linux
namespace laboratory. It is not production deployment, production routing,
production execution or release evidence.

## Reproduction and root cause

Before the change, applying the real migration chain only through migration
0068 in disposable PostgreSQL reproduced the missing boundary:

```text
execution_role_count=0
execution_recheck_missing=t
prefix_recheck_call_exit=1
ERROR:  function public.sentinel_managed_execution_recheck(unknown, unknown) does not exist
```

The root cause was an incomplete execution-channel implementation: the
dispatcher could revalidate its own preflight response, but no separate
least-privilege execution verifier or non-deployed edge transport existed for
the immediate execution decision. This was an architectural implementation
gap, not a defect in the already reviewed dispatcher claim or signed-work
verification logic. Implementing the slice exposed no product-code defect in
those existing boundaries.

## Implemented correction

Migration `0069_execution_channel_recheck.sql` now adds the no-login,
non-inheriting `sentinel_execution_verifier` principal. Its exact public API
allowlist is only:

- `sentinel_execution_rate_limit`; and
- `sentinel_managed_execution_recheck`.

The principal cannot claim dispatch, read signed work, call the dispatcher
preflight recheck, call the shared authority helper directly, use another
verifier bucket, scan rate windows, or act as a member/service role. The
execution bucket is independent of enrollment, command, receipt, dispatcher
and audit-export buckets. Refused over-limit calls do not rewrite the shared
window count.

`sentinel_managed_execution_recheck` reuses the serialized authority-state
engine with claim creation disabled. It returns `ready` only when a claim
already exists and the complete signer, enrollment, grant, plan, approval,
expiry, revocation, pause, cancellation and receipt state is current. Every
ready or refused evaluation is appended to the managed audit chain with actor
`sentinel_execution_verifier`, separately from dispatcher evidence.

The non-deployed `sentinel-managed-execution-precheck` edge function now
authenticates its own rotating `x-sentinel-execution-secret` secret, applies
instance-local plus database-backed fixed-minute ceilings, accepts exactly
`{organization_id, command_id}`, calls only the execution-recheck RPC, and
answers exactly `{status: "ready_at_recheck", command_id}` only when current.
Malformed input, wrong secrets, redirects, transport failure, malformed RPC
answers, over-limit requests and non-ready authority fail closed. The endpoint
is included in the reviewed `verify_jwt = false` deployment-auth inventory;
the in-handler secret and database principal are the boundary.

`tool/sentinel_dispatch_lab.py` now has the matching bounded disposable
execution transport client. It refuses redirects and oversized or tampered
responses, sends the execution secret on the execution header rather than the
dispatcher header, and treats only the exact command's `ready_at_recheck`
shape as ready.

## Regression evidence

Canonical `bash tool/backend_checks_local.sh sentinel-sql` passed with 1,301
counted passing assertions plus `MANAGED AUTHORITY RACE PASSED` and
`MANAGED MIGRATION ROLLBACK PASSED`. The new SQL evidence includes the exact
public allowlist, terminal-role/non-inheritance boundary, private/public
privilege split, independent rate bucket behavior, cross-role rate denial,
no managed-table, audit-sequence or direct audit-writer privilege, positive
pre-cancellation readiness, post-cancellation refusal, unclaimed refusal,
separate execution-verifier audit attribution, `ready>refused`
cancellation order, hash-chain integrity and exact audit-row counts.

Canonical `bash tool/backend_checks_local.sh sentinel-deno` passed: 79 tests,
108 steps. The nine execution-endpoint steps cover exact RPC arguments and
response shape, wrong/missing secret before database access, previous-secret
rotation overlap, malformed input before database access, refusal/null/
malformed authority outcomes, database unavailability, distributed-ceiling
ordering, distributed fail-closed behavior and instance-local ceilings.

`python3 tool/sentinel_dispatch_lab_test.py` passed 6/6 tests. The execution
cases prove the exact request body/header, exact response shape, wrong-key
shape, wrong command/status refusal, HTTP refusal, redirect refusal and
oversize refusal.

`python3 tool/sentinel_dispatch_mutation_test.py` passed its unmutated
control and detected all eight mutations: dispatcher shape validation,
redirect following, command-envelope shape validation, cross-tenant
acceptance, oversize acceptance, execution response shape validation,
execution/dispatcher secret-header confusion, and execution-status
acceptance.

Canonical `bash tool/backend_checks_local.sh sentinel-live` passed against
real disposable PostgreSQL/PostgREST/Deno and the isolated Linux namespace
laboratory. The canonical drill printed:

```text
evidence dispatch_transport rollback_observed=true exact_claim_rows=1 execution_recheck=ready/refused duplicate_execution_refused=true post_claim_cancel_refused=true unknown_to_terminal_receipt=true receipt_exact_retry_rows=1 redispatch_refused=true
SENTINEL LIVE DISPATCH TRANSPORT PASSED
SENTINEL LIVE POSTGREST CORE PASSED
```

In that live drill:

- a wrong execution secret produced no ready answer and no execution-verifier
  audit row;
- a successfully claimed and transported command cancelled by its owner was
  refused by the execution-precheck channel before any execution spawn;
- the positive rollback command returned execution-channel `ready` immediately
  before the isolated laboratory spawn;
- exactly two execution-verifier audit rows existed, in order: cancellation
  fixture `refused`, rollback fixture `ready`;
- duplicate execution remained refused, exact receipt retry remained one row,
  and post-receipt dispatch remained refused; and
- the independent audit verifier verified 51 rows as a genesis chain.

Static deployment/request/migration contracts also passed:
`tool/sentinel_config_test.py`, `tool/backend_edge_config_test.py`,
`tool/request_envelope_contract_test.py`,
`tool/sentinel_migration_contract_test.py`,
`tool/ci_static_contracts_test.py`, `git diff --check` and Python compilation
of the changed harnesses.

## Boundary

`ready_at_recheck` is evidence only about the serialized database instant at
which the execution recheck ran. It is not network dispatch, host execution,
device stop/rollback, data access, production connectivity, or authority at
any later instant. The disposable caller checks immediately before spawning
the isolated laboratory child, but this does not make transport and execution
atomic and does not settle production execution-channel routing.

Production dispatcher/execution service identity and credential custody,
production routing, verified TLS termination/deployment, rollout budgets,
installable or supervised physical-agent evidence, production key custody,
production signer-pin provisioning/compromise recovery, independent remote
host verification, production migration, deployment, merge and release
authorization remain open. Managed execution flags remain off.
