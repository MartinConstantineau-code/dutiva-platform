# Validation 0252 — memory consent-v2 production-cutover rehearsal and privacy review package

## Scope

Issue #5's remaining legal/privacy items are founder decisions; this
validation implements every independent technical prerequisite:

1. A disposable-environment **rehearsal** of the exact production migration
   staging (`memory_consent_cutover_rehearsal.py`), wired into the
   runner-independent `wellness-postgrest` checks.
2. A **production runbook**
   (`backends/wellness/docs/memory-consent-v2-production-runbook.md`) with exact
   pre-window, apply, verify, aftercare and restore-based rollback steps.
3. The **external-processor and consent mapping**
   (`docs/drafts/privacy-processor-consent-mapping.md`) the Law 25/PIPEDA
   review needs as its input, ending in the exact questions only the
   founder/reviewer can answer.

## Reproduction of the production staging

`memory_consent_cutover_rehearsal.py` applies the migration chain in two
stages against a disposable loopback-only PostgreSQL 18 container:

- the 83 migrations before `20261207000000_portal_memory_consent_v2.sql`,
  exactly as production would have carried them before cutover;
- pre-v2 member rows written **through the legacy web surface**
  (`memory_consent_cutover_fixture.sql` inserts into
  `portal_mira_memories`, and the production mirror trigger carries them
  into the vault — no direct vault writes, so the fixture is the real
  legacy write path);
- the consent-v2 migration and the 31 later migrations, in chain order;
- the same `memory_consent_cutover_verify.sql` the production cutover
  verification runs.

## Evidence

```
applying 83 pre-v2 migrations
writing pre-v2 member rows through the legacy surface
pre-v2 state: 2 legacy rows mirrored into the vault with positive consent
applying the consent-v2 migration and 31 later migrations
running the production cutover verification
cutover verification passed: 4 exact assertions
memory consent cutover rehearsal passed
```

The verification's exact assertions: pre-v2 rows keep confirmed positive
consent and gain unique change sequences; they remain retrieval-eligible in
`portal_memory_context`; a wrong revision is answered `stale` (fail-closed);
a correct epoch/revision grant answers `ok` with exactly one receipt. The
verification transaction rolls back, so the rehearsal is repeat-safe.

The harness also fails closed on schema drift: it asserts the pre-v2 schema
carries no `consent_revision`/`change_seq` columns before the fixture, and
that exactly two consented rows exist before the cutover migration is
applied.

## What remains a founder decision (unchanged, now precise)

- Production authorization and timing for the migration itself (runbook
  section "Before the window").
- The legal/privacy answers enumerated in the mapping document, section 4:
  cross-border vs Canada-only inference posture, corpus-embedding scope,
  disclosure sufficiency, the speech-route reconciliation, and whether the
  Puter rung survives at all.

No production data was accessed, no production migration was applied, and
no staged provider was enabled.
