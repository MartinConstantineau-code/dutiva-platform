# Memory and AI

Back to [Home](Home.md).

> **Status: designed, not built.** Nothing on this page exists in code
> yet. The `memory` and `ai` Cargo features are declared in
> `dutiva-core` but contain no modules. This page summarizes the design
> in [ADR-0001](../adr/0001-native-platform.md), sections 4 and 5, so
> the wiki covers the whole platform. The ADR is the record; when the
> two differ, the ADR wins until the code exists.

## Why memory is at the center

The apps are how people get at a long-lived record of what matters to
them: their goals, preferences and patterns, kept by them and used on
their behalf. Memory is the product. The Wellness companion (Mira) and
the Invest companion (Tally) both draw on it.

## The memory record

Every memory will be a typed record, never a loose string:

| Field | Meaning |
|---|---|
| `domain` | Which vault it belongs to: `wellness`, `invest`, … |
| `kind` | Fact, preference, goal, pattern, event, … |
| `source` | Member-entered, member-confirmed, model-proposed, imported |
| `provenance` | The rows or turns it came from |
| `scope` | `device_only`, `synced` or `shared_with_assistant` |
| `confirmed_at` | Null until the member confirms a model-proposed memory |
| `expires_at`, `review_at` | When it lapses, or should be re-asked |
| `embedding` | An on-device vector for retrieval |

## The rules

1. **The model proposes, the member confirms.** A model-proposed memory
   stays a draft until the member confirms it.
2. **Vaults are per domain.** Nothing crosses from Wellness to Invest or
   back. Crossing will be a later, explicit, per-item or per-category
   opt-in (ADR-0002, not written yet).
3. **Visible, editable, deletable.** The member can list every memory,
   see where it came from, correct it and delete it. Delete means gone
   on every device and on the server: tombstoned, then purged.
4. **Relevance is earned.** Items carry review dates; stale items drop
   out of retrieval before they are deleted.
5. **Consent stays a column on the row**, checked where context is
   assembled, so an assistant cannot read past it.

`AGENTS.md` rule 4 already binds code to these: memory records carry
provenance, scope, consent and expiry.

## The encryption boundary

Cloud inference needs readable context. So memories an assistant may use
are **not** end-to-end encrypted from the server: they are encrypted at
rest, scoped by row-level security, and sent per turn only as the
minimum needed. Items marked `device_only` never leave the device unless
the member shares one in a specific turn. End-to-end encryption for whole
categories is possible later, at the cost of server-side features for
those items.

## Cloud inference

- **Server-side only.** Model calls stay in each product's AI gateway
  edge function (`mira-chat` in Wellness, `invest-ai` in Invest). The
  apps never hold a provider key and never call a model vendor
  (`AGENTS.md` rule 5).
- **Providers are data.** Each is an OpenAI-compatible row (`endpoint`,
  `model`, `api_key_env`, `enabled`, `kind`) in the product's provider
  chain tables. OpenRouter is the first cloud provider, staged and
  disabled. A cheaper aggregator is another row, promoted by changing
  routes.
- **Eligibility bar.** A provider is enabled only if every call can
  require that the upstream does not keep or train on prompts
  (OpenRouter: `provider.data_collection: "deny"`). No such guarantee, no
  row.
- **Rung order per route.** On-device first where the task fits
  (embeddings, ambient summaries, classification), then the cloud,
  consent-gated, for conversation and reasoning, with self-hosted models
  as the fallback and for moderation. Embedding and ambient routes never
  go to the cloud.
- **Consent names the provider.** Changing aggregator means updating the
  consent notice before the route flips.
- **Cost control:** a model tier per route, prompt budgets, per-member
  and global spend caps that fail to a clear "try later" state, and
  token and cost telemetry per route, never message bodies.
- **Evals gate every model or provider change.**

## On the device

The `ai` feature will carry embeddings and small local models on phones,
laptops and headsets, so the cloud is used only for conversation and
reasoning. Watches leave it out.

## Next steps

- **Action item 3:** specify the memory record and its sync rules as a
  schema and migration draft, mapping today's `invest_memories` and Mira
  memory rows onto it.
- **Action item 8:** ADR-0002, shared identity and cross-domain memory.

See [Roadmap](Roadmap.md).
