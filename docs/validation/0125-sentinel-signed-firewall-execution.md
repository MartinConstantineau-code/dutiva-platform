# Validation 0125: Sentinel signed loopback-firewall execution in the disposable lab

Date: 2026-12-20

## Scope

This validation connects the admitted signed-command chain to the disposable
Linux firewall laboratory. A real dispatcher work package is now validated,
bound to enrolled device scope, consumed once as execution intent, parsed as
the registered loopback-firewall policy, applied to real nftables kernel state
inside a new isolated network namespace, and closed only after exact kernel
evidence plus preserved management connectivity.

This is disposable laboratory execution evidence only. It is not production
execution authorization, an installable agent, network transport, execution
flag enablement, rollback completion, receipt submission or release approval.

## Reproduction and root cause

Two focused regressions reproduced the gap before implementation:

```text
AttributeError: module 'sentinel_agent_lab' has no attribute
'parse_loopback_firewall_parameters'
```

and the signed-work child entrypoint was rejected as an unrecognized argument.

Signed command work could be validated and journaled, but no implementation
parsed the server-registered typed parameter bytes or connected them to the
native firewall evidence laboratory. Separately, an exact retry reported by
the replay journal could have been misused as a second execution permission if
the caller did not distinguish reconciliation from first-begin intent.

## Implementation

`parse_loopback_firewall_parameters` mirrors the server-side registered policy
format exactly: fixed UTF-8 lines and ordering, terminal newline, canonical
decimal ports, range bounds, distinct service/management ports and policy
version 1. Invalid bytes or shapes return no operation.

`execute_accepted_loopback_drop` in the Linux laboratory:

1. verifies that it is not in the parent network namespace;
2. validates and scope/device-binds the complete signed work package;
3. permits execution only for the first `begun` intent, never an exact retry;
4. independently parses the signed parameter bytes against the registered
   policy;
5. binds the exact service and management ports inside the isolated namespace;
6. verifies baseline connectivity;
7. applies the validated nftables batch;
8. requires exact table/chain/rule evidence, service isolation and preserved
   management connectivity; and
9. closes the exact journal operation only through positive independent
   observation evidence.

Failure, malformed input, refusal or interruption leaves the operation
unresolved rather than fabricating success. The general journal operation is
now named `record_independent_observation`; the older fixture method remains
only as a compatibility wrapper for existing interruption drills.

## Regression evidence

- `python3 sentinel_agent_lab_test.py`: 54/54 passed, zero skipped.
- `python3 sentinel_linux_firewall_lab.py`: 12/12 passed, zero skipped.
- Parser coverage matches the server's malformed-shape classes: extra line,
  reordered fields, missing terminal newline, same port, leading zero,
  out-of-range port, invalid UTF-8 and malformed hex, plus wrong capability or
  policy version.
- Namespace execution coverage proves one signed command applies and reaches
  `observed`; a second isolated execution attempt for the same work is refused
  because exact retry is not execution permission; pre-existing parent
  namespace use remains refused.
- Existing restart, partial-state, management-loss, external-network-loss,
  offboarding, rollback, enrollment, rotation, renewal, receipt and replay
  regressions remain green.

## Mutation sensitivity

Three targeted mutations were applied one at a time, followed by both complete
Python suites:

1. removing the exact-retry execution guard;
2. removing the distinct service/management-port guard; and
3. removing enrolled tenant/asset/enrollment scope binding.

Every mutation was detected (3/3): the first by the native execution suite,
the others by the agent suite. Original files were restored byte-for-byte.

## Disposable end-to-end command-chain evidence

A disposable PostgreSQL 18/PostgREST/Deno harness used real plan/approval,
command admission, dispatch claim, preflight recheck and exact dispatcher work
lookup. The agent first refused a correctly fingerprinted wrong-device
substitution without creating intent. The real work package then entered a
newly isolated Linux user/network namespace, where the exact ports
`46211`/`45002` were bound, the signed loopback-drop rule was applied to real
nftables state, service connectivity was isolated, management connectivity
remained available, and the durable journal reached `observed` with the
canonical command digest. A later exact retry reconciled as `exact_retry` in
state `observed`; a duplicate isolated execution attempt was refused.

The same harness preserved negative/control evidence: member dispatch/recheck
forbidden, unclaimed work null, wrong dispatch secret forbidden, cancellation
making recheck/work refuse, unknown/partial receipt states preventing new
work, one dispatch-claim row, exact audit ordering, linked hash chain and
verified audit export.

No real tenant, credential, device, production network, host firewall or
client system was touched.

## Boundary

This slice does not implement or claim:

- production execution enablement, production transport, TLS/service
  credentials or an installable/supervised agent;
- execution-time server revalidation integrated into a production execution
  channel;
- durable truthful executor outcome taxonomy for refused/failed/partial/
  unknown outcomes, reconciliation of those outcomes or signed receipt
  submission;
- rollback or uninstall of the applied policy as a managed operation;
- independent remote observation outside the disposable namespace;
- encryption or any other control family;
- kernel/power interruption drills for this newly connected signed-work path;
- production key custody, signed updates, deployment or release approval.
