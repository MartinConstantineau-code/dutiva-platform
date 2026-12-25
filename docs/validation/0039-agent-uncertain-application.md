# Validation 0039 — Uncertain agent application must not be hidden

## Defect

Commit `f5b713a3` stopped an explicit decline from hiding an uncertain HR
Advisor execution, but automatic proposal lifecycle transitions could still
hide the same row. Once application had started and ended without a terminal
receipt, leaving `prepare`, expiry, organization-ceiling withdrawal,
mirror withdrawal, settlement by implication, or "Later" could remove the
pending row from view even though the correct recovery action was unknown.

The root cause was that the local agent queue had no durable distinction
between a proposal never applied and one whose application had started but
whose outcome was uncertain.

## Reproduction

With the durable attempt marker present but the automatic-transition guard
removed, the HR lost-response regression failed as follows:

```text
leaving prepare must not withdraw an uncertain execution
test result: FAILED. 0 passed; 1 failed
```

That reproduction used the same committed recovery fixture: the first
signature-send approval loses its response after the durable server-side
effect, leaving the execution outcome uncertain.

## Correction

Store migration 59 adds `agent_proposals.apply_attempted_at`. `agent_apply`
writes the marker before dispatching application. The marker is internal
evidence only; it is not exposed as a verdict or recovery receipt.

Automatic transitions now exclude rows with an application attempt:

- leaving `prepare`;
- muting other pending rows of the same action;
- organization-ceiling withdrawal;
- mirror withdrawal;
- settlement by implication;
- expiry.

`agent_later` returns `execution_uncertain` rather than snoozing such a row
out of sight. Explicit approval remains available for exact recovery, and
explicit decline remains available only when the product withdrawal boundary
confirms it. ADR-0034 and the core wiki now record the exception.

## Regression evidence

The extended HR regression
`a_lost_signature_response_recovers_without_a_second_external_effect` proves
that after the lost post-commit response:

- `apply_attempted_at` is durable;
- decline is still refused as `not_pending`;
- leaving `prepare` does not withdraw the row;
- `Later` returns `execution_uncertain`;
- expiry does not hide the row;
- exact approval recovery completes with exactly one signature-send effect.

Focused evidence: regression 1/1; migration/version check 1/1; focused
Clippy passed. Full `tool/gates.sh` passed.

## Boundary

This does not provide automatic background reconciliation or a dedicated
member-facing recovery explanation. Existing rows already pending before
migration 59 cannot be backfilled because the application attempt fact was
not recorded. Multi-proposal partial-withdrawal atomicity, server/provider
live failure drills and production deployment evidence remain separate.
