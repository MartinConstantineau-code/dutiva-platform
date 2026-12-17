# Validation 0041 — Advisor proposal race execution evidence

## Defect

The repository contained `backends/hr/supabase/tests/advisor_proposal_race.sh`,
but the canonical local HR proposal validation did not execute it and the
shared-runner `backend-hr-sql` job did not execute either the standalone
Advisor proposal SQL suite or the race script. The script was also stale: it
raced direct terminal `consumed` writes rather than the endpoint-shaped
`pending -> executing`, recovery-lease, terminal-receipt and withdrawal
compare-updates used after migration 0298. The execution-recovery design
therefore had no live PostgreSQL concurrency evidence in the validation path,
and CI could report green while that evidence was absent.

## Reproduction

Before correction, the canonical command succeeded without executing the race
evidence:

```text
bash tool/backend_checks_local.sh hr-proposal-sql
ADVISOR PROPOSALS PASSED
ADVISOR PROPOSAL RACE PASSED marker count: 0
```

A mutation sensitivity drill removed the first claim's `status='pending'`
compare predicate. The corrected regression failed closed as intended:

```text
expected exactly one first-claim winner, got 8
```

## Correction

The race script now uses the same compare-update shapes as
`advisor-agent-action` for four boundaries in independent concurrent
PostgreSQL sessions:

- eight sessions race the first `pending -> executing` claim;
- four recovery sessions race the exact observed execution lease;
- four finishing executors race the terminal `executing -> consumed` receipt;
- four sessions race withdrawal of one still-pending row.

`tool/backend_checks_local.sh hr-proposal-sql` now executes the standalone
schema/RLS suite and then the race drill. The shared-runner `backend-hr-sql`
job creates a separate disposable `backend_proposals` database and executes
both contracts there. `tool/ci_static_contracts_test.py` now fails if either
command disappears from that merge gate.

## Regression evidence

Post-fix disposable PostgreSQL validation passed:

```text
ADVISOR PROPOSALS PASSED
ADVISOR PROPOSAL RACE PASSED
```

The mutation drill described above failed at the first-claim invariant before
any later race could pass. `python3 tool/ci_static_contracts_test.py` passed 8/8,
both edited shell scripts passed `bash -n`, GitLab CI lint accepted the merged
configuration with no errors or warnings, and full `tool/gates.sh` passed.

## Boundary

This is database-transition concurrency evidence only. It does not execute the
Deno edge function, row-sync writes, signing-provider calls or real concurrent
clients. Live edge-level multi-client recovery evidence, automatic recovery
policy, member-facing reconciliation copy, and production deployment evidence
remain outstanding.
