# Validation 0036 — Advisor recovery authority recheck

## Defect

HR's Advisor execution recovery path did not re-read organization authority
before renewing an expired or absent execution lease. The first claim checked
membership, module scope, intrinsic role authority and the organization
ceiling, but once a proposal was in `executing` state a later recovery attempt
only checked proposal ownership, expiry, digest and lease state. Role loss,
access expiry, module removal or a lowered organization ceiling after the
first claim would not stop the resumed write, contrary to the requirement that
authorization be re-checked on resume.

## Reproduction

Before correction, ordering inspection of the real handler printed:

```text
authority_before_branch: False
resume_authority_recheck: absent
```

`advisorAuthority` occurred only inside the `p.status === 'pending'` branch,
so the `executing` recovery branch had no fresh authority barrier. After
correction the same probe prints `authority_before_branch: True` and
`resume_authority_recheck: present`.

## Correction

The authority barrier is now shared by first execution and recovery. The pure
`approvedExecutionAuthorityError` decision keeps `authority_unavailable` (HTTP
503) distinct from revoked/disallowed authority and `org_ceiling` (HTTP 403).
The handler reads fresh authority before the pending/executing branch. A
recovery that no longer has authority leaves the row in `executing` for
explicit reconciliation; it does not fabricate a terminal success/failure
receipt or perform another write.

## Evidence

- Focused Vitest `advisor-agent-action/index.test.ts`: 7/7 tests passed.
  Coverage proves the barrier accepts live authority, distinguishes
  unavailable/disallowed/ceiling refusals, and appears before either the
  first-claim or recovery-lease branch in the real handler source.
- Canonical HR backend validation passed: Vitest 56/56 files, 647/647 tests;
  Deno entrypoint typechecks passed and the canonical Deno suites passed 20/20
  tests.
- No production member data, external signing/sending provider or deployment
  was involved.

## Boundary

This closes the missing resume recheck, not the entire organization-assistant
release gate. Full grouped-proposal behavior, real external signing/sending
failure drills, revocation races in a disposable live backend and end-to-end
device evidence remain separate. An executing row blocked by revoked authority
still requires explicit operational/product reconciliation; no automatic undo
or retry is invented here.
