# Backend: HR and Careers

Personnel and Carrières use a common HR service boundary. This reference explains how the service handles assistant actions, signing invitations, account deletion and candidate-assistant requests, including how it avoids repeating an action after a lost response. Start with [Personnel](HR-App.md) or [Carrières](Careers-App.md).

## More technical details

## Contents

- [HR Advisor execution recovery](#hr-advisor-execution-recovery)
- [HR signing-invite recovery](#hr-signing-invite-recovery)
- [HR/Careers personal erasure](#hrcareers-personal-erasure)
- [HR/Careers candidate-agent contract and spend rail](#hrcareers-candidate-agent-contract-and-spend-rail)

Back to [Backend](Backend.md) and [Home](Home.md). HR/Careers backend
behavior split from the product backend reference.

## HR Advisor execution recovery

Migration `0298_advisor_execution_recovery.sql` separates an Advisor
execution claim from its terminal receipt. Confirmation first moves a valid
pending proposal to `executing`; `consumed` and `failed` are terminal receipts
that a repeated confirmation returns instead of executing again. A fresh
execution lease answers `execution_in_progress`; after it expires, a
compare-update leases exactly one recovery attempt while `consumed_at` keeps
the original execution time. Database, row-conflict or invite uncertainty is
not converted into a terminal failure merely because a response was lost.

Assistant writes that create or update compliance tasks and communications go
through `hr_row_sync_write` with the proposal id as their operation identity.
Created rows use that same id, so exact recovery converges on one row rather
than minting another. A row may carry `agent_proposal_id` only when the edge
proves ownership of the still-executing proposal with a service-only token
from `advisor_agent_execution_tokens`; members cannot type that attribution
into the generic sync RPC. Document approval recovers a missing approval
audit entry after the compare-written status succeeds. Signature sending
first recovers an exact proposal-attributed envelope and recipient when the
atomic envelope RPC committed but its response or the invite step was lost.

## HR signing-invite recovery

Migration `0299_signing_invite_reservation.sql` reserves the initial invite
on the recipient row before the external provider call. A completed
`last_invite_sent_at` receipt is authoritative: retrying the send does not
email that recipient again, even after Resend's 24-hour idempotency retention
expires. Within the retention window a missing completion receipt retries the
recipient/content-bound `Idempotency-Key` stored with the reservation; a retry
whose facts no longer match that key is `invite_unconfirmed`, as is a leftover
older reservation. Neither is permission to send another initial invite, and
the automatic reminder sweep excludes the unresolved recipient. A definite
provider rejection clears the reservation; a network or uncertain failure
leaves it. Same-day reminder mail still uses its own
recipient/content/date-bound idempotency key.

Validation `0130-hr-advisor-live-recovery.md` exercises the real copied Deno
edge handlers against a fully migrated disposable PostgreSQL/PostgREST backend
and a loopback provider double. It proves three narrow boundaries end to end:
an accepted-but-lost provider response recovers through the same idempotency
key with two HTTP posts but one logical provider acceptance; an expired
unconfirmed reservation makes no further provider call and remains
nonterminal; and revoked organization authority blocks even renewal of the
recovery lease without moving the lease or contacting the provider. Two real
concurrent edge clients also produce exactly one success and one
`execution_in_progress`, with one logical provider acceptance. This does not
implement the still-separate expired-reservation reconciliation decision.

## HR/Careers personal erasure

HR and Careers share one account in the HR project (ADR-0051). Personal
erasure is the authenticated `POST /functions/v1/delete-personal-account`
edge function. It reads the caller from their bearer token, refuses 409
`last_owner` while they are the only active owner of an organization that
is not already closing, and removes their uid-prefixed personal storage
objects before the irreversible account delete. Most personal rows cascade
with `auth.users`; migration `0266_personal_account_erasure.sql` makes
organization-owned actor references nullable historical attribution
(`ON DELETE SET NULL`) so those records remain with their organizations.
Migration `0274_personal_erasure_auth_trigger.sql` moves the remaining
public-schema removals into the auth-user delete's own database
transaction: Auth's refusal or any row-removal failure rolls the account
delete back together. Migration `0285_personal_erasure_predecessor_rows.sql`
covers predecessor references whose auth constraints are absent. Migration
`0286_personal_erasure_storage_receipts.sql` locks those mutable predecessor
tables during the transaction, verifies their end state, and commits only
two minimal `personal_erasure_cleanups` receipts (one per personal bucket)
with the account deletion. Migration 0287 adds the operation receipt whose
`started` state is committed before storage/auth work and whose transition
to `account_deleted` is atomic with the auth-delete trigger.

After the Auth commit the endpoint sweeps both deterministic uid storage
prefixes again, catching a concurrent upload admitted just before the
database locks. A failure is `delete_incomplete` with
`accountDeleted: true`, never success. The receipts remain and the daily
`purge-organizations` worker retries them through the same 48-hour
post-delete access-token window; each receipt is deleted only after a final
empty sweep once that window closes. The operation receipt becomes
`complete` only when the last of the two bucket receipts is being retired.
Organization-owned operational free text follows
the separate legal-retention decision. The native core calls it through
`hr_delete_account` or `careers_delete_account`; on success, and on the
post-commit `delete_incomplete` state described above, it signs out and
wipes the device.

The 44 legacy Invest/Wellness/PR tables retired by migration 0263 remain
residue, not product storage. Migration `0278_retired_portal_boundary.sql`
closes their anon/authenticated API surface, keeps them service-role-only
for a separately approved archive/erasure decision, and removes the auth
signup triggers that kept writing new access rows.
`backends/hr/scripts/legacy_inventory.sql` is the read-only production
inventory (row counts and best-effort first / last write times) that must
precede any archive/export/delete migration.
`backends/hr/scripts/check_legacy_boundary.py` is the static regression
check: no new `invest_*`, `health_*` or `pr_*` table may be added to HR, no
post-0263 migration may reintroduce the retired portals' cron jobs, trigger
helpers or edge endpoints, and the retired edge-function directories may not
return. `check_legacy_boundary_test.py` mutation-proves that guard. The
disposable full migration replay also proves no retired portal job remains
active in the final database state.

## HR/Careers candidate-agent contract and spend rail

HR and Careers JSON endpoint envelopes have transport memory ceilings before
parsing. `advisor-chat` reads at most 32 MiB, room for four image data URLs
at their existing 7,000,000-character caps plus bounded document text and
routing fields. Support tickets and staff replies read at most 128 KiB for
their existing 20,000-character description/message caps; support analytics
batches read at most 256 KiB for at most fifty small events. The other HR
and Careers JSON endpoints read at most 64 KiB for ids, actions, checkout
or integration choices, bounded operational text and small routing fields.
Oversize input is 413 `request_too_large`; these are edge-memory ceilings,
not product input-size policies.

Raw-text webhook envelopes have the same outer memory boundary before
signature verification or storage. Stripe event objects, inbound-email
metadata and integration event payloads read at most 1 MiB; Resend delivery
event metadata reads at most 256 KiB. The caps are deliberately above the
small signed event envelopes these endpoints are meant to accept; inbound
email content itself is fetched separately and remains separately truncated.
`report-error` already reads its public telemetry envelope through a 64 KiB
cancelling stream. A regression contract forbids direct unbounded
`req.json()`, `req.text()`, `req.arrayBuffer()`, `req.blob()` or
`req.formData()` parsing across product edge functions.

HR's public legislation and job-board upstreams are also bounded before
parsing or decompression. Law-monitor HTML reads at most 2 MiB and Justice
XML fallback bodies at most 8 MiB; Québec zip fallback reads at most
64 MiB, while a zip central directory or compressed entry is refused past
4 MiB and inflated entry output past 8 MiB. Candidate board posting feeds
read at most 8 MiB and one Greenhouse application form at most 256 KiB.
These are edge memory/cost ceilings for provider-controlled input, not law,
job-discovery or application policy.

HR's fixed-provider control-plane responses are bounded before parsing or
log-prefix use. Captcha verdicts, GitHub/GitLab account probes, Stripe
checkout/portal/meter responses, Resend send/error output, Google OAuth
and Calendar output, and support-scanner output read at most 64 KiB. The
Resend inbound-email Receiving API reads at most 4 MiB before its separate
text/HTML storage truncation. Fixed-provider calls stop waiting after 15
seconds; the support scanner keeps its own explicit scanner timeout. The
law monitor's Hugging Face inference calls use the model's 120 second
budget and its zip range fetches use 18 seconds. These caps and
wall-clock backstops bound provider-controlled output/stalls; they are not
provider payload policy or generation policy.

Every routed server-side OpenAI-compatible model completion goes through
`_shared/modelUpstream.ts`. That upstream call refuses redirects before a
target can receive member prompt content or a configured bearer key; only
the provider authority written in the route table may answer the request. Live-web Brave, Google News RSS and Wikipedia responses are read
through a 256 KiB ceiling before parsing; only short snippets enter the
model prompt.
The law monitor's separate fixed Hugging Face inference calls refuse
redirects for the same reason. Plain and server-sent-event completion
responses are read through the same 1 MiB transport ceiling before parsing
or accumulation, and short upstream error diagnostics are capped at 16 KiB
rather than being buffered whole for a log prefix. These are edge memory/cost
ceilings, not output-length policies.

Careers' candidate-facing writes are narrow. `candidate-ai` is the only
writer of server Claire threads/messages; migration
`0271_candidate_server_write_truth.sql` leaves authenticated candidates
read-only on those tables. Discovered jobs are likewise read-only to
clients. Migration `0269_candidate_package_queue_truth.sql` moves legacy
`queued` packages with no reservation back to `needs_review` so a
reservation never strands them outside candidate control.

`candidate-job-agent` scans on demand only after
`claim_candidate_agent_scan` (migration `0270_candidate_agent_scan_rate.sql`,
ten minutes per candidate), scores only successful answers, and submits
exactly a `needs_review` package through the reservation guard. A Greenhouse
submission first reads the public form's required questions: anything beyond
truthful basics is `manual_required`, never invented; definitive Greenhouse
4xx answers settle `failed`, while redirects, throttling/conflict/timeout,
5xx and lost responses settle `unconfirmed`. Migration
`0297_candidate_submission_unconfirmed.sql` makes that uncertainty durable
and visible instead of leaving the package in `queued` forever. The
reservation remains final replay protection, so the agent never sends the
same application twice; the candidate can read the uncertainty and close the
package, but the product does not instruct an automatic resend.

The agent never calls the model unclaimed. Before a discovered posting is
inserted it atomically claims its scoring completion through
`claim_candidate_ai_calls`; before a package it claims the two tailoring
completions. Its rail is capped at 75 model completions on the same
`candidate_ai_usage` day row as the interactive assistant (whose own lower
ceiling is unchanged), and an over-cap claim still counts so a retry burst
cannot spend the budget for free. A posting not yet claimed is not inserted,
leaving it for the next day's scan; the résumé text sent upstream is capped
at 20,000 characters per completion. A scoring failure marks the discovery
`failed`; a score below the candidate's threshold marks it `skipped` rather
than leaving it looking unprocessed.
