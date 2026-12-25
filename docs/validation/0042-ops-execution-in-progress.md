# Validation 0042 — Ops Helm execution-in-progress classification

## Defect

`ops-ai` uses `execution_in_progress` for a duplicate Helm execution claim or
a fresh recovery lease. The core transported that stable 409 as
`CoreError::Rejected`, the same channel as definitive domain refusals such as
`not_in_tier` or `not_pending`. Although the local proposal row was not
rewritten, the API misclassified live execution uncertainty as a refusal and
gave callers no truthful distinction between “do not retry because the domain
refused” and “the first execution may still be converging.”

## Reproduction

A regression fixture that deliberately holds Helm's execution lease failed
before correction:

```text
a held execution lease is uncertainty, not a domain refusal
test result: FAILED. 0 passed; 1 failed
```

The pre-fix confirmation returned `Rejected(execution_in_progress)` instead
of a nonterminal server outcome.

## Correction

Ops Helm now reclassifies only the exact `execution_in_progress` transport
code as `CoreError::Server`. Definitive domain refusals remain `Rejected`;
the lease answer leaves the proposal in the inbox for an exact person-driven
retry. No automatic retry starts and no execution outcome is invented. The
fake server fixture can now hold the lease explicitly, and the public API
documentation names the recoverable outcome.

## Regression evidence

`an_execution_in_progress_confirm_stays_retryable` proves:

- the held-lease answer returns nonterminal `Server(execution_in_progress)`;
- the proposal remains in the confirming inbox rather than being settled or
  hidden;
- clearing the held lease and confirming the same proposal again executes it,
  creating exactly one task in the fixture.

Focused evidence: regression 1/1; focused Ops feature suite 127/127; focused
Clippy passed; docs validation clean; full `tool/gates.sh` passed.

## Boundary

This corrects core classification and fake-server coverage only. It does not
add automatic lease recovery, a waiting/reconciliation UX, live edge-level
multi-client evidence, or production deployment evidence. The Ops backend's
own recovery behavior is separately covered by its existing harness and the
database design documented in `docs/wiki/Backend.md`.
