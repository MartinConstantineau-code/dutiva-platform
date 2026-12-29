# HR cron URL portability — theoretical design

**Status:** proposed — contingent theoretical design, not active migration work
**Next review:** before a separately authorized HR portability design or scratch restore-safety review; the [decommission runbook](../operations/supabase-decommission-runbook.md) governs operational gates.

Date: 2026-12-29
Scope: theoretical-path design only. HR keeps its hosted Supabase project
under the founder's direction; nothing here is implemented, and nothing in
this document touches the live project. It exists so that any future HR
migration conversation starts from a worked design instead of a whiteboard,
and so the restore-rehearsal hazard below is on record before anyone runs
HR's migration chain against a scratch project.

## 1. Inventory

25 hardcoded edge-function URLs sit in 21 migration files, all of the form
`https://khtwpxnvziiyplaflwru.supabase.co/functions/v1/<fn>` — the project
ref baked into immutable migration SQL. They fan out to 19 distinct edge
functions in two classes:

**Legacy residue — 6 functions (8 job wirings), retired by 0263:**
`invest-market-sync` ×3, `invest-bot`, `pr-mentions-feed`, `pr-geo-check`,
`health-habit-notify`, plus the `health-streak-notify` trigger. These are
unscheduled in the live project; the wirings persist only as migration
history. Any clean-room treatment drops them with the rest of the residue
(the keep/drop ledger covers their tables).

**HR-active — 13 functions (17 wirings):**

| edge function | vault secret | job shape |
|---|---|---|
| monitor-law-changes | law_monitor_service_key | sweep, 5-min timeout |
| send-law-updates | law_update_digest_service_key | digest batch |
| support-attachment-scan | attachment_scan_service_key | scan batch |
| support-call-scheduler | support_scheduler_service_key | scheduler tick |
| support-notify | support_notify_secret | notify batch |
| notify-signing-status | (shares support secrets) | status sweep |
| signing-reminder-scheduler | (shares support secrets) | reminder tick |
| send-signing-invite | (shares support secrets) | invite batch |
| record-score-snapshots | score_snapshot_service_key | month-close snapshot |
| purge-organizations | organization_purge_service_key | retention purge |
| organization-deletion-notify | (shares support secrets) | notify batch |
| policy-review-scheduler | (shares support secrets) | review tick |
| candidate-job-agent | (shares support secrets) | agent tick |

(Exact secret-per-job mapping lives in the migration sources; the table is
the shape, not the audit. Several jobs re-read the shared `support_notify_secret`.)

Every wiring follows one archetype: a `public.trigger_*` plpgsql function
reads a per-job vault secret, fires `net.http_post` at the hardcoded URL
with `Authorization: Bearer <key>`, fire-and-forget; a `cron.schedule` row
in the same migration invokes the trigger on a schedule. No service keys
are hardcoded anywhere — the only hardcoded thing is the URL itself.

## 2. The portability defects

**2.1 — Immutable history points at one project forever.** Replaying HR's
migration chain anywhere — a compat runtime, a clean-room schema, a
disaster-recovery project — recreates cron triggers whose URLs still name
`khtwpxnvziiyplaflwru`. Migration SQL is immutable history; the URLs cannot
be edited away retroactively.

**2.2 — The restore-fires-at-production hazard.** This is the sharp edge
that motivated writing this down now: the trigger functions are inert only
because their vault secrets are missing in a scratch project. Any restore
procedure that seeds vault secrets (and a faithful restore wants to)
produces live pg_cron jobs firing at the **production** project within
their next schedule tick — a rehearsal environment mutating production
state through the production edge functions, indistinguishable from real
traffic. HR's theoretical restore procedure must either strip/rewrite cron
jobs during import or seed no vault secrets until URLs are repointed —
and today neither step exists because there is nothing to repoint them to.

**2.3 — Secret-name inconsistency.** Eight distinct vault secret names with
two conventions (`<job>_service_key` vs `support_notify_secret`), several
jobs sharing one secret. Rotation and auditing are needlessly hard; a
portable design should not copy the inconsistency forward.

## 3. The proven pattern

Invest migration `0075_invest_portable_sweep.sql` and wellness
`20261227000000_portable_cron_endpoints.sql` already solved this exact
problem for the compat runtimes, with SQL-proven admission matrices
(validation 0260):

1. a private-schema dispatcher reads the target URL and secret from Vault
   at call time — never from migration text;
2. the endpoint base comes from `app.settings.edge_function_base`, a
   database setting the runtime seeds per environment;
3. an admission matrix refuses plaintext widening, query strings,
   whitespace secrets and arbitrary hosts — in SQL, tested in SQL;
4. the dispatcher is **inert until configured**: the migration existing
   means nothing runs; the runtime seeding configuration is what activates
   it, per environment, explicitly.

## 4. HR theoretical design

### 4.1 One generic dispatcher, not thirteen translations

The thirteen HR trigger functions are near-identical — read secret, post
JSON, fire-and-forget. Translating each one mechanically would multiply
surface without adding safety. The theoretical design is instead:

```sql
create table hr_private.cron_job_registry (
  job_name text primary key,          -- pg_cron job name
  function_path text not null,        -- e.g. 'monitor-law-changes'
  payload jsonb not null default '{}',
  enabled boolean not null default false
);

create function hr_private.cron_dispatch(p_job_name text)
returns bigint ...
```

The dispatcher looks up the registry row, refuses when `enabled` is false,
builds the URL from `app.settings.edge_function_base` + `function_path`
through the same admission matrix as invest/wellness (host allowlist, no
query strings, TLS required outside loopback rehearsal), reads one shared
service secret from Vault, and posts. pg_cron rows invoke
`cron_dispatch('<job-name>')` instead of the legacy per-job triggers.

Design notes:

- **one shared service secret** (`hr_cron_service_key`) replaces the eight
  inconsistent names; the edge functions already validate bearer auth
  server-side, so per-job secret granularity was never buying isolation —
  any holder of one secret could call the other functions anyway.
- **registry rows are the audit surface**: `select * from
  hr_private.cron_job_registry` answers "what fires, at what, enabled how"
  in one query — the absence that the law-monitor incident (52 silent days)
  already taught once.
- **`enabled default false` is the inertness contract**: a migration replay
  or restore produces a fully wired but disabled system. Activation is an
  explicit per-environment operator act, recorded in the runbook.

### 4.2 Migration mechanics (additive only)

History is immutable, so the design is three additive migrations whenever
HR ever needs them:

1. `cron_job_registry` table + `cron_dispatch` function + admission matrix
   (inert: no rows, nothing enabled);
2. registry seed rows for the 13 active functions with `enabled = false`,
   and new pg_cron rows pointed at `cron_dispatch` — the old trigger
   functions stay in history but become unreferenced;
3. per-environment activation is **operator procedure, not migration**:
   seed `hr_cron_service_key` and `edge_function_base`, then
   `update hr_private.cron_job_registry set enabled = true where …` —
   exactly the vault/config seeding the compat runtime automates for
   invest/wellness.

### 4.3 The rehearsal hazard fix falls out for free

Because URLs are never in migration text and `enabled` defaults false, a
migration-chain replay or restore rehearsal produces nothing that can fire
at production. The hazard in section 2.2 stops depending on operator
vigilance ("remember not to seed secrets") and becomes structural.

## 5. What this does not solve

- **HR's edge functions themselves** still run on hosted Supabase. This
  design is about the cron wiring being portable, not about where functions
  execute. A full HR compat runtime is the separate theoretical render the
  matrix already refuses (`hr` is excluded from `render` by design).
- **pg_cron itself** is a Supabase/PostgreSQL-with-pg_cron assumption. The
  invest/wellness pattern tolerates an external scheduler calling the
  dispatcher SQL instead; the same applies here but is not the default.
- **Legacy residue wirings** are out of scope — they are dropped with the
  residue, not ported.
- This design is unvalidated theory until HR needs it. Its admission-matrix
  shape is SQL-proven elsewhere (invest/wellness), but the generic
  dispatcher itself has no implementation or tests because implementing it
  now would be speculative work on a project that is staying hosted.

## 6. Relation to the ledger

The mixed-migration review (runbook section 3) found no entangled
migrations; combined with this design, the HR theoretical path is now
complete on paper: separation is mechanical (keep/drop ledger), scheduling
is portable (this design), and the remaining work — if HR ever migrates —
is implementation against evidence, not research.
