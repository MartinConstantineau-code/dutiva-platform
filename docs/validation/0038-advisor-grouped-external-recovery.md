# Validation 0038 — Advisor grouped external-effect recovery

## Defects

Independent review found two organization-assistant recovery gaps:

1. Grouped-plan behavior with an external signature effect, a reversible
   task write and a later typed refusal was implemented but not independently
   exercised end to end in the core.
2. A decline could hide an uncertain server execution. `hr_agent_declined`
   ignored withdrawal failures, so a response lost after the server began or
   committed an external effect could still leave the local proposal marked
   `declined` even when the server correctly refused withdrawal as
   `not_pending`.

The existing fake server also could not represent the lost-response case:
every consumed proposal was treated as an ordinary replay refusal, so exact
signature-send recovery could not be exercised.

## Reproduction

The new lost-response regression reproduced the decline defect before the
core correction: after the fake server committed the signature-send effect
and dropped the response, `agent_decline` returned success and the local
proposal was marked declined even though the server-side execution state was
still uncertain. After correction the same path returns
`Rejected(not_pending)` and leaves the proposal pending for recovery.

## Correction

- The HR fake server now models the relevant server contract narrowly: a
  signature-send effect is counted, its response can be dropped after
  commit, withdrawal of that uncertain execution is refused as
  `not_pending`, and an exact retry reconciles the already-sent document
  instead of creating another effect.
- `hr_withdraw_server_params` now returns the withdrawal result instead of
  discarding it, including the result after one access-token renewal.
- `hr_agent_declined` propagates withdrawal failure. A local refusal now
  stands only after the server-filed authority is withdrawn or confirmed
  already withdrawn; an unreachable or no-longer-pending row stays pending
  rather than being hidden as declined.
- HR and core wiki contract text now state that server-backed declines are
  confirmed before they stand.

## Regression evidence

Two Rust regressions pass:

- `a_partial_plan_keeps_external_facts_and_undoes_only_reversible_steps`:
  the first signature step sends the document, the second step creates a
  task, a later missing task refuses, the final step never runs, undo cancels
  only the created task, and the document remains truthfully `sent`.
- `a_lost_signature_response_recovers_without_a_second_external_effect`:
  the first approval attempt loses its response after the send, the local
  proposal remains pending for recovery, decline is refused as
  `not_pending` instead of hiding the uncertainty, the exact retry completes
  the plan, and the fake server records exactly one signature-send effect.

Focused evidence: each regression passed 1/1. Full Rust evidence: 974/974
tests passed, with 4 ignored only because optional pinned model/build inputs
were absent; no regression was skipped. Full `tool/gates.sh` passed.

## Boundary

This is core/fake-server evidence, not a live signing-provider or production
backend drill. It does not close automatic background recovery, explicit
reconciliation UX for an executing row, real provider failure drills,
multi-proposal partial-withdrawal atomicity, automatic local withdrawal or
expiry of an uncertain execution, or production deployment evidence.
