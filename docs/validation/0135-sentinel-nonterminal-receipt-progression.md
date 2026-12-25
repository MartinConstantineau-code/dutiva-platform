# Validation 0135: Sentinel nonterminal receipt progression

Date: 2026-12-20

## Scope

This validation extends the canonical disposable dispatcher-transport drill
with interrupted signed-work recovery evidence. A transported version-1
loopback-firewall command is interrupted after a real kernel mutation but before
outcome recording in the crash model; the laboratory reports the truthful nonterminal `unknown`
outcome through the real receipt endpoint; automatic redispatch fails closed;
recovery later reconciles the exact kernel/connectivity evidence without
reexecution; and a new terminal `succeeded` receipt is accepted for the same
command.

The drill proves the ADR-0037 evidence lifecycle in disposable infrastructure:
partial or unknown evidence is not a silent retry permission, and later
truthful terminal evidence does not erase it.

## Reproduction and root cause

Before this slice, agent-laboratory unit tests and direct SQL tests covered
nonterminal-to-terminal receipt progression separately. The canonical live
dispatcher drill covered only a successful terminal rollback receipt. It did
not coordinate a persistent network namespace, an interrupted kernel mutation,
server receipt submission while the outcome was still unknown, redispatch
refusal, and later terminal evidence.

The root cause was incomplete validation integration, not a newly reproduced
backend defect. Extending the live drill exposed no product-code defect.

## Implemented correction

`tool/sentinel_linux_firewall_lab.py` now has a disposable signed-progression
orchestrator. It runs inside one persistent isolated network namespace, invokes
the existing signed-work crash helper after the real firewall apply, scans the
interrupted journal into `unknown`, writes a laboratory readiness marker, waits
for the outside harness to finish nonterminal receipt evidence, and only then
runs the existing no-reexecution recovery path. The wait exists because the
isolated namespace deliberately has no server route; it is validation
orchestration, not production agent behavior.

`backends/sentinel/supabase/tests/sentinel_live_postgrest.py` now admits and
transports a distinct signed version-1 forward-drop command, starts that
persistent namespace drill, and while the namespace is paused after the crash:

1. requires the durable journal state to be `unknown`;
2. prepares one exact signed device receipt whose outcome is derived as
   `unknown`;
3. submits that exact proof twice through the real non-deployed receipt
   endpoint and requires the same acceptance both times;
4. requires exactly one PostgreSQL `unknown` receipt row;
5. commits local receipt retry state only after exact acceptance;
6. repeats the dispatcher request and requires
   `422 {"error":"refused"}` while the nonterminal receipt exists; then
7. releases the namespace recovery.

The existing recovery implementation verifies exact kernel state plus service
and management connectivity without reexecuting the command and closes the
journal as `observed`. The harness then derives and submits a distinct terminal
receipt with outcome `succeeded`, requiring one `unknown` row and one
`succeeded` row for the same command. A further dispatcher request remains
refused and the command still has exactly one dispatch claim.

The existing cancellation and successful rollback/receipt drills remain in the
same canonical live run.

## Regression evidence

Canonical `bash tool/backend_checks_local.sh sentinel-live` passed against
disposable PostgreSQL/PostgREST/Deno and printed:

```text
evidence dispatch_transport rollback_observed=true exact_claim_rows=1 duplicate_execution_refused=true post_claim_cancel_refused=true unknown_to_terminal_receipt=true receipt_exact_retry_rows=1 redispatch_refused=true
SENTINEL LIVE DISPATCH TRANSPORT PASSED
SENTINEL LIVE POSTGREST CORE PASSED
```

The progression facts were:

- the instrumented crash helper terminated after applying the exact firewall
  mutation and before outcome recording;
- the restarted journal state was `unknown`;
- the exact `unknown` receipt proof was accepted identically twice while
  PostgreSQL stored exactly one row;
- dispatcher redispatch was refused with `422 {"error":"refused"}` while only
  nonterminal evidence existed;
- namespace recovery printed `observed` without reexecution;
- a distinct terminal receipt with outcome `succeeded` was accepted;
- PostgreSQL then contained exactly `succeeded:1,unknown:1` for the command;
- terminal redispatch remained refused; and
- exactly one dispatch claim existed.

Related regression suites also passed:

- strict `bash tool/sentinel_validate.sh native`: 18/18, zero skipped;
- `PYTHONPATH=tool python3 tool/sentinel_agent_lab_test.py`: 68/68;
- canonical `bash tool/backend_checks_local.sh sentinel-deno`: 78 tests,
  99 steps; and
- canonical `bash tool/backend_checks_local.sh sentinel-sql` passed.

## Boundary

This is disposable laboratory evidence. The synchronized file release is only
a way to coordinate server evidence with a network namespace that intentionally
has no server route; it is not production agent supervision, scheduling or
transport. The kernel/connectivity check is real inside the disposable
namespace but is not independent remote production-host verification. Signed
receipts remain device-attributed evidence only. Production dispatcher service
identity/credential custody, execution-channel routing, verified TLS or
deployment, installable/supervised agent behavior, production interruption or
rollback evidence, independent remote host verification, migration,
deployment, merge and release authorization remain open.
