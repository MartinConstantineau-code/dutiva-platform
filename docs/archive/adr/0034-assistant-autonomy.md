# ADR-0034: How much each assistant may do, chosen by the person [superseded]

**Status:** superseded — retained for history.
**Superseded:** 2026-12-29; active successor(s): [ADR-0047](../../adr/0047-ai-speech-autonomy.md), [ADR-0052](../../adr/0052-press.md).
**Date:** 2026-11-26
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva assistant, both binding surfaces and each product.
**Builds on:** [ADR-0018](0018-one-ai-pattern.md),
[ADR-0002](0002-identity-and-cross-domain-memory.md),
AGENTS.md architecture rules 1, 3 and 4.

## Current reading

Autonomy is an explicitly granted, product-local capability, not an
assistant's general permission. [ADR-0037](0037-sentinel-managed-protection.md)
authorizes Sentinel's separate client-granted deterministic security
execution and policy enforcement path; it does not raise generic assistant
ceilings or permit model-written verdicts. The accepted rules and narrow exceptions
are consolidated below. [The historical record](../../validation/0034-autonomy-history.md)
preserves original decisions, amendments, technical details and evidence.

## Context

The founder chose assistants that can do legwork and perform permitted
routine actions. People must retain control, be able to work manually,
and never be pushed to increase autonomy. Product safety, data isolation
and server verdict authority remain unchanged.

## Decision

1. **Four levels per product.** Stored in that product's vault:
   - `off`: no assistant; manual work remains available.
   - `suggest`: answer and draft on request (default).
   - `prepare`: also look unasked and queue proposals, without
     carrying out their proposed changes.
   - `act`: execute explicitly permitted routine, reversible
     actions within the person's limits; log them and offer undo.
     Other eligible actions remain proposals.
   Crisis handling is independent of assistant level. A user-chosen
   weekly look is a specific exception to request-only suggestions,
   not an increase in action authority (see the amendment below).
2. **Action-kind ceilings.** These are ceilings, not automatic grants.

   | Kind | Scope | Highest level |
   |---|---|---|
   | `read` | Summarize, search, explain | `act` |
   | `organize` | Tag, file, group own items | `act` |
   | `remind` | Own reminders | `act` |
   | `draft` | Local documents, replies, plans | `act` |
   | `record` | Records other organization members see | `prepare` |
   | `send` | Anything reaching another person | `prepare` |
   | `money` | Trades, payments, prices, cash entries | `prepare` |
   | `verdict` | Compliance findings, legal steps, termination | `suggest` |

   No automated model path answers crisis turns. The product's
   stricter rules always apply. Careers' recorded server-side auto-apply
   consent is the narrow exception to the send ceiling (below);
   it is not a general authorization to send. Press's recorded memory
   exception is unresolved against ADR-0001/0002. Permanent Library
   deletion is unresolved against the reversible-act requirement.
3. **One proposal queue.** Keep the action, kind, provenance, touched
   records, origin and expiry (seven days). Conversation and scheduled
   proposals use the same queue and can be settled from either surface.
   Approval runs through ordinary domain and server checks; decline or
   expiry leaves the log line. Once application starts, its attempt is
   durable locally; if the outcome is uncertain after a crash or
   nonterminal failure, automatic expiry, withdrawal, snoozing or
   settlement by implication must not hide it before explicit recovery
   or confirmed withdrawal. Explain why it exists, when, source
   record count, why approval is required and expiry. "Later" snoozes
   for three days by default, at most thirty, without duplicating it;
   it returns with seven days to wait. "Fewer like this" suppresses
   that suggestion kind on the device, even when asked, until restored.
4. **Act limits.** The person explicitly narrows permitted collections
   or record types, hours and daily action counts per kind; quiet
   hours apply. Rule-approved actions have the same proposal and
   audit record. No broader kind may be enabled without a new
   approved amendment specifying scope, consent, limits, reversibility
   or irreversible-action disclosure, and tests.
5. **Visibility and control.** Keep "What [assistant] did", with the
   proposal, result and undo while possible. The log stays device-local.
   Pause lowers the effective level to `suggest` until resumed.
   Grouped proposals show each step and use its kind ceiling; mixed
   kinds must not evade any applicable ceiling. For HR's grouped
   conversation plan, run ordinary server checks in order, stop at
   the first refusal, log completed steps, and undo only those still
   reversible; attestations and external acts are not undone.
6. **Enforcement in code.** The core enforces levels, kind ceilings
   and limits, not the UI or model prompt. Server authority over
   writes and verdicts remains binding. Deterministic core-generated
   suggestions are distinct from model-generated proposals; local
   model restrictions in product ADRs remain binding.
7. **Execution boundary.** Device-eligible work runs locally or
   through the selected own model under ADR-0018 and the product's
   context limits. Server-dependent scheduled work runs only in the
   product project, within its authorized tenant scope and usage
   limits; general scheduled work writes proposals, not unapproved
   changes. Disclose any new server-side scheduled processing before
   shipment. HR's sweep was amended to run on the device using
   permitted cached organization records; it produces record
   proposals, not autonomous changes. Background looks respect
   runtime availability and existing sync rules.
8. **Organization ceiling.** In HR, Ops, Press and Sentinel an owner
   or admin sets per-kind limits, stored on the server and synced.
   The lowest of personal level, kind ceiling and organization
   ceiling governs. Off suppresses even requested proposals, withdraws
   pending ones and refuses approval. A ceiling below act prevents
   autonomous action. Existing server write authorization still
   applies; offline membership revocation erases cached organization
   rows, queued-write state and organization-scoped assistant proposals
   in the membership-replacement transaction, as verified in
   [validation 0256](../../validation/0256-membership-revocation-stale-cache.md).
9. **Choice without pressure.** First-use choices map to off,
   suggest and prepare. Act is opened per kind in settings.
   Lowering must be as easy as raising. No nudges toward more
   autonomy. Mira never asks for more and steps back on a hard day.
10. **Shared bilingual experience.** Same interaction pattern,
    settings, proposal explanations and log semantics, with equal
    English/French hedge strength. No cross-product data or identity
    sharing; every assistant's context and choices stay in its product.

## What each assistant does at `prepare` (first cut)

| Assistant | Recorded scope and boundary |
|---|---|
| Ellis (HR) | Deterministic expiry, policy, review and overdue-task suggestions using the device's authorized organization cache; record changes require approval. Local model context and write limits in ADR-0021 stand. Law/probation suggestions remain dependent on missing data. |
| Claire (Careers) | Job discovery, tailored drafts, deadlines and review packages; server auto-apply only under the separate recorded consent below. |
| Tally (Invest) | Check-up and decision reminders, draft cancellation and review-only draft sales when the server's Charter verdict identifies an eligible breach. Money never acts alone; no broker execution. |
| Mira (Wellness) | Sunday letter, low-battery habit and reminder suggestions; approval opens what the member finishes; no streaks or pressure. |
| Alma (Library) | Reversible personal tagging, collections and duplicate suggestions; permanent deletion is not established as reversible and requires clarification. |
| Paige (Press) | Follow-ups, review queue and campaign-completion proposals; no sending or publishing. Recorded memory exception below. |
| Helm (Ops) | Late-task and pending-approval suggestions; shared-record changes require approval. |
| Vigil (Sentinel) | Attestation renewal; risk acceptance or finding acknowledgement only when requested and allowed; server owns findings and verdicts. |

Domain specifics remain in the product ADRs. No shared feature expands
their permissions.

## Consequences

- One shared control and audit model, independently enforced in every
  product. No "autopilot" or guaranteed outcome claims.
- Approval and undo must reflect the actual operation, including
  partial failure and irreversible steps; no generic undo guarantee.
- Release proof and the original detailed action rules remain in the
  [historical record](../../validation/0034-autonomy-history.md).

## Open questions

- No general promotion of record, send, money or verdict ceilings
  has been approved. Decide any future change kind by kind.
- Reconcile Press's recorded memory exception with explicit memory
  confirmation, and Library's permanent deletion with reversible act.
- Verify stale organization-ceiling and action-limit enforcement,
  including grouped proposals; membership revocation and tenant stale
  cache enforcement are covered by validation 0256.
- Decide whether legacy unbound organization proposals
  (`organization_id` `NULL`) must be retained as inert audit content or
  erased when organizational access changes; validation 0256 covers
  only tenant-bound proposals.
- The original expiry and log questions are settled for the recorded
  implementation: seven-day proposals, device-local log.

## Build order

Historical sequencing and implementation status are preserved in the
[historical record](../../validation/0034-autonomy-history.md#build-order).
The accepted end-state rules above govern current engineering work.

## Amended 2026-11-27: HR's sweep runs on the device

Integrated in decision 7 and the product scope table. It produces
record proposals from the permitted cache, not autonomous changes.

## Amended 2026-11-27: Careers, Invest and Sentinel (step 5)

The initial Careers auto-submit retirement was explicitly superseded
by the later consent amendment. Invest and Sentinel's action-kind
restrictions are retained in the product scope table.

## Amended 2026-11-27 (later): auto-apply kept, on consent; Wellness

Careers' server job-search agent may submit applications only while
the candidate's specific recorded consent remains valid. The record
contains the consent time, versioned wording and agreed daily cap.
The server and core refuse missing consent or exceeding the cap.
Raising it requires new consent; stopping clears consent in one
tap. Giving/withdrawing is logged. Review packages remain send
proposals. No other product gains autonomous sending authority.
Wellness's device preparation scope is retained above.

## Amended 2026-11-27 (last): the organization's ceiling, one queue, Ops and Press, a quiet word

Integrated in decisions 3, 5, 7 and 8. A quiet notification requires
the per-app opt-in and enabled background look; it tells only that
a suggestion waits, once per suggestion (no Wellness count), never
the record content. Background runs do not act while paused or below
prepare except the specifically opted-in weekly look.

## Amended 2026-11-27 (evening): "Why this?", "Later", grouped suggestions

Proposal explanations, snooze and grouped actions are integrated
in decisions 3 and 5. **Recorded Press exception:** Paige may keep
review-queue memories at "Do the legwork for me" with the switch;
the action is logged and its server memory id permits an
RLS-checked forget request. The conflict with per-memory confirmation
remains open; this text neither extends the exception nor authorizes
cross-product memory transfer.

## Amended 2026-11-27 (night): one assistant across the apps; fewer like this; a weekly look

Integrated in decisions 1, 3 and 10. A person's selected weekly day
allows a look as if requested, even at suggest; it only prepares
suggestions and never raises action authority. The quiet word obeys
the same notification settings.

## Amended 2026-11-27 (late): the direction is acting on their own, once approved

No ceilings were raised by this direction; future amendments require
the approvals, limits, disclosures and tests in decision 4.

## Amended 2026-11-27 (late night): one answer, one plan

HR conversation-plan execution and limited undo are integrated in
decision 5.

## Amended 2026-11-28: the ceiling reaches Ops, Press and Sentinel

Integrated in decision 8.

## Amended 2026-11-27 (late night): the same two switches on iOS

All eight apps use the background-look and quiet-word settings where
supported. iOS scheduling is system-controlled, not a guaranteed
hourly execution. Browsers do not offer closed-tab background looks.
Implementation details and platform evidence are in the historical
record; compilation is not proof of a scheduled run.

## Amended 2026-12-03: implementation close-out

The original close-out is preserved in the
[historical record](../../validation/0034-autonomy-history.md#amended-2026-12-03-implementation-close-out).
It records the platform feature implementation, live organization
ceiling migrations, Careers consent integration, emulator evidence,
and remaining signed-in device, notification, physical hardware and
store-signing proof. Press's production memory-undo flow still needs
its signed-in device run. No new validation is asserted here.
