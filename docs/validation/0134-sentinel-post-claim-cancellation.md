# Validation 0134: Sentinel post-claim cancellation refusal

Date: 2026-12-20

## Scope

This validation extends the canonical disposable dispatcher-transport drill
from validations 0132 and 0133 with a second signed command. That command is
cryptographically admitted, claimed and successfully transported once, then
cancelled by the owner before any execution. The real copied non-deployed
dispatcher endpoint must not transport it again.

The drill validates the live integration boundary: a previously issued signed
package is not enough for later automatic redispatch after authority-reduction
evidence exists. It does not claim that cancellation can erase execution
already begun or reverse an in-flight host mutation.

## Reproduction and root cause

Before this slice, direct disposable SQL already proved the primitive
post-claim cancellation/recheck behavior, and the live drill proved the
positive transport/execution/receipt path. The canonical live drill did not
combine them: no real copied Deno dispatcher endpoint had to refuse a command
that had been successfully claimed and transported before owner cancellation.

The root cause was again incomplete validation integration, not a known backend
defect. Extending the live drill exposed no product-code defect.

## Implemented correction

`backends/sentinel/supabase/tests/sentinel_live_postgrest.py` now admits a
second distinct signed command through the real command-admission RPC. It uses
the same disposable enrolled device, signer pin and approved version-2 rollback
parameter bytes as the positive drill, but distinct grant, plan, approval and
command identities.

The cancellation sequence is:

1. fetch the signed work once through the real dispatcher endpoint, producing
   exactly the expected envelope/signature/parameters/public keys and exactly
   one dispatch-claim row;
2. cancel the command through the real authenticated member-facing
   `sentinel_managed_cancel_command` PostgREST RPC;
3. repeat the exact authenticated dispatcher POST;
4. require `422 {"error":"refused"}`;
5. require the original single claim row and one immutable cancellation row;
   and
6. require the laboratory journal to contain no execution record for that
   cancelled command.

The positive transported rollback drill is unchanged after this cancellation
drill: rollback execution reaches `observed`, exact receipt retry stores one
row, and post-receipt dispatch is refused.

## Regression evidence

Canonical `bash tool/backend_checks_local.sh sentinel-live` passed against
disposable PostgreSQL/PostgREST/Deno and printed:

```text
evidence dispatch_transport rollback_observed=true exact_claim_rows=1 duplicate_execution_refused=true post_claim_cancel_refused=true receipt_exact_retry_rows=1 redispatch_refused=true
SENTINEL LIVE DISPATCH TRANSPORT PASSED
SENTINEL LIVE POSTGREST CORE PASSED
```

The live drill's cancellation facts were:

- the first dispatcher fetch returned the exact signed cancellation-fixture
  work object;
- exactly one claim row existed for that command;
- the authenticated owner cancellation RPC returned true;
- the repeated dispatcher request returned exactly
  `422 {"error":"refused"}`;
- the claim count remained exactly one;
- exactly one immutable cancellation row existed; and
- the POSIX laboratory journal had no run record for the cancelled command.

Related regression suites also passed:

- canonical `bash tool/backend_checks_local.sh sentinel-deno`: 78 tests,
  99 steps;
- canonical `bash tool/backend_checks_local.sh sentinel-sql` passed; and
- `PYTHONPATH=tool python3 tool/sentinel_agent_lab_test.py`: 68/68.
- `python3 -m py_compile` passed for the changed live harness, `git diff --check`
  passed, and full `tool/gates.sh` passed.

## Boundary

The successful first fetch only means the authority chain was current at that
endpoint's serialized recheck instant. The later refusal proves fail-closed
redispatch behavior in disposable infrastructure; it does not make network
transport and host execution atomic, recall a package already delivered, stop
an execution already begun, or prove production rollback. Production dispatcher
service identity/credential custody, execution-channel routing, verified TLS or
deployment, an installable/supervised agent, production transport timing,
independent remote host verification, production migration, deployment, merge
and release authorization remain open.
