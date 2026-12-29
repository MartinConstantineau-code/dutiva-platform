# Phase 0 managed-backend capability and verdict inventory

**Status:** draft point-in-time inventory (2026-12-27 UTC)
**Package:** [Backend documentation index](../archive/backend/README.md)
**Decision record:** [ADR-0040](../archive/adr/0040-local-first-bring-your-own-cloud.md)
**Migration plan:** [Supabase migration plan](../plans/supabase-migration.md)
**Machine-readable ledger:** [phase0-managed-backend-inventory.json](phase0-managed-backend-inventory.json)

## 1. Scope, evidence and limits

This is the Phase 0 capability/verdict inventory required by the migration plan. It statically inventories the seven product backend trees under `backends/` at source revision `2b5fe05`. The exhaustive object-by-object ledger is the JSON file linked above; this document is the reviewed summary and migration interpretation.

Evidence used: `backends/*/supabase/functions`, `config.toml`, migrations, HR's `schema.sql`, `tool/backend_edge_config_test.py`, `tool/sentinel_config_test.py`, `backends/hr/scripts/legacy_inventory.sql`, and RPC call sites in `backends/`, `core/`, `apps/` and `packages/`.

Limits:

- No production database, Supabase project, cron runtime, storage bucket, webhook endpoint, secret or deployed edge revision was queried.
- Static net-active cron analysis follows migration order and HR migration `0263`; it is not proof that a live scheduler is healthy.
- HR is the only product with a `schema.sql` snapshot. Other object lists are migration-derived source inventories, not live database catalogs.
- RPC names are the observed source invocation surface. Additional database functions may be callable through grants even when no current source invokes them; the JSON therefore also inventories every database function found.
- Migration classifications are Phase 0 hypotheses, not cutover approval. Private/plaintext boundaries and verdict authority still need product-specific review.

## 2. Inventory totals

| Product | Edge functions | Net-active cron declarations | Storage buckets | Observed RPC names | Tables | Database functions |
|---|---:|---:|---:|---:|---:|---:|
| hr | 40 | 16 | 5 | 34 | 300 | 206 |
| invest | 4 | 1 | 1 | 21 | 56 | 68 |
| library | 3 | 0 | 0 | 30 | 18 | 48 |
| ops | 2 | 1 | 0 | 17 | 54 | 84 |
| press | 3 | 0 | 1 | 11 | 34 | 59 |
| sentinel | 12 | 0 | 0 | 35 | 56 | 155 |
| wellness | 8 | 3 | 1 | 34 | 77 | 111 |

The largest structural finding is HR: 300 tables in the production-shaped schema snapshot, including 42 of the 44 wrong-product Invest/Wellness/Press residue tables tracked by `backends/hr/scripts/legacy_inventory.sql` (`invest_benchmark_marks` and `invest_news_source_mutes` are tracked by that script but absent from the scanned schema snapshot). That residue is not a target dependency; it requires an archive/export/delete decision before backend-neutral migration can be reasoned about cleanly.

Library is structurally different: `backends/README.md` says it has no hosted Supabase project, deployed function or bucket yet. Its source already separates ciphertext object operations from sync metadata and uses an external S3-compatible endpoint in configuration/tests.

## 3. Product capability matrix

| Product | Dominant current capabilities | Initial Phase 0 classification | Verdict/control-plane pressure |
|---|---|---|---|
| Library | Encrypted object storage, ciphertext sync metadata, device registration, lifecycle/erasure | Member-owned object storage plus portable PostgreSQL or member-controlled sync endpoint | Ordering/admission, quota, lifecycle and erasure receipts; no financial/legal verdict inventory found in this scan |
| Invest | AI gateway, exact financial/order/cash control, market-data distribution, public invite/status, sync/erasure | Personal/private records local-first; exact server verdicts and small telemetry/entitlement ledgers portable PostgreSQL; market distribution may be non-database | Orders, fills, cash posting, book marks/snapshots, account/position guards, charter lifecycle and bot sweep outcomes |
| Wellness | Private portal records, community coordination/moderation, AI/voice gateway, notifications, identity/erasure | Private portal records local-first; community moderation and small identity/notification/entitlement ledgers portable PostgreSQL; voice/AI services non-database where possible | Moderation events/standing, Mira entitlement/usage claims, voice permits, memory consent/receipts and erasure receipts |
| HR/Careers | Organization control plane, advisor/candidate AI, billing, support, external integrations, signing, compliance/audit, notifications | Organization control plane on portable PostgreSQL; billing/webhooks/notification workers non-database at edges; legacy cross-product residue removed before migration | Compliance scores/snapshots, application status, signing state, export/audit events, support workflow, billing entitlement and organization lifecycle |
| Press | Editorial organization control plane, AI drafting/proposals, newsroom/public distribution, assets | Organization control plane on portable PostgreSQL; public files/feeds object/non-database distribution | Newsroom publication state, editorial workflow, organization lifecycle, export/erasure receipts |
| Ops | Organizational finance/governance/workflow control plane, AI assistant/proposals | Organization control plane on portable PostgreSQL | Finance/governance/workflow state, approvals, organization lifecycle, export/erasure receipts |
| Sentinel | Security control plane, managed enrollment/command/receipt/audit, probe execution, AI triage | Organization-controlled or Dutiva-managed portable PostgreSQL control plane; probe/execution workers non-database at edges | Security findings, risk acceptance, control states, attestations, managed command admission/receipts, enrollment/rotation/revocation and audit export |

### Heuristic table-level classification distribution

These counts come from the JSON object ledger's `migration_classification_guess` fields. They are useful for seeing shape, not for approving migration: several rows need product-level splitting rather than one table-level answer.

| Product | Table-count distribution |
|---|---|
| HR/Careers | 225 organizational control plane/portable PostgreSQL; 42 legacy cross-product residue; 18 AI/workflow telemetry metadata; 8 billing/entitlement; 7 notification/token/preference |
| Invest | 26 private local-first candidates; 15 AI/personal local-first candidates; 6 split private/exact financial verdict state; 5 market/public distribution candidates; 2 erasure/audit; 2 sync metadata |
| Library | 9 sync endpoint/metadata; 6 object-storage metadata; 2 erasure/audit; 1 additional sync metadata |
| Ops | 42 organizational control plane; 6 AI/workflow telemetry metadata; 3 erasure/audit; 2 sync metadata; 1 notification/token/preference |
| Press | 22 organizational control plane; 8 AI/workflow telemetry metadata; 3 erasure/audit; 1 sync metadata |
| Sentinel | 31 security verdict/control plane; 23 organizational workspace control plane; 1 erasure/audit; 1 sync metadata |
| Wellness | 24 service/AI metadata or small entitlement state; 21 community/moderation control plane; 21 private local-first candidates; 4 sync metadata; 3 notification/token/preference; 2 erasure/audit; 1 billing/entitlement; 1 unresolved/review |

## 4. Edge-function inventory

The deployment-auth meaning of `verify_jwt=false` is product-specific: public intake, provider webhooks, internal worker secrets, durable erasure recovery or Sentinel device proof. It is not treated as “unauthenticated” without reading `config.toml` and the reviewed config tests.

### hr

| Function | Gateway/auth boundary | Capabilities | Initial migration classification |
|---|---|---|---|
| `advisor-agent-action` | member JWT required/reviewed member-function boundary | AI gateway<br>verdict/control plane | organization control plane on portable PostgreSQL plus non-database AI service<br>Advisor agent action execution boundary. |
| `advisor-chat` | member JWT required/reviewed member-function boundary | AI gateway | organization control plane on portable PostgreSQL plus non-database AI service<br>HR advisor chat and memory extraction surface. |
| `advisor-safety-event` | member JWT required/reviewed member-function boundary | AI gateway<br>verdict/control plane | small portable PostgreSQL safety/telemetry ledger<br>Advisor safety event recording. |
| `beta-cohort-status` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | public distribution | non-database public status endpoint plus small portable PostgreSQL beta ledger<br>Public beta cohort status. |
| `candidate-ai` | member JWT required/reviewed member-function boundary | AI gateway | organization control plane on portable PostgreSQL plus non-database AI service<br>Careers candidate assistant surface inside the recorded HR/Careers shared backend exception. |
| `candidate-job-agent` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | AI gateway<br>verdict/control plane | organization control plane on portable PostgreSQL plus non-database scan/submission worker<br>Candidate job scan/submission worker inside the HR/Careers shared backend exception. |
| `create-advisor-pack-checkout` | member JWT required/reviewed member-function boundary | billing/entitlement verification | non-database payment-provider endpoint plus small portable PostgreSQL entitlement ledger |
| `create-beta-signup` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | public distribution | non-database public intake endpoint plus small portable PostgreSQL beta ledger<br>Signed-out beta signup intake. |
| `create-checkout-session` | member JWT required/reviewed member-function boundary | billing/entitlement verification | non-database payment-provider endpoint plus small portable PostgreSQL entitlement ledger |
| `create-portal-session` | member JWT required/reviewed member-function boundary | billing/entitlement verification | non-database payment-provider endpoint plus small portable PostgreSQL entitlement ledger |
| `create-public-support-ticket` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | public distribution<br>community/multi-user coordination | non-database public intake endpoint plus portable PostgreSQL support workflow<br>Signed-out support ticket intake. |
| `create-support-ticket` | member JWT required/reviewed member-function boundary | community/multi-user coordination | portable PostgreSQL workflow/coordination store |
| `delete-personal-account` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | identity/session service<br>verdict/control plane | portable PostgreSQL identity/audit/erasure ledger |
| `export-audit-trail` | member JWT required/reviewed member-function boundary | verdict/control plane | portable PostgreSQL audit/export ledger<br>Audit export evidence, not an AI surface. |
| `inbound-email` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | community/multi-user coordination | non-database email ingress plus portable PostgreSQL workflow state<br>Signed provider email ingress for workspace/support workflows. |
| `integration-webhook` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | community/multi-user coordination | non-database webhook ingress plus portable PostgreSQL workflow/audit state |
| `monitor-law-changes` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane<br>public distribution | non-database public-source ingestion worker plus portable PostgreSQL corpus/control state<br>Scheduled public legal-source ingestion into the HR knowledge/control plane. |
| `notify-signing-status` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | notification delivery | non-database notification worker plus portable PostgreSQL control state |
| `organization-deletion-notify` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | notification delivery | non-database notification worker plus portable PostgreSQL control state |
| `policy-review-scheduler` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | portable PostgreSQL control-plane state plus small worker |
| `purge-organizations` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | portable PostgreSQL control-plane state plus small worker |
| `record-export` | member JWT required/reviewed member-function boundary | verdict/control plane | portable PostgreSQL export/audit ledger<br>Export protection and audit evidence. |
| `record-score-snapshots` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | portable PostgreSQL control-plane store |
| `report-error` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | non-database error-intake endpoint plus small portable PostgreSQL telemetry ledger<br>Privacy-limited first-party error reporting. |
| `resend-webhook` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | notification delivery | non-database webhook ingress plus portable PostgreSQL workflow/audit state |
| `send-law-updates` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | notification delivery | non-database notification worker plus portable PostgreSQL law-update state<br>Law-update notification fan-out. |
| `send-org-invite` | member JWT required/reviewed member-function boundary | identity/session service<br>notification delivery | portable PostgreSQL organization/invite ledger plus non-database notification delivery<br>Organization invitation delivery. |
| `send-signing-invite` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | notification delivery<br>verdict/control plane | non-database notification worker plus portable PostgreSQL signing workflow state<br>Signing invitation delivery for server-controlled document workflow. |
| `set-service-status` | member JWT required/reviewed member-function boundary | verdict/control plane<br>public distribution | small portable PostgreSQL service-status ledger<br>Operational service-status control surface. |
| `signing-reminder-scheduler` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | notification delivery<br>verdict/control plane | non-database notification worker plus portable PostgreSQL control state<br>portable PostgreSQL control-plane state plus small worker |
| `stripe-webhook` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | billing/entitlement verification | non-database payment-provider webhook plus small portable PostgreSQL entitlement ledger<br>Stripe-signed billing webhook. |
| `support-agent-action` | member JWT required/reviewed member-function boundary | AI gateway<br>community/multi-user coordination | non-database AI service plus portable PostgreSQL telemetry/budget/workflow state<br>portable PostgreSQL workflow/coordination store |
| `support-analytics-event` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | community/multi-user coordination | non-database analytics intake plus small portable PostgreSQL aggregate/rate-limit ledger<br>Privacy-limited support analytics event intake. |
| `support-attachment-action` | member JWT required/reviewed member-function boundary | encrypted object/blob storage<br>community/multi-user coordination | object storage plus portable PostgreSQL metadata/control state<br>portable PostgreSQL workflow/coordination store |
| `support-attachment-scan` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | encrypted object/blob storage<br>community/multi-user coordination | object storage plus portable PostgreSQL metadata/control state<br>portable PostgreSQL workflow/coordination store |
| `support-call-scheduler` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane<br>community/multi-user coordination | portable PostgreSQL control-plane state plus small worker<br>portable PostgreSQL workflow/coordination store |
| `support-confirm-call` | member JWT required/reviewed member-function boundary | community/multi-user coordination | portable PostgreSQL workflow/coordination store |
| `support-firstline` | member JWT required/reviewed member-function boundary | AI gateway<br>community/multi-user coordination | non-database AI service plus portable PostgreSQL telemetry/budget/workflow state<br>portable PostgreSQL workflow/coordination store |
| `support-notify` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | notification delivery<br>community/multi-user coordination | non-database notification worker plus portable PostgreSQL control state<br>portable PostgreSQL workflow/coordination store |
| `workspace-integration` | member JWT required/reviewed member-function boundary | verdict/control plane | portable PostgreSQL control-plane store |

### invest

| Function | Gateway/auth boundary | Capabilities | Initial migration classification |
|---|---|---|---|
| `invest-ai` | member JWT required/reviewed member-function boundary | AI gateway | non-database AI service plus small portable PostgreSQL telemetry/budget store<br>Member-authorized assistant/inference surface; personal private content is a local-first migration candidate. |
| `invest-bot` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane<br>identity/session service | portable PostgreSQL<br>Server writes exact financial/order/cash verdicts, sweep state and erasure receipts; private portfolio content may split local-first. |
| `invest-invite` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | public distribution | non-database intake endpoint plus small portable PostgreSQL ledger<br>Signed-out invite request intake. |
| `invest-sweep-health` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | public distribution | non-database health endpoint<br>Deliberately public dead-man switch exposing only sweep freshness/counts. |

### library

| Function | Gateway/auth boundary | Capabilities | Initial migration classification |
|---|---|---|---|
| `library-storage` | member JWT required/reviewed member-function boundary | encrypted object/blob storage | object storage + portable PostgreSQL metadata/control plane<br>Ciphertext object operations, quota, lifecycle and export support; uses an external S3-compatible endpoint rather than Supabase Storage. |
| `library-sweep` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | portable PostgreSQL plus small worker<br>Internal lifecycle sweep for expired uploads, object deletion, retention and cleanup. |
| `library-sync` | member JWT required/reviewed member-function boundary | synchronization transport<br>identity/session service | portable PostgreSQL or member/organization-controlled sync endpoint<br>Device registration, encrypted sync writes/feed, recovery-key metadata and export metadata. |

### ops

| Function | Gateway/auth boundary | Capabilities | Initial migration classification |
|---|---|---|---|
| `ops-ai` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | AI gateway<br>verdict/control plane | organization control plane on portable PostgreSQL<br>Helm assistant, proposals, drafting, memory review, export and erasure boundary. |
| `ops-sweep` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | organization control plane on portable PostgreSQL plus small worker<br>Scheduled organizational workflow/finance/governance sweep. |

### press

| Function | Gateway/auth boundary | Capabilities | Initial migration classification |
|---|---|---|---|
| `press-ai` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | AI gateway<br>verdict/control plane | organization control plane on portable PostgreSQL<br>Editorial assistant, proposals, drafting, memory review, export and erasure boundary. |
| `press-desk` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane<br>public distribution | organization control plane on portable PostgreSQL plus small worker<br>Newsroom/desk sweep and feed synchronization. |
| `press-file` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | public distribution<br>encrypted object/blob storage | object storage plus organization control-plane metadata<br>Public newsroom file serving for rows visible in that newsroom. |

### sentinel

| Function | Gateway/auth boundary | Capabilities | Initial migration classification |
|---|---|---|---|
| `sentinel-ai` | member JWT required/reviewed member-function boundary | AI gateway | organization control plane on portable PostgreSQL<br>Member-authorized Sentinel assistant/triage surface. |
| `sentinel-bot` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | organization-controlled or Dutiva-managed control plane on portable PostgreSQL<br>Sweep, verification, report import, account erasure and control-plane writes. |
| `sentinel-managed-audit-export` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | organization-controlled or Dutiva-managed security control plane on portable PostgreSQL<br>Managed-device authorization/enrollment/receipt/audit boundary; security-sensitive and requires explicit product control-plane review. |
| `sentinel-managed-command` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | organization-controlled or Dutiva-managed security control plane on portable PostgreSQL<br>Managed-device authorization/enrollment/receipt/audit boundary; security-sensitive and requires explicit product control-plane review. |
| `sentinel-managed-dispatch` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | organization-controlled or Dutiva-managed security control plane on portable PostgreSQL<br>Managed-device authorization/enrollment/receipt/audit boundary; security-sensitive and requires explicit product control-plane review. |
| `sentinel-managed-enrollment` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | organization-controlled or Dutiva-managed security control plane on portable PostgreSQL<br>Managed-device authorization/enrollment/receipt/audit boundary; security-sensitive and requires explicit product control-plane review. |
| `sentinel-managed-enrollment-renewal` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | organization-controlled or Dutiva-managed security control plane on portable PostgreSQL<br>Managed-device authorization/enrollment/receipt/audit boundary; security-sensitive and requires explicit product control-plane review. |
| `sentinel-managed-enrollment-rotation` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | organization-controlled or Dutiva-managed security control plane on portable PostgreSQL<br>Managed-device authorization/enrollment/receipt/audit boundary; security-sensitive and requires explicit product control-plane review. |
| `sentinel-managed-enrollment-status` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | organization-controlled or Dutiva-managed security control plane on portable PostgreSQL<br>Managed-device authorization/enrollment/receipt/audit boundary; security-sensitive and requires explicit product control-plane review. |
| `sentinel-managed-execution-precheck` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | organization-controlled or Dutiva-managed security control plane on portable PostgreSQL<br>Managed-device authorization/enrollment/receipt/audit boundary; security-sensitive and requires explicit product control-plane review. |
| `sentinel-managed-receipt` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | organization-controlled or Dutiva-managed security control plane on portable PostgreSQL<br>Managed-device authorization/enrollment/receipt/audit boundary; security-sensitive and requires explicit product control-plane review. |
| `sentinel-probe` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | verdict/control plane | small non-database probe worker plus portable PostgreSQL control-plane state<br>Internal probe smoke/sweep entry. |

### wellness

| Function | Gateway/auth boundary | Capabilities | Initial migration classification |
|---|---|---|---|
| `community-moderate` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | community/multi-user coordination<br>verdict/control plane | portable PostgreSQL community/moderation control plane<br>Internal moderation worker; server-visible community content is inherently shared. |
| `community-review` | member JWT required/reviewed member-function boundary | community/multi-user coordination<br>verdict/control plane | portable PostgreSQL community/moderation control plane<br>Moderation review, sanctions, invites and space administration. |
| `community-submit` | member JWT required/reviewed member-function boundary | community/multi-user coordination | portable PostgreSQL community coordination store<br>Community posts, notes, holds, follows and appeals; separate from private portal records. |
| `mira-chat` | member JWT required/reviewed member-function boundary | AI gateway | non-database AI service plus small portable PostgreSQL entitlement/telemetry store<br>Managed assistant surface; personal conversations/memories are local-first migration candidates. |
| `portal-account` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | identity/session service | small portable PostgreSQL identity/erasure ledger<br>Member account and durable erasure operations. |
| `portal-embed` | member JWT required/reviewed member-function boundary | AI gateway | non-database indexing/embedding service plus portable PostgreSQL corpus metadata<br>Knowledge corpus indexing, embeddings and revocation. |
| `portal-notify` | verify_jwt=false; provider signature, public intake, device proof or in-band secret as documented in config.toml | notification delivery | non-database notification worker plus small portable PostgreSQL token/preference store<br>Internal notification drain; wake signals only is the target. |
| `portal-voice` | member JWT required/reviewed member-function boundary | AI gateway | non-database voice service plus small portable PostgreSQL permit/telemetry store<br>Managed voice transcription/speech permit surface. |

## 5. Scheduled jobs, storage, ingress and auth

### Net-active cron declarations found by static migration scan

- **hr:** `purge-client-error-data` (`23 * * * *`, 0019_client_error_reports.sql), `purge-ai-telemetry-data` (`17 4 * * *`, 0031_ai_telemetry_retention.sql), `monitor-law-changes-daily` (`0 7 * * *`, 0035_schedule_law_monitor.sql), `support-attachment-scan` (`*/10 * * * *`, 0038_support_attachment_scan.sql), `support-call-scheduler-sweep` (`*/15 * * * *`, 0045_support_scheduled_calls.sql), `law-update-digest-weekly` (`0 8 * * 1`, 0046_law_update_digest.sql), `support-analytics-rollup` (`0 1 * * *`, 0047_support_analytics.sql), `purge-support-analytics-rate-limit` (`17 * * * *`, 0052_purge_support_analytics_rate_limit.sql), `record-score-snapshots-daily` (`30 5 * * *`, 0068_score_formula_v2.sql), `record-score-snapshots-month-close` (`5,25,45 0 1 * *`, 0070_score_snapshot_close_retries.sql), `signing-reminder-sweep` (`0 */6 * * *`, 0083_hr_signing_reminder_schedule.sql), `policy-review-sweep` (`15 13 * * *`, 0117_policy_review_reminders.sql), `finance-debt-maturity-daily` (`15 7 * * *`, 0177_finance_debt_maturity_notifications.sql), `candidate-job-agent-daily` (`30 7 * * *`, 0179_candidate_job_agent.sql), `support-notify-drain` (`* * * * *`, 0239_quiet_notify_drain.sql), `purge-organizations` (`41 5 * * *`, 0249_organization_deletion.sql)
- **invest:** `invest-memory-housekeeping` (`24 4 * * *`, 0034_memory_housekeeping_cron.sql)
- **library:** none found
- **ops:** `ops-sweep` (`17 * * * *`, 0006_ops_sweep_schedule.sql)
- **press:** none found
- **sentinel:** none found
- **wellness:** `portal-notify` (`*/15 * * * *`, 20261023000005_notifications.sql), `community-moderate` (`7,37 * * * *`, 20261023000006_portal_community.sql), `portal-memory-housekeeping` (`23 4 * * *`, 20261124000000_portal_memory_housekeeping_cron.sql)

HR migration `0263_retire_legacy_portal_jobs.sql` dynamically unschedules the eight retired Invest/Wellness/Press portal jobs; those jobs are excluded from the net-active list even though earlier migrations contain their `cron.schedule` calls.

### Supabase Storage buckets declared in migrations

- **hr:** `finance-evidence` (public=false), `health-journal-images` (public=false), `hr-document-exports` (public=false), `hr-documents` (public=false), `support-attachments` (public=false)
- **invest:** `invest-chat` (public=false)
- **library:** none found
- **ops:** none found
- **press:** `press-assets` (public=false)
- **sentinel:** none found
- **wellness:** `community-media` (public=false)

Library does not declare a Supabase bucket in migrations; its function source uses S3-compatible endpoint/bucket environment variables. `hr-documents` is present only as a migration that forces an existing bucket private, so the scan records the privacy correction but cannot prove the bucket's current live existence. HR's `health-journal-images` bucket belongs to the same wrong-product legacy-residue problem as the retired Health tables and needs the same archive/export/delete decision rather than migration as a target dependency.

### Public, webhook and in-band ingress

- **Explicit public/signed-out surfaces:** HR `create-public-support-ticket`, `create-beta-signup`, `beta-cohort-status`, `report-error`, `support-analytics-event`; Invest `invest-invite`, `invest-sweep-health`; Press `press-file` for public newsroom files.
- **Provider/webhook surfaces:** HR `stripe-webhook`, `resend-webhook`, `integration-webhook`, `inbound-email`.
- **Durable-erasure/member self-authentication surfaces:** HR `delete-personal-account`; Invest `invest-bot`; Ops `ops-ai`; Press `press-ai`; Wellness `portal-account`. These deliberately bypass gateway JWT rejection only so expired/deleted-member receipts can finish the exact erasure they name.
- **Internal cron/worker surfaces:** HR law/support/signing/policy/purge/notify workers; Invest bot sweep support; Library `library-sweep`; Ops `ops-sweep`; Press `press-desk`; Wellness `community-moderate`, `portal-notify`; Sentinel probe/managed internal entries.
- **Sentinel device/proof ingress:** enrollment, renewal, rotation, status, receipt and dispatch/control functions use canonical device proof or in-band service secrets rather than member JWTs.

### Supabase Auth/GoTrue dependence

| Product | `auth.uid()` references | `auth.users` references | Auth admin/user API references | Interpretation |
|---|---:|---:|---:|---|
| hr | 1052 | 203 | 25 | heavy identity/RLS dependence across HR/Careers and legacy residue |
| invest | 144 | 85 | 5 | product-local account/session dependency |
| library | 27 | 18 | 2 | reviewed sign-in code plus member JWT boundary; no hosted project yet |
| ops | 91 | 67 | 4 | product-local account/session dependency |
| press | 90 | 47 | 4 | product-local account/session dependency |
| sentinel | 102 | 52 | 4 | product-local account/session dependency |
| wellness | 339 | 123 | 10 | product-local account/session dependency |

Every product currently depends on Supabase Auth concepts for identity/RLS or member verification. None of these counts proves production traffic; they measure source coupling only. They are occurrence counts in the scanned source corpus, not unique call sites or live database objects, and migration-derived products can repeat definitions across migrations. Portable PostgreSQL migration therefore needs an explicit identity/session replacement or adapter per product, not just database movers.

### PostgREST, RLS, service-role and database-webhook coupling

| Product | RLS-enabled tables | Policy statements | Direct PostgREST table candidates | TypeScript files referencing service role | Database webhook references |
|---|---:|---:|---:|---:|---:|
| hr | 300 | 687 | 47 | 40 | 0 |
| invest | 34 | 55 | 46 | 3 | 0 |
| library | 18 | 15 | 6 | 4 | 0 |
| ops | 22 | 34 | 28 | 1 | 0 |
| press | 13 | 17 | 26 | 1 | 0 |
| sentinel | 29 | 33 | 24 | 1 | 0 |
| wellness | 74 | 156 | 44 | 8 | 0 |

No `supabase_functions.hooks`/explicit database-webhook reference was found in this static scan. Service-role use is concentrated in edge-function/server code, but the count is file-level coupling rather than a secret inventory; no secrets were read or copied. Direct PostgREST table candidates are in the JSON ledger and include both member-bound reads and service-role control-plane access. For migration-derived products, policy counts are statements across the migration corpus rather than a live unique-policy catalog; HR uses its schema snapshot.

### Notification and billing object candidates

- **hr push/notification candidates:** `public.invest_notification_prefs`, `public.notification_log`, `public.portal_notification_prefs`
- **hr billing/entitlement candidates:** `apply_organization_billing`, `backfill_organization_billing_from_profiles`, `create-advisor-pack-checkout`, `create-checkout-session`, `pin_organization_billing_columns`, `pin_profile_billing_columns`, `public.ai_advisor_credits`, `public.ai_advisor_org_credits`, `public.ai_advisor_org_overage_months`, `public.ai_advisor_overage_months`, `public.ai_advisor_rollover_credits`, `public.billing_events`, `public.organization_billing_events`, `public.stripe_webhook_events`, `record_billing_event`, `resolve_user_billing_organization`, `set_advisor_overage_opt_in`, `stripe-webhook`
- **invest push/notification candidates:** none found
- **invest billing/entitlement candidates:** none found
- **library push/notification candidates:** none found
- **library billing/entitlement candidates:** none found
- **ops push/notification candidates:** none found
- **ops billing/entitlement candidates:** none found
- **press push/notification candidates:** none found
- **press billing/entitlement candidates:** none found
- **sentinel push/notification candidates:** none found
- **sentinel billing/entitlement candidates:** none found
- **wellness push/notification candidates:** `public.portal_device_tokens`, `public.portal_notification_prefs`, `public.portal_push_subscriptions`
- **wellness billing/entitlement candidates:** `entitlement_grant`, `entitlement_revoke`, `public.portal_entitlements`

These candidate lists are intentionally broad because they are generated from object names. They identify where a product review must separate wake-only notification metadata, preferences, audit logs, actual provider tokens, entitlement state and payment-provider identifiers.

Reviewed billing/entitlement interpretation: HR has the only full payment-provider surface found in this scan — Stripe checkout/portal/webhook functions, `stripe_webhook_events`, organization billing events, profile/organization plan/subscription columns and advisor credit/overage/rollover tables. Wellness has a smaller product entitlement surface (`portal_entitlements`, `entitlement_grant`, `entitlement_revoke`) plus Mira allowance/turn state. No comparable billing entitlement object was found by name in Invest, Library, Ops, Press or Sentinel; that absence is a static-scan result, not proof that no account/plan logic exists outside these backend trees.

## 6. Observed RPC inventory

- **hr** (34):
  `_hr_org_admin_emails`, `_inbound_email_notify_admins`, `_integration_event_notify_admins`, `acquire_cron_lock`, `apply_organization_billing`, `claim_ai_usage`
  `claim_candidate_agent_scan`, `claim_candidate_ai_call`, `claim_candidate_ai_calls`, `claim_export_slot`, `current_user_is_workspace_member`, `grant_ai_advisor_org_pack`
  `grant_ai_advisor_pack`, `hr_policies_flag_overdue_for_review`, `hr_policies_orgs_needing_reminder`, `hr_row_sync_write`, `hr_signing_recipients_needing_reminder`, `ingest_client_error_report`
  `ingest_support_analytics_events`, `is_admin`, `is_org_admin`, `is_org_member`, `match_advisor_guidance`, `org_member_has_module`
  `organizations_due_for_purge`, `purge_organization`, `read_integration_secret`, `release_cron_lock`, `reserve_candidate_submission`, `resolve_user_billing_organization`
  `revoke_integration_secret`, `send_hr_document_for_signature`, `settle_candidate_submission`, `store_integration_secret`
- **invest** (21):
  `ai_claim_usage`, `ai_cost_daily`, `ai_cost_month_provider_spend`, `invest_apply_split`, `invest_charter_draft_sync_write`, `invest_charter_lifecycle_commit`
  `invest_charter_lifecycle_replay`, `invest_claim_invite`, `invest_erase_account`, `invest_execute_fill`, `invest_mark_book`, `invest_market_news_latest`
  `invest_memory_v2_apply`, `invest_memory_v2_create`, `invest_patch_strategy`, `invest_post_cash_exact`, `invest_post_cash_once_exact`, `invest_post_recurring`
  `invest_realized_fills_export`, `invest_replace_idea_themes`, `invest_row_sync_write`
- **library** (30):
  `shelf_add_manifest_chunks`, `shelf_apply_sync_write`, `shelf_begin_account_erasure`, `shelf_cancel_rewrite`, `shelf_chunk_deletion_pending`, `shelf_claim_object_deletions`
  `shelf_claim_rewrite_cleanups`, `shelf_claim_storage_rate`, `shelf_commit_manifest`, `shelf_complete_chunk`, `shelf_complete_rewrite`, `shelf_export_chunks`
  `shelf_export_metadata`, `shelf_finish_account_erasure`, `shelf_finish_object_deletion`, `shelf_finish_rewrite_cleanup`, `shelf_item_object_cleanup_pending`, `shelf_item_object_cleanup_pending_many`
  `shelf_mark_chunk_sign`, `shelf_object_deletion_users`, `shelf_open_upload`, `shelf_prepare_item_chunk_deletion`, `shelf_prepare_lifecycle`, `shelf_put_recovery_key`
  `shelf_register_device`, `shelf_rename_device`, `shelf_revoke_device`, `shelf_rewrite_operation`, `shelf_sign_rewrite`, `shelf_sync_feed`
- **ops** (17):
  `ops_acquire_lock`, `ops_claim_ai_usage`, `ops_claim_invitations`, `ops_erase_account`, `ops_fire_workflow`, `ops_helm_clear_thread`
  `ops_helm_draft_comms`, `ops_helm_draft_document`, `ops_helm_draft_plan`, `ops_invite`, `ops_memberships`, `ops_orgs_due_for_purge`
  `ops_purge_org`, `ops_release_lock`, `ops_row_sync_write`, `ops_start_workflow`, `ops_team`
- **press** (11):
  `is_press_member`, `press_acquire_lock`, `press_claim_ai_usage`, `press_erase_account`, `press_memberships`, `press_newsroom`
  `press_newsroom_release`, `press_orgs_due_for_purge`, `press_purge_org`, `press_release_lock`, `press_row_sync_write`
- **sentinel** (35):
  `is_sentinel_member`, `sentinel_acquire_lock`, `sentinel_admit_risk_accept`, `sentinel_audit_export_rate_limit`, `sentinel_claim_ai_usage`, `sentinel_claim_invitations`
  `sentinel_claim_run`, `sentinel_claim_suggestion`, `sentinel_command_rate_limit`, `sentinel_delete_account`, `sentinel_dispatcher_rate_limit`, `sentinel_enrollment_rate_limit`
  `sentinel_execution_rate_limit`, `sentinel_managed_admit_command`, `sentinel_managed_audit_anchor_export`, `sentinel_managed_audit_service_export`, `sentinel_managed_begin_dispatch`, `sentinel_managed_consume_invite`
  `sentinel_managed_dispatch_work`, `sentinel_managed_enrollment_expiry`, `sentinel_managed_enrollment_status_poll`, `sentinel_managed_execution_recheck`, `sentinel_managed_receipt_device_key`, `sentinel_managed_receipt_exact_key`
  `sentinel_managed_recheck_execution`, `sentinel_managed_record_receipt`, `sentinel_managed_renew_enrollment`, `sentinel_managed_rotate_enrollment_key`, `sentinel_managed_signer_key`, `sentinel_memberships`
  `sentinel_probe_budget`, `sentinel_purge_deleted_orgs`, `sentinel_receipt_rate_limit`, `sentinel_release_lock`, `sentinel_row_sync_write`
- **wellness** (34):
  `community_hold_count`, `community_profile_page`, `community_set_block`, `community_set_follow`, `community_take_down_checkin`, `erase_member`
  `following_pool`, `for_you_pool`, `match_portal_embeddings`, `match_portal_knowledge`, `mira_ai_access`, `mira_allowance_config`
  `mira_ceiling`, `mira_plan`, `mira_spend_notice`, `mira_turn_claim`, `mira_turn_settle`, `mira_turns_today`
  `portal_checkin_mode_write`, `portal_checkin_sync_write`, `portal_guide_line_write`, `portal_guide_section_write`, `portal_habit_sync_write`, `portal_habit_tick_write`
  `portal_journal_sync_write`, `portal_journey_privacy_write`, `portal_path_step_write`, `portal_record_sync_write`, `portal_voice_check_permit`, `portal_voice_consume_permit`
  `portal_voice_issue_permit`, `portal_voice_record_trusted_text`, `rate_take`, `replace_embeddings`

The exhaustive JSON ledger includes the much larger database-function catalog. Most database functions are internal helpers, triggers or service-role-only control surfaces; “observed RPC” here means a current source invocation was found, not necessarily direct browser access.

## 7. Initial verdict inventory

| Product | Server-written or server-adjudicated state requiring explicit authority review |
|---|---|
| Invest | Order execution/fills, exact cash posting, book marks/snapshots, account/position guards, split application, strategy patching, recurring contributions, charter lifecycle, bot sweep results, memory consent/receipt state, invite claims, erasure receipts |
| Wellness | Community moderation events/standing/holds/appeals, community feed admission, Mira allowance/turn claims/settlement, memory consent/receipts, voice permit issuance/consumption, knowledge review state, notification delivery state, erasure receipts |
| Library | Device registration/revocation, sync admission/feed ordering, upload/chunk/manifest commitment, quota/rate windows, object deletion/lifecycle receipts, recovery-key operations, erasure receipts |
| HR/Careers | Compliance score snapshots, application/status transitions, document/signature state, organization/member roles, billing entitlement, support ticket state/SLA/scan outcomes, export/audit events, external integration state, organization deletion/purge, candidate submission reservation/settlement |
| Press | Newsroom publication state, editorial/content workflow, organization membership/roles, organization deletion/purge, export/erasure receipts, press file visibility |
| Ops | Finance/governance/workflow state, approvals, organization membership/roles, workflow starts/firing, organization deletion/purge, export/erasure receipts |
| Sentinel | Asset verification, findings/finding events, risk acceptance, control states/attestations/posture marks, probe/run claims, managed enrollment/grants/plans/approvals/invitations/revocations/key rotation, command admission/cancellation/dispatch/execution precheck/receipts, audit export, organization/account erasure |

This table is the highest-risk part of the inventory. A name appearing here does not mean Dutiva must operate that verdict forever; it means migration must not let clients, object storage or member-controlled endpoints accidentally become verdict authority before a product-specific control-plane decision.

## 8. Phase 0 conclusions

1. **No product is a simple “move the database” migration.** Every product couples Postgres tables/RLS/RPCs with GoTrue, edge functions, cron/worker ingress and product-specific verdict authority.
2. **Portable PostgreSQL remains justified for organizational control planes.** HR/Careers, Ops, Press and Sentinel have dense multi-user relational, audit, authorization and verdict requirements. The target is portable/self-hostable PostgreSQL behind service boundaries, not SQLite or object storage pretending to be a database.
3. **Personal private data should split from service state.** Invest private portfolio/assistant data and Wellness private portal records are local-first/encrypted-sync candidates, while exact financial verdicts, community moderation, identity/erasure ledgers, entitlement and abuse-control metadata need separate justification.
4. **Library is the correct pilot but is not deployed evidence.** Its source already matches ciphertext object storage plus metadata sync, but backends documentation says there is no hosted Supabase project, bucket or deployed function yet.
5. **HR legacy residue is a prerequisite.** The wrong-product tables tracked by the HR legacy inventory and any related schema export residue must be archived/exported/deleted or explicitly frozen before HR/Careers migration planning can be trusted.
6. **Auth is a first-class migration dependency.** Source coupling to `auth.uid()`/`auth.users` is widespread. A portable PostgreSQL target still needs product-local identity/session migration design; moving tables alone does not remove Supabase.
7. **Managed service edge can shrink.** Stripe/Resend/webhook ingress, notification workers, market/public distribution and AI/voice inference can be non-database services or small workers where their only durable state is a minimal portable PostgreSQL ledger.

## 9. Required next decisions before implementation

1. Choose the first bring-your-own-cloud profile and decide whether multi-device writes ever may use object storage alone.
2. Approve or amend the Library pilot scope using this inventory.
3. For each personal product, mark private local-first tables versus server verdict/control tables in a reviewed table-level amendment to the JSON ledger.
4. Decide the portable identity/session shape per product before schema migration design.
5. Decide the HR legacy-residue archive/export/delete path before any HR/Careers backend-neutral contract work.
6. Write the portable synchronization protocol and golden vectors before refactoring core sync callers.

## 10. JSON ledger schema

The linked JSON contains, per product: edge functions with gateway boundary/capability/classification; static net-active cron declarations; storage buckets; observed RPC names; database table and function object ledgers; auth coupling counts; push/notification candidates; and billing/entitlement candidates. `confidence` and `*_guess` fields are heuristic Phase 0 classifications and must be corrected by product review before implementation use.
