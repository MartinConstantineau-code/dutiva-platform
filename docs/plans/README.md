# Active plans

**Status:** active planning index
**Authority:** execution and research sequencing; supporting references retain earlier design and delivery context. Neither is decision truth, current implementation truth or validation evidence.

## Current plans

Start with the main plan for the product or capability. Each plan owns its status, remaining work and evidence links; this index does not independently track progress. The list below is the working set, not a backlog of every historic implementation phase.

| Subject | Main plan and supporting detail |
|---|---|
| Dutiva Économie | [Restoration programme](economie-restoration-plan.md) for active product scope; [Wave R1 polished ledger shell](economie-wave-r1-shell.md) for the first implementation wave; [first ledger migration](economie-slice-one.md) for the implemented Batch 1/2 foundation and still-valid ledger constraints. |
| Dutiva Investissement — calls and research | [Calls](invest-calls.md) (conditional web-view follow-up); [deeper research engine](invest-expectations-deep.md). |
| Dutiva Investissement — Tally | [Device and member-owned models](invest-tally-local.md). |
| Dutiva Santé — Mira | [Avatar and video call](mira-avatar.md); current speech limits and verification in [Voice](../wiki/Voice.md). |
| Dutiva Archive | [First portable backend pilot](library-pilot.md). |
| Shared backend | [Supabase migration](supabase-migration.md). |

For what is built today, start with [the product pages](../README.md#our-products)
and [the platform roadmap](../wiki/Roadmap.md). For binding decisions, use
[the ADR index](../adr/README.md).

## Supporting references and earlier delivery notes

These documents are retained with their existing URLs. Read them when implementing or reviewing the related main plan; do not treat them as independent execution tracks. Remaining verification and implementation obligations still apply.

| Reference | Role and where to continue |
|---|---|
| [KindBudget restoration inventory](economie-restoration-inventory.md) | Feature-family evidence and architecture conflicts for the [restoration programme](economie-restoration-plan.md). |
| [Économie implementation inventory](economie-slice-one-inventory.md) | Exact source mappings and test cases for the [ledger foundation plan](economie-slice-one.md). |
| [Économie backup cryptography review](economie-backup-cryptography-review.md) | Completed selection work; implementation and verification are governed by the [ledger foundation plan](economie-slice-one.md) and current validation evidence. |
| [Investissement expectation research port](invest-expectations.md) | First-pass contract and port sequence; the [deeper research plan](invest-expectations-deep.md) owns follow-up research. Do not infer completion of every port phase. |
| [Santé voice port](mira-voice.md) | November delivery notes and remaining device checks, subject to [current Voice](../wiki/Voice.md) and [ADR-0047](../adr/0047-ai-speech-autonomy.md). |

For superseded decisions and completed historical plans, see [the archive](../archive/README.md). For dated verification, see [the evidence register](../validation/README.md).

## Lifecycle rules

- Start the status line with a controlled label from the [documentation guide](../README.md#required-status-vocabulary); state the plan’s scope, date and next review.
- Distinguish a completed selection, implementation, runtime verification and deployment. Completed implementation narrative does not prove current behavior; evidence belongs in `../validation/` and current behavior in `../wiki/`.
- When a plan has no remaining work, mark it historical or superseded with a successor and evidence link, remove it from the working set, and retain its stable URL until a checked archive move is approved. Supporting references may stay linked without being independent plans.
- Unapproved design inputs belong in `../drafts/`, not here.
