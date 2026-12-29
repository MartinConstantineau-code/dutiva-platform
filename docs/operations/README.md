# Operations

**Status:** active operations index
**Authority:** operator procedures and machine-readable operational readiness data. This area is not decision truth, target architecture or validation evidence.

These are instructions for operating or retiring services, not a list of
features available to customers. Only run a production procedure with its
required approval, prerequisites and evidence.

## Contents

- [Hosted-Supabase decommission runbook](supabase-decommission-runbook.md) — human procedure for hosted-project retirement/deletion.
- [Supabase decommission matrix](supabase-decommission-matrix.json) — machine-checkable product readiness matrix used by the runbook and tooling.
- [Invest sweep cron retirement preparation](invest-cron-retirement.md) — exact operational dependency analysis and retirement steps.
- [HR legacy ledger](hr-legacy-ledger.json) — machine-readable legacy-boundary ledger consumed by HR tooling.

## Rules

- Procedures must state their scope, prerequisites, rollback/abort conditions and evidence requirements.
- Machine-readable matrices and ledgers must remain synchronized with the tools that consume them.
- Completed or superseded operations do not become current truth here; move their evidence to `../validation/` or their historical narrative to `../archive/`.
- Target backend design belongs in `../architecture/backend/`; executable migration planning belongs in `../plans/`; production state belongs in the wiki and validation records.
