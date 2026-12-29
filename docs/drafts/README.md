# Drafts

**Status:** active draft index; transitional under [ADR-0057](../adr/0057-documentation-architecture.md) because draft state is metadata rather than a desired permanent subject location. No files have moved yet.
**Authority:** unresolved design, privacy, legal, marketing or research inputs. Drafts are not approved plans, decision truth, implementation truth or evidence.

## Current drafts

Privacy-related drafts are grouped under [Privacy review inputs](#privacy-review-inputs) below. Other open decisions are routed by their subject; the reference inputs are not an additional implementation backlog.

- [Invest expectation data sources](invest-expectation-data-sources.md) — draft licensed/authoritative data-source design; no vendor selected or ingestion authorized.
- [Store-first landing concept](store-first-marketing-review.md) — founder-directed marketing design review, not approved launch architecture.

## Supporting research and contingent design

- [Transitional apps audit](transitional-apps-audit.md) — static KindBudget/Nova/GenAI architecture audit; the [Économie plan](../plans/economie-slice-one.md) owns approved scope and sequencing. Revisit for subsequent consolidation design, not as an independent plan.
- [HR cron URL portability](hr-cron-portability.md) — theoretical portability design; revisit only for a separately authorized HR migration conversation or scratch restore-safety review. The [decommission runbook](../operations/supabase-decommission-runbook.md) controls operational safeguards. No hosted-HR migration authorized.

## Privacy review inputs

For one review of privacy and external processing, use these four complementary inputs rather than treating any one draft as complete or approved. The controlling decisions are [identity and privacy](../adr/0046-identity-privacy-security.md) and [AI and speech](../adr/0047-ai-speech-autonomy.md).

| Review question | Working input |
|---|---|
| What leaves the device, and under which consent? | [Processor and consent mapping](privacy-processor-consent-mapping.md) |
| How should separate accounts and deliberate sharing be explained? | [Separate accounts notice](privacy-separate-accounts.md) |
| What does sharing public model files disclose? | [Shared models notice](privacy-shared-models.md) |
| What must be reviewed about Mira’s donated voice? | [June voice review](privacy-june-voice.md) |

The [privacy and security guide](../README.md#privacy-and-security) is the single reading route for current product behavior. The four drafts retain dated review material and sample notices; their reconciliation notes identify claims to verify before publication. These are review inputs, not approved privacy notices. Check each dated claim against current implementation and evidence before relying on it; publication and activation gates remain separate.

## Rules

- Every draft must carry status, date or review context near the top.
- A draft either graduates into a plan/spec/decision/evidence record, remains explicitly unresolved, or moves to `../archive/drafts/` when obsolete.
- Drafts must not be cited as approval for implementation, spending, provider selection, legal compliance or production rollout.
