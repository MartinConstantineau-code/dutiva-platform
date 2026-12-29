# Documentation migration and cleanup evidence

<!-- evidence-metadata
date: 2026-12-29
environment: local
result: see-record
products:
-->

**Date:** 2026-12-29
**Status:** final migration evidence for the approved documentation reorganization; documentation and documentation-tooling evidence only, not product implementation validation.
**Baseline revision:** `c679c5a8d51cf24ad1c7cae3e4180786e1bc4621`
**Branch:** `devin/1798511017-docs-migration`
**Authority:** evidence record. It does not amend ADRs, authorize production operations or prove product implementation compliance.

## Scope

Executed the approved physical-archive documentation migration:

- ADR-0001 through ADR-0042 are physically archived under `docs/archive/adr/` and marked superseded.
- ADR-0043 through ADR-0056 are the only numbered active records under `docs/adr/` and are marked accepted.
- Documentation is split by truth type: decision truth, current implementation truth, target/explanatory architecture, contracts, plans, operations, evidence, drafts and archive.
- Backend material is split into target architecture, active plans, operations and validation evidence.
- Orientation and semantic successor references were updated without changing product behavior.

This migration did **not** execute production implementation migration, backend cutover, repository canonical migration, deployment topology migration, secret operations or product-copy remediation.

## Commit batches

```text
3c98738a docs: add consolidated architecture decision foundation
b354441d docs: add relocation-aware migration tooling
7dc57097 docs: physically reorganize documentation by truth type
bb6c9804 docs: index backend operations and evidence split
50921b97 docs: index active plans, drafts and archive
0142212a docs: update orientation and successor references
```

Commit-level diff statistics:

| Commit | Files | Insertions | Deletions |
|---|---:|---:|---:|
| `3c98738a` | 27 | 1905 | 2 |
| `b354441d` | 2 | 369 | 0 |
| `7dc57097` | 192 | 1303 | 1169 |
| `bb6c9804` | 6 | 108 | 6 |
| `50921b97` | 9 | 69 | 2 |
| `0142212a` | 88 | 575 | 543 |

**Documented execution deviation:** the approved batch structure intended cleaner separation between physical relocation batches 3–5. Because relocation-aware reference rewriting resolves both source and target post-move locations, the mechanical physical relocation and reference repair for those batches landed together in `7dc57097`. Semantic/index cleanup still landed in separate later commits. No product implementation behavior was intentionally changed.

## Exact moves detected by Git

Git detects 64 renames from the baseline to the migration branch:

| Before | After |
|---|---|
| `docs/backend/architecture.md` | `docs/architecture/backend/architecture.md` |
| `docs/backend/library-sync-conformance.md` | `docs/architecture/backend/library-sync-conformance.md` |
| `docs/backend/supabase-migration-audit.md` | `docs/architecture/backend/supabase-migration-audit.md` |
| `docs/adr/0001-native-platform.md` | `docs/archive/adr/0001-native-platform.md` |
| `docs/adr/0002-identity-and-cross-domain-memory.md` | `docs/archive/adr/0002-identity-and-cross-domain-memory.md` |
| `docs/adr/0003-voice-processing.md` | `docs/archive/adr/0003-voice-processing.md` |
| `docs/adr/0004-voice-sources.md` | `docs/archive/adr/0004-voice-sources.md` |
| `docs/adr/0005-local-first.md` | `docs/archive/adr/0005-local-first.md` |
| `docs/adr/0006-who-pays.md` | `docs/archive/adr/0006-who-pays.md` |
| `docs/adr/0007-wellness-social-first.md` | `docs/archive/adr/0007-wellness-social-first.md` |
| `docs/adr/0008-web-apps.md` | `docs/archive/adr/0008-web-apps.md` |
| `docs/adr/0009-wellness-feels-social.md` | `docs/archive/adr/0009-wellness-feels-social.md` |
| `docs/adr/0010-wellness-home-grove.md` | `docs/archive/adr/0010-wellness-home-grove.md` |
| `docs/adr/0011-wellness-open-signup-ai-invite.md` | `docs/archive/adr/0011-wellness-open-signup-ai-invite.md` |
| `docs/adr/0012-wellness-own-model-own-storage.md` | `docs/archive/adr/0012-wellness-own-model-own-storage.md` |
| `docs/adr/0013-invest-steadying.md` | `docs/archive/adr/0013-invest-steadying.md` |
| `docs/adr/0014-wellness-own-voice.md` | `docs/archive/adr/0014-wellness-own-voice.md` |
| `docs/adr/0015-invest-tally-own-and-device-models.md` | `docs/archive/adr/0015-invest-tally-own-and-device-models.md` |
| `docs/adr/0016-wellness-mind-on-the-phone.md` | `docs/archive/adr/0016-wellness-mind-on-the-phone.md` |
| `docs/adr/0017-one-shared-look.md` | `docs/archive/adr/0017-one-shared-look.md` |
| `docs/adr/0018-one-ai-pattern.md` | `docs/archive/adr/0018-one-ai-pattern.md` |
| `docs/adr/0019-hr-press-ops-sentinel-native.md` | `docs/archive/adr/0019-hr-press-ops-sentinel-native.md` |
| `docs/adr/0020-hr-native-workspace.md` | `docs/archive/adr/0020-hr-native-workspace.md` |
| `docs/adr/0021-hr-advisor-ai.md` | `docs/archive/adr/0021-hr-advisor-ai.md` |
| `docs/adr/0022-press-native.md` | `docs/archive/adr/0022-press-native.md` |
| `docs/adr/0023-ops-native.md` | `docs/archive/adr/0023-ops-native.md` |
| `docs/adr/0024-sentinel-native.md` | `docs/archive/adr/0024-sentinel-native.md` |
| `docs/adr/0025-one-marketing-site.md` | `docs/archive/adr/0025-one-marketing-site.md` |
| `docs/adr/0026-careers-native-app.md` | `docs/archive/adr/0026-careers-native-app.md` |
| `docs/adr/0027-one-project-app-subdomains.md` | `docs/archive/adr/0027-one-project-app-subdomains.md` |
| `docs/adr/0028-library-native-app.md` | `docs/archive/adr/0028-library-native-app.md` |
| `docs/adr/0029-shelf-compression-dedup.md` | `docs/archive/adr/0029-shelf-compression-dedup.md` |
| `docs/adr/0030-shared-model-store.md` | `docs/archive/adr/0030-shared-model-store.md` |
| `docs/adr/0031-per-product-cores.md` | `docs/archive/adr/0031-per-product-cores.md` |
| `docs/adr/0032-web-vault-key-on-the-passkey.md` | `docs/archive/adr/0032-web-vault-key-on-the-passkey.md` |
| `docs/adr/0033-pricing.md` | `docs/archive/adr/0033-pricing.md` |
| `docs/adr/0034-assistant-autonomy.md` | `docs/archive/adr/0034-assistant-autonomy.md` |
| `docs/adr/0035-sign-in-and-consolidation.md` | `docs/archive/adr/0035-sign-in-and-consolidation.md` |
| `docs/adr/0036-invest-calls.md` | `docs/archive/adr/0036-invest-calls.md` |
| `docs/adr/0037-sentinel-managed-protection.md` | `docs/archive/adr/0037-sentinel-managed-protection.md` |
| `docs/adr/0038-cognitive-accessibility.md` | `docs/archive/adr/0038-cognitive-accessibility.md` |
| `docs/adr/0039-post-quantum-cryptography.md` | `docs/archive/adr/0039-post-quantum-cryptography.md` |
| `docs/adr/0040-local-first-bring-your-own-cloud.md` | `docs/archive/adr/0040-local-first-bring-your-own-cloud.md` |
| `docs/adr/0041-personal-data-storage.md` | `docs/archive/adr/0041-personal-data-storage.md` |
| `docs/adr/0042-economie-intelligence.md` | `docs/archive/adr/0042-economie-intelligence.md` |
| `docs/backend/README.md` | `docs/archive/backend/README.md` |
| `docs/drafts/adr0035-linking-rehearsal.md` | `docs/archive/drafts/adr0035-linking-rehearsal.md` |
| `docs/drafts/identity-provider-comparison.md` | `docs/archive/drafts/identity-provider-comparison.md` |
| `docs/drafts/library-backend.md` | `docs/archive/drafts/library-backend.md` |
| `docs/plans/invest-native.md` | `docs/archive/plans/invest-native.md` |
| `docs/review/personal-ai-capability-reuse.md` | `docs/archive/review/personal-ai-capability-reuse.md` |
| `docs/plans/invest-expectation-data-sources.md` | `docs/drafts/invest-expectation-data-sources.md` |
| `docs/backend/hr-legacy-ledger.json` | `docs/operations/hr-legacy-ledger.json` |
| `docs/backend/invest-cron-retirement.md` | `docs/operations/invest-cron-retirement.md` |
| `docs/backend/supabase-decommission-matrix.json` | `docs/operations/supabase-decommission-matrix.json` |
| `docs/backend/supabase-decommission-runbook.md` | `docs/operations/supabase-decommission-runbook.md` |
| `docs/backend/library-pilot-plan.md` | `docs/plans/library-pilot.md` |
| `docs/backend/supabase-migration.md` | `docs/plans/supabase-migration.md` |
| `docs/backend/cost-audit-2026-12-28.md` | `docs/validation/cost-audit-2026-12-28.md` |
| `docs/backend/library-pilot-inventory.md` | `docs/validation/library-pilot-inventory.md` |
| `docs/backend/library-provider-evidence.md` | `docs/validation/library-provider-evidence.md` |
| `docs/backend/library-sync-alternatives.md` | `docs/validation/library-sync-alternatives.md` |
| `docs/backend/phase0-managed-backend-inventory.json` | `docs/validation/phase0-managed-backend-inventory.json` |
| `docs/backend/phase0-managed-backend-inventory.md` | `docs/validation/phase0-managed-backend-inventory.md` |

## Active and archived ADR audit

Active `docs/adr/` exactly contains:

- `0043-platform-public-surface.md`
- `0044-experience-accessibility.md`
- `0045-local-first-storage-backend.md`
- `0046-identity-privacy-security.md`
- `0047-ai-speech-autonomy.md`
- `0048-pricing-cost.md`
- `0049-wellness.md`
- `0050-invest.md`
- `0051-hr-careers.md`
- `0052-press.md`
- `0053-ops.md`
- `0054-sentinel.md`
- `0055-library.md`
- `0056-product-consolidation.md`
- `README.md`

Archive audit:

- `docs/archive/adr/` contains 42 numbered archived ADRs plus `README.md`.
- Every numbered archived ADR contains `**Status:** superseded`.
- `docs/archive/adr/README.md` maps each archived ADR to its active successor or explicitly records its historical treatment.
- `docs/adr/README.md` indexes only ADR-0043 through ADR-0056, all accepted and dated 2026-12-29.
- No active numbered ADR below 0043 remains in `docs/adr/`.

## Mechanical relocation and reference rewriting

Relocation tooling evidence:

- Batch 2 dry run: 988 candidate rewrites in 142 files.
- First apply execution: 944 reference rewrites in 139 files.
- Validation evidence was then restored and bare frozen-evidence paths were protected; the corrected incremental apply execution rewrote 594 references in 19 files.
- Final `python3 tool/doc_relocation.py check --line-snapshot /home/ubuntu/dutiva-docs-migration-preflight/adr-line-snapshot.json`: **0 reference rewrites in 0 files**.

These execution counts are not a unique-final-change count because the validation evidence files were deliberately restored and rewritten again after the frozen-evidence rule was corrected. The final checker result is the controlling cleanliness signal.

## Frozen acceptance-matrix evidence

- Frozen anchor count: 359 indexed anchors and 359 matrix anchors.
- Physical archived line counts: no errors for all 42 archived ADRs.
- Exact anchored source lines after relocation: **359/359 unchanged** compared with the pre-migration baseline worktree.
- Clickable acceptance-matrix hyperlinks were repaired to the archive while visible baseline source text such as `docs/adr/0001-native-platform.md#L37` remained frozen.
- `docs/validation/adr-final-acceptance.md` carries an explicit path note explaining that visible source paths are frozen logical baseline paths.

Full source validation result requires care: `python3 tool/check_acceptance_index.py` reports the same **100** `Source excerpt mismatch` rows before and after migration. The mismatch set is byte-for-byte identical between baseline revision `c679c5a8d51cf24ad1c7cae3e4180786e1bc4621` and the migrated tree. Therefore the migration introduced **no new source-excerpt drift**; the checker failure is pre-existing baseline drift and was not hidden or rewritten.

## Validation gates

| Gate | Result |
|---|---|
| `dart run tool/check_docs.dart` in Docker `dart:stable` | **pass** — `check_docs: clean (538 Markdown files)`; Dart emitted the expected Flutter-SDK dependency warning because plain Dart is not Flutter |
| `python3 tool/gen_validation_index.py --check` | **pass** — 294 records after this evidence file was added and the index regenerated |
| `python3 tool/doc_relocation_test.py` | **pass** — 14 tests |
| `python3 tool/doc_relocation.py check --line-snapshot ...` | **pass** — 0 rewrites |
| `python3 tool/check_acceptance_index.py` | **pre-existing failure** — index counts pass; same 100 source-excerpt mismatches as baseline, no new drift |
| `python3 tool/hr_legacy_ledger.py --check` | **pass** — up to date |
| `python3 tool/backend_compat.py check` locally | **environment failure** — system Python 3.10 lacks `tomllib` |
| `python tool/backend_compat.py check` in Docker `python:3.12-slim` | **pass with unchanged warnings** — `ok: true`; six `not_rendered` warnings identical to baseline |
| `python3 tool/library_sync_vector_test.py` | **pass** — 13 base64, 2 UUID, 5 fingerprint vectors; 26 conformance cases structurally valid |
| `python3 tool/migration_contract_scanner_test.py` | **pass** — 2 tests |
| `python3 tool/test_vercel_deploy.py` | **pass** — 4 tests |
| `python3 tool/test_deploy_immutability.py` | **pass** |
| `python3 tool/ci_static_contracts_test.py` | **pass** — 96 tests |
| `python3 tool/test_acceptance_index.py` | **pass** — 13 tests |

## Link, URL and remaining-reference audit

- Broken local Markdown file links across the repository: **0**.
- `check_docs` additionally validates heading anchors and is clean for 538 Markdown files.
- One incorrect historical amendment link discovered during final validation was corrected: `docs/plans/mira-avatar.md` now cites archived ADR-0003's actual 2026-11-12 voice-pack amendment rather than a nonexistent ADR-0004 amendment anchor.
- Real external commit-pinned GitLab URLs into old ADR paths are unchanged from baseline. The only additional external-looking old-path URL is the deliberate `gitlab.example` test fixture in relocation tests.
- Remaining old `docs/adr/0001`–`0042` or `docs/backend/` path mentions: **604** in 17 files, classified as:
  - **536** in `docs/validation/`: frozen baseline evidence paths, machine-readable baseline JSON, dated historical evidence, external pinned evidence text and this evidence record's exact move table;
  - **67** in migration tooling/tests: the explicit relocation map and regression fixtures in `tool/doc_relocation.py`, `tool/doc_relocation_test.py` and `tool/test_acceptance_index.py`;
  - **1** in an applied Wellness SQL migration comment: immutable historical implementation provenance (`docs/adr/0011` in `backends/wellness/supabase/migrations/20261119000000_open_signup_ai_invite.sql`), not navigation.
- No remaining old-path mention was classified as unintended current navigation.

## Evidence-substance audit

The migration changed navigation and authority framing, not historical evidence substance:

- Frozen acceptance visible source paths, line numbers, excerpts, classifications and outcomes were not rewritten.
- Validation dates, environments, claims and outcomes were not rewritten as stronger evidence.
- Mechanical Markdown target repair changed where links point, not what the dated evidence claimed.
- New BE-03/SEC-02 and backend evidence records are additive evidence copies; they do not alter older records.
- `register.json` and the validation index are generated navigation metadata, not evidence upgrades.

## Known non-documentation reconciliation signal

The current marketing-site implementation copy and tests still contain the pre-consolidation “one sign-in” direction, while ADR-0046 rejects a standing central cross-product identity target. This cleanup intentionally did not change product implementation or marketing copy. `docs/architecture/adoption.md` records it as product implementation/copy debt requiring a separate reviewed change.

## Final state

At the time of this record:

- active decision truth is consolidated in ADR-0043 through ADR-0056;
- archived ADRs remain available for provenance and evidence interpretation;
- relocation checking is clean;
- local Markdown navigation has zero broken file links;
- acceptance anchors are physically preserved exactly;
- remaining validation failures are pre-existing baseline drift or documented environment/generated-artifact warnings, not migration regressions.
