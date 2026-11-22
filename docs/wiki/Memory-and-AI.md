# Memory and AI

Back to [Home](Home.md).

> **Status: the device side is built; the server side is drafted.**
> The memory record is specified in
> [the memory record spec](../specs/memory-record.md).
> - **Built:** the device's store and rules, in `dutiva-core`
>   ([Core](Core.md#memory), [Sync](Sync.md#memories)), with both binding
>   surfaces.
> - **Not applied:** the Supabase schemas for Invest and Wellness, still
>   drafts.
> - **Screens:** the Invest app's Memories screen
>   ([Invest app](Invest-App.md#memories)) works on the device and the
>   preview book. Its sync is unverified until the Invest schema is
>   applied.
>
> The `ai` feature (on-device inference) is still empty. Cloud inference
> below summarizes [ADR-0001](../adr/0001-native-platform.md), section 5.

## Why memory is at the center

The apps are how people get at a long-lived record of what matters to
them: their goals, preferences and patterns, kept by them and used on
their behalf. Memory is the product. The Wellness companion (Mira) and
the Invest companion (Tally) both draw on it.

## What exists today

Both products already follow "the model proposes, the member confirms":

- **Invest** keeps `invest_memories`: kind, an optional symbol, the
  text, and whether the holder or Tally wrote it. Its 15 newest
  memories ride every chat turn.
- **Wellness** keeps `portal_mira_memories`, with a soft "forget", plus
  up to 40 memories in the browser alone. Its 40 newest unforgotten
  memories go into Mira's context.

Neither has review dates, expiry or a consent column on the memory, and
Wellness's forget keeps the text on the server.

## The memory record

The spec's record, in one table per product (`invest_memory_items`,
`portal_memory_items`) and the same shape on the device:

| Field | Meaning |
|---|---|
| `id` | Made by the client, so a memory can be created offline |
| `domain` | Which vault: `invest` or `wellness` |
| `kind` | fact, preference, goal, plan, philosophy, pattern, event |
| `subject_kind`, `subject_ref` | What it is about, when it is about one thing (a symbol, a goal) |
| `text` | The memory; null only on a tombstone |
| `source` | Who wrote it: `member_entered`, `model_proposed`, `imported` |
| `provenance` | The rows or turns it came from |
| `scope` | `device_only` or `synced`: where it lives |
| `assistant_consent_at` | Whether, and since when, the assistant may read it |
| `confirmed_at` | Null while it is a draft |
| `review_at`, `expires_at` | When to ask again; when it lapses |
| `updated_at`, `deleted_at` | The server's clock; the tombstone mark |
| `embedding` | On the device only, never synced |

The spec refines the ADR in three ways:

- **`source` names only the author;** `confirmed_at` says whether the
  member confirmed it.
- **`scope` says only where a memory lives;** consent is its own column.
- **A delete erases the content at once** and keeps a content-free
  tombstone, so the deletion reaches every device.

It also sets out:

- eleven invariants, which the server enforces with constraints,
  triggers and column grants;
- last-writer-wins per field by the server's clock, where a delete beats
  an edit and a consent withdrawal is never undone by a stale write;
- the exact mapping of today's rows, kept under the same ids.

## The rules

1. **The model proposes, the member confirms.** A model-proposed memory
   stays a draft until the member confirms it.
2. **Vaults are per domain.** Nothing crosses from Wellness to Invest or
   back on its own. [ADR-0002](../adr/0002-identity-and-cross-domain-memory.md)
   (accepted) keeps one account per product with no server-side link.
   It lets a memory cross only as a copy the member carries through the
   system share sheet: one item, shown in full, and kept by the member
   in the other app. The copy arrives with no back-link and no assistant
   consent, and once kept it looks like any memory the member kept (no
   origin line). Only a confirmed memory can be sent, never a draft.
   Dutiva Web (the HR product) never receives one.
3. **Visible, editable, deletable.** The member can list every memory,
   see where it came from, correct it and delete it. Delete means gone
   on every device and on the server: tombstoned, then purged.
4. **Relevance is earned.** Items carry review dates; stale items drop
   out of retrieval before they are deleted. Plans and goals are asked
   about 90 days after confirmation; other kinds when the member sets a
   date.
5. **Typed memories are readable by default.** The form shows the switch,
   so the member can keep one from the assistant before saving.
6. **Wellness never files a pattern.** Mira points at patterns in
   conversation; she does not store one as a fact about the member.
7. **Consent stays a column on the row**, checked where context is
   assembled, so an assistant cannot read past it.

The spec's six questions are answered (2026-11-10,
[section 9](../specs/memory-record.md#9-answered-questions)): browser-only
Wellness memories are offered one by one at cutover, typed memories
default to readable, review dates go by kind, `philosophy` stays and
Wellness keeps patterns out, drafts are server rows, and the tables keep
product prefixes.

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

**One pattern for every assistant**
([ADR-0018](../adr/0018-one-ai-pattern.md), accepted 2026-11-22, not
built). Every assistant offers the same three choices, `dutiva`,
`device` and `own`, and in each:

- the core builds the turn and files the reply;
- the crisis rule runs before any model;
- `device` and `own` conversations stay in the vault.

One package, `dutiva_device_ai`, is to serve every on-device engine
behind one local `OpenAI`-style address, absorbing `dutiva_mind`. Today
the two products still differ, as this section describes.

The `ai` feature will carry embeddings and small local models on phones,
laptops and headsets, so the cloud is used only for conversation and
reasoning. Watches leave it out.

**Mira's mind on the phone** (ADR-0016, Android, 2026-11-21) doesn't wait
for it: `packages/dutiva_mind` downloads Gemma 4 E2B (2.6 GB, a pinned
`litert-community` revision, SHA-256 checked, Wi-Fi first through
Android's DownloadManager), runs it with LiteRT-LM 0.19.1 (GPU, else
CPU), and answers the core's local-model calls (`GET /v1/models`,
`POST /v1/chat/completions`, streamed) on `127.0.0.1` behind a token the
app hands the core once (`usePhoneMind`). The core treats it as any model
of the member's own (ADR-0012): its prompt, its crisis rule (a crisis
turn never reaches the model), the last turns, the memories Mira may
read, the conversations in the vault. At launch the server listens again
and the core's address follows its port (`startPhoneMind`); the model
loads on Mira's first turn and is freed after five idle minutes or when
the OS asks for memory. Offered on phones with 6 GB of memory and room
for it ("Mira & your data" → "On this phone", `phone_mind_setup.dart`);
Remove sends Mira back to the cloud and keeps her conversations. Not yet
run on a phone.

**In the browser** (ADR-0016's amendment, 2026-11-22) the same model's
web build (2.0 GB) runs in a worker on WebGPU (`web/mind/worker.js`,
LiteRT-LM for the web, `tool/fetch_web_gemma.sh`; the worker is shared
with Invest's Tally, `packages/dutiva_device_ai/web/gemma_worker.js`), downloaded into the
site's private storage and hashed there. The core asks it at the phone's
address, `http://127.0.0.1:47321`. Nothing listens there in a browser:
the app's service worker answers the core's request by asking the page
(`web/mind/page.js`), which asks the model's worker, so the call never
reaches the network. `dutiva_mind`'s `WebMind` backs `PhoneMind` in a
browser, and the same screen offers it in its web words
(`WellnessPhoneMind.…Web`, "On this device"). Replies arrive whole. On the
founder's laptop the first turn took 28 s, including loading the model;
after that a short turn takes 1.2 s.

## Next steps

- **Apply Invest's Postgres draft** after a scratch run (spec section
  10). Wellness's is live (migration `20261120000000_portal_memory_items`
  in the Wellness repo, 2026-11-20). The core's Supabase calls for
  Invest's memories are untested until then.
- **The share and receive flows of ADR-0002,** once a second native
  app exists, and memory screens in the Wear client.
- **ADR-0002's share action and receive screen,** once both native apps
  exist.

See [Roadmap](Roadmap.md).
