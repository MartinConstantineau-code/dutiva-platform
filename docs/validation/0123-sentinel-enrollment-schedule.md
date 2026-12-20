# Validation 0123: Sentinel durable enrollment renewal schedule input

Date: 2026-12-20

## Scope

This validation adds owner-only, atomically replaced local state recording the
enrolled organization, asset, enrollment and latest server-accepted
`renewed_through` timestamp. It also orders renewal acceptance reconciliation
so the schedule is durable before pending retry state is removed.

It is not an automatic renewal timer, service loop, retry/backoff policy,
network transport, production deployment, command dispatch or execution.

## Reproduction and root cause

Before implementation, the focused regression failed with:

```text
AttributeError: type object 'DeviceKey' has no attribute
'record_enrollment_schedule'
```

Even after validation 0122 exposed `enrolled_through`, the laboratory device
discarded that value after enrollment and renewal responses. A restart could
not reconstruct the server-approved expiry, so a future renewal service would
either duplicate server policy or guess from local time. Renewal commit also
cleared retry state without first durably advancing any schedule.

## Implementation

The strict owner-only `device-ed25519.enrollment` file stores exactly:

- format version;
- tenant id;
- asset id;
- enrollment id; and
- `renewed_through` as one bounded ISO-8601 timestamp with an explicit zone.

`record_enrollment_schedule` validates the exact three-field endpoint response
and enrolled scope. Exact retries reconcile. A newer timestamp for the same
enrolled scope advances the record, while an older duplicate cannot move it
backwards. A conflicting tenant, asset or enrollment fails closed. Orphaned
atomic-write temporary files are cleaned while the directory lock is held;
malformed, oversized, symlinked, loosely permissioned or otherwise invalid
state fails closed.

`commit_renewal` now validates exact endpoint acceptance, checks that any
existing schedule is for the same enrolled scope and is not newer, atomically
writes the accepted `renewed_through`, and only then removes pending renewal
retry state. Repeating the same acceptance after an interruption therefore
rewrites the same schedule before clearing retry state; after cleanup it
reconciles without further mutation. A conflicting or newer schedule leaves
pending retry state intact rather than falsifying completion.

The file records server-approved scheduling input only. The caller still
chooses when renewal is due; this implementation intentionally creates no
timer, daemon, service loop, jitter policy, network client or automatic
submission.

## Regression evidence

- `python3 sentinel_agent_lab_test.py`: 49/49 passed, zero skipped.
- Coverage includes exact retry, monotonic timestamp behavior, conflicting
  enrolled scope, malformed endpoint evidence, orphaned temporary cleanup,
  malformed/loose state refusal, commit ordering, post-cleanup exact
  reconciliation, conflicting-schedule non-mutation, and concurrent thread
  convergence for both initial recording and renewal commit.
- Existing enrollment-key, rotation, renewal, receipt, command-verification,
  replay, journal and offboarding regressions remain green in the same run.

## Mutation sensitivity

Three targeted mutations were applied one at a time and the complete 49-test
suite was run after each:

1. removing the monotonic-timestamp guard;
2. removing the schedule write before retry-state deletion; and
3. removing the enrolled-scope guard during renewal commit.

Every mutation was detected by a failing suite (3/3). The original file was
restored byte-for-byte after the probe.

## Disposable endpoint integration evidence

A disposable PostgreSQL 18/PostgREST/Deno harness used migration 0066, the real
enrollment endpoint, the real renewal endpoint and the actual custody methods.
It enrolled once, recorded the returned `enrolled_through`, prepared renewal,
submitted it, committed exact acceptance and verified that the durable local
schedule then contained the same tenant, asset, enrollment and server-returned
`renewed_through`. Four concurrent exact renewal responses reconciled;
tampered, wrong-key and expired proofs were refused; post-revocation exact
retry reconciled while a new post-revocation renewal was refused.

Observed disposable enrollment id:
`2a7a090b-013a-4a57-a2d1-40bf7e64849b`. No real tenant, credential or device
was used.

## Boundary

This slice does not implement or claim:

- automatic renewal timing, due calculation policy, timers, backoff, jitter,
  a daemon or service supervision;
- server status polling or recovery when schedule state is absent/corrupt;
- production keychain, hardware-backed or encrypted-at-rest custody;
- command dispatch, execution or independent host verification;
- an installable, supervised or physically tested device agent;
- production deployment, production credentials, TLS/WAF evidence or release
  approval.
