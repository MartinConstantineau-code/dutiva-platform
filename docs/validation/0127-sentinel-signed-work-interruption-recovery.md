# Validation 0127: Sentinel signed-work interruption recovery

Date: 2026-12-20

## Scope

This validation exercises abrupt interruption and recovery of the disposable
signed loopback-firewall execution path introduced in validations 0125 and
0126. It covers a crash after durable begin but before mutation, a crash after
the complete kernel mutation but before outcome recording, a crash after a
partial kernel mutation, and a laboratory power-loss model in which durable
journal state survives while nftables kernel state is absent after reboot.

Recovery reconciles the exact signed work package without re-executing it. It
uses positive kernel/connectivity evidence for closure, records executor truth
only when the evidence supports it, and leaves uncertain work `unknown`. Exact
retry remains reconciliation, never permission to execute again. Recovery can
then prepare an exact signed device receipt whose outcome is derived from the
journal.

This remains disposable Linux namespace evidence only. It is not a production
agent, production service supervision, host power-loss evidence, production
key custody, production network transport, rollback/uninstall as a managed
operation, independent remote host verification or release approval.

## Reproduction and root cause

Before implementation, the interruption drill could not run because the
signed-work recovery entry point did not exist:

```text
AttributeError: module 'sentinel_linux_firewall_lab' has no attribute 'recover_signed_loopback_drop'
```

Review of the first recovery implementation exposed a second truthfulness
defect: absent post-restart kernel state was being treated as sufficient
evidence for `failed`. That is not truthful after a power interruption. The
command may have been fully applied before reboot and then disappeared with
non-persistent nftables state; absence after reboot does not prove the command
never succeeded. The root cause was insufficient durable distinction between
work that had never entered mutation and work that may have entered mutation.
A durable mutation-start marker is now written before the first nft mutation.

A third concrete defect was reproduced before correction:

```text
first begun expired_exact_retry None
```

The replay journal verified command freshness before checking whether the
exact command was already durably journaled. Expiry is execution-admission
authority, but it must not erase evidence reconciliation for work already
accepted before an interruption. Because exact retry cannot re-enter
execution, reconciling it after expiry is safe and necessary for crash/power
recovery. New commands are still refused after expiry.

## Implementation

`Journal.begin_verified_command` now checks durable exact replay evidence
before applying command freshness to a new insert. An exact already-journaled
command can reconcile after expiry only as `exact_retry`; it cannot become
`begun` again or enter execution. A new expired command remains refused.

`Journal.mark_mutation_started` records the exact command/digest pair in the
same owner-only SQLite journal before the firewall adapter can invoke nft.
The marker is durable across restart, exact-digest bound, idempotent for the
same operation and unavailable after terminal outcome recording. It is an
uncertainty boundary, not proof that mutation completed.

`recover_signed_loopback_drop` first re-establishes namespace isolation,
performs restart recovery, and reconciles the exact signed work package as an
exact retry. It never re-enters execution. When the journaled state is already
terminal it returns that state. Otherwise it verifies the registered policy,
binds the service and management sockets, and evaluates real kernel state:

- exact rule bytes, unreachable service and preserved management connectivity
  close as `observed` through independent observation;
- no mutation marker, no policy state and verified service/management
  connectivity close as `failed`, because the operation never entered
  mutation and did not achieve its objective;
- residual non-exact policy state with a mutation marker is rolled back, and
  `failed` is recorded only after rollback plus service/management
  connectivity are positively verified; and
- absent kernel state after a mutation marker remains `unknown`, because
  power-loss-cleared nftables state cannot distinguish never-applied work
  from apply-then-reboot.

The interruption test also prepares and exactly retries a signed receipt for
the recovered journal outcome: `observed` maps to `succeeded`, `failed` to
`failed`, and `unknown` to `unknown`. No receipt is treated as independent
proof of host state.

## Regression evidence

- `python3 tool/sentinel_agent_lab_test.py`: 64/64 passed, zero skipped.
- `python3 tool/sentinel_linux_firewall_lab.py`: 13/13 passed, zero skipped.
- Signed-work interruption scenarios passed in one persistent disposable
  network namespace per scenario:
  - crash after durable begin before mutation → `failed`;
  - crash after complete apply before outcome recording → `observed`;
  - crash after partial apply → rollback plus `failed`; and
  - power-loss model after complete apply with reboot-cleared nftables state →
    `unknown`.
- Recovery was deliberately performed after the signed command's execution
  admission window had expired. Exact evidence reconciliation still succeeded,
  while a new expired command remained refused.
- In every scenario, exact retry reconciled the same journaled state and a
  duplicate signed-work execution process was refused with `exact retry is
  not execution permission`.
- In every scenario, receipt preparation produced a cryptographically valid
  signed proof for the evidence-bound journal outcome, and repeated exact
  preparation converged to the identical proof.

## Mutation sensitivity

Four targeted mutations were applied one at a time and every mutation was
detected (4/4):

1. omitting the durable mutation-start marker;
2. treating absent post-restart kernel state as automatic proof of failure;
   and
3. allowing exact retry to re-enter execution; and
4. applying execution expiry to exact reconciliation of already journaled
   work.

The first two were caught by the signed interruption scenario expectations;
the third was caught by the duplicate-execution refusal regression, and the
fourth by the post-expiry exact-retry regression. Original files were restored
byte-for-byte.

## Boundary

This slice does not implement or claim:

- production transport, production execution enablement or deployment;
- production keychain custody, an installable/supervised agent or physical
  device evidence;
- production host power-loss, kernel-version or service-supervision evidence;
- execution-time server revalidation integrated into a real production
  execution channel;
- independent remote verification that host state changed;
- managed rollback/uninstall as a production operation;
- signer compromise recovery; or
- release authorization.

The power-loss scenario is a laboratory model: the durable journal survives
and nftables state is explicitly cleared inside a disposable network
namespace. It does not model host filesystem corruption, persistent firewall
configuration, secure boot, physical power loss or production agent restart.
