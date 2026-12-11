# Backend source consolidation — implementation decision and cutover checklist

**Direction:** founder-directed 2026-12-08. **Status:** complete as a backend source cutover; superseded operationally by [backend-cutover-verification.md](backend-cutover-verification.md). The original staging checklist below is historical evidence, not the current source-of-truth rule.

All product backend source is in `dutiva-platform/backends/<product>/` alongside the independently built clients and Rust core. This supersedes the previous separate-repository backend-source layout. ADR-0001 and ADR-0002 continue to govern runtime ownership, isolation, consent, server-authoritative verdicts and credentials. No new backend for Library or new identity federation is introduced.

The migration inventory and pinned source references are in [backends README](../../backends/README.md) and [manifest](../../backends/sources.json).

## Acceptance criteria

1. All six pinned Supabase trees (887 tracked files) and required ancillary runtime/test/deployment dependencies imported, with byte and mode parity. Review late upstream changes, preserve migration history, scan for credentials.
2. Each product's isolated SQL/RLS/authorization suites and Deno checks pass; backend tests referring outside the imported tree are reconciled, not silently dropped.
3. CI, local tooling and deploy scripts resolve each product's own backend path; publishable and service credentials remain product-scoped external configuration. Legacy web-shell dependencies must be verified before retirement.
4. Verify deployment/rollback and migration ledger parity against existing isolated projects without applying changes during import. Preserve the currently recorded HR/Careers exception.
5. Reconcile personal Invest documentation only against current ADRs; keep Personal AI separate pending a capability and license review. The archived platform and contributions branches are not canonical backend sources. Private legacy code must not be transferred to the public target.
6. Merge only once all materialization and checks are complete; retire redundant repositories only after release/rollback proof and preservation of required historical records.

## Staged import evidence (2026-12-08)

| Product | Supabase files | Selected supporting files | Total |
| --- | ---: | ---: | ---: |
| Wellness | 172 | 3 | 175 |
| Invest | 113 | 6 | 119 |
| HR/Careers | 442 | 20 | 462 |
| Press | 61 | 7 | 68 |
| Ops | 54 | 0 | 54 |
| Sentinel | 45 | 0 | 45 |
| **Total** | **887** | **36** | **923** |

All selected file paths and Git file modes were compared against pinned source trees: no missing, unexpected or mode-mismatched files. GitLab file content was copied using base64, with representative source/destination content and SHA-256 readback checks for all six products (ten files). Large Wellness SQL files were transferred in smaller commits without truncation. Git object IDs are not directly comparable between the source repositories and destination because their object hash formats differ. Run the importer in `--verify` mode using local pinned checkouts for exhaustive byte parity. The transfer is not a complete dependency audit or test run; the importer itself has not been executed against local Git checkouts here. The existing CI/deployment routing remains unchanged and must be reconciled before old repositories are retired. No live database, cron, secrets or deployment were modified.
