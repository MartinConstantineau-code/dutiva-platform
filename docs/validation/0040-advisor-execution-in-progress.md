# Validation 0040 — Advisor execution-in-progress classification

## Defect

`advisor-agent-action` correctly returns `execution_in_progress` when an
execution lease is already held or a recovery compare-write loses the race.
The core transport represented that stable 409 response as
`CoreError::Rejected`, and the generic agent lifecycle treats every
`Rejected` product answer as a terminal domain refusal. A proposal whose
server execution might still be running could therefore be written locally
as `failed`, hiding live execution uncertainty behind a false terminal
receipt.

## Reproduction

A regression fixture that deliberately holds the server execution lease
failed before correction:

```text
an in-progress execution is uncertain, not a terminal refusal
test result: FAILED. 0 passed; 1 failed
```

The pre-fix approval returned a terminal failed proposal instead of a
nonterminal error.

## Correction

HR's server-action adapter now reclassifies only the exact
`execution_in_progress` code as a nonterminal server outcome. Domain
refusals remain terminal `Rejected` evidence; the concurrent/uncertain lease
state leaves the local proposal pending for exact retry. No retry is started
automatically and no success/failure receipt is invented.

## Regression evidence

`an_execution_in_progress_answer_stays_pending_for_exact_retry` proves:

- the held-lease answer returns nonterminal `Server(execution_in_progress)`;
- the local proposal remains pending rather than `failed`;
- clearing the held lease and approving the same proposal again completes
  exactly once.

Focused evidence: regression 1/1; focused Clippy passed. Full
`tool/gates.sh` passed.

## Boundary

This corrects local classification only. It does not add automatic lease
recovery, a waiting/reconciliation UX, live multi-client concurrency evidence
against a disposable backend, or production deployment evidence.
