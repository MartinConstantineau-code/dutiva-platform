# Memory and AI

## Overview

A memory is information a person chooses to keep. Saving it, synchronizing it and allowing an assistant to read it are different choices. In the implemented Wellness and Invest memory rules, a draft is not readable; an imported copy starts without permission; a typed memory can have its permission switch on when saved. You can turn that switch off. A memory kept only on this device is excluded from automatic assistant retrieval, though you can deliberately include its words in a conversation.

Removing access locally is not proof that a disconnected server has received the change. A refused or pending withdrawal stays protected on the device while the remote outcome is resolved. [Consent and reconciliation](#versioned-consent-and-reconciliation) explains this distinction. An assistant cannot un-send information that was already transmitted.

AI can run on a device or use a configured service, depending on the product and permissions. An encrypted database on your device does not mean every server-readable memory is end-to-end encrypted. See [the encryption boundary](#the-encryption-boundary), [cloud inference](#cloud-inference) and [speech](Voice.md). Public model downloads can be shared without sharing conversations or accounts, but this can reveal that another app downloaded a model; [the model store](#on-the-device) explains its switch and limits.

Permission to read information is not permission to take action: see [assistant autonomy](Core-Assistant-Autonomy.md). Implementation and rollout verification differ; the status below is specific to the recorded environment.

[Understanding Dutiva](../README.md) · [Detailed reference index](Home.md)

## More technical details

## Contents

- [Overview](#overview)
- [More technical details](#more-technical-details)
- [Why memory is at the center](#why-memory-is-at-the-center)
- [What exists today](#what-exists-today)
- [The memory record](#the-memory-record)
- [The rules](#the-rules)
- [Versioned consent and reconciliation](#versioned-consent-and-reconciliation)
- [The encryption boundary](#the-encryption-boundary)
- [Cloud inference](#cloud-inference)
- [On the device](#on-the-device)
- [Next steps](#next-steps)

Back to [Home](Home.md).

> **Status: the device side and both backend schemas are built; rollout
> verification is mixed.** The memory record is specified in
> [the memory record spec](../specs/memory-record.md).
> - **Built:** the device's store and rules, in `dutiva-core`
>   ([Core](Core.md#memory), [Sync](Sync-Wellness.md#memories)), with both binding
>   surfaces.
> - **Wellness:** `portal_memory_items` is live since 2026-11-20;
>   `mira-chat` reads `portal_memory_context`; the housekeeping and
>   device-token migrations were applied 2026-11-28. A real member turn
>   through the native app has not been watched end to end.
> - **Invest:** `0030_invest_memory_vault` implements
>   `invest_memory_items`, `0034_memory_housekeeping_cron` schedules its
>   sweep, and `invest-ai` reads the vault in `backends/invest`.
>   Live deployment and native sync remain unverified from this repo.
> - **Screens:** the Invest app's Memories screen
>   ([Invest app](Invest-App-Screens.md#memories)) works on the device and the
>   preview book; its live sync is unverified.
>
> The `ai` feature now carries device-only neural memory embeddings and
> similarity-ranked retrieval through Blink (`blink-multilingual-64m-int8-v1`),
> distributed as pinned shared-store files. Before a person downloads those
> files, retrieval keeps the documented newest-first fallback; small local
> conversation/ambient models remain open. Cloud inference below summarizes
> [ADR-0047](../adr/0047-ai-speech-autonomy.md) and
> [ADR-0045](../adr/0045-local-first-storage-backend.md).

## Why memory is at the center

The apps are how people get at a long-lived record of what matters to
them: their goals, preferences and patterns, kept by them and used on
their behalf. Memory is the product. The Wellness companion (Mira) and
the Invest companion (Tally) both draw on it.

## What exists today

Both products now have the vault shape beside their legacy memory tables:

- **Invest:** `backends/invest` carries `invest_memory_items`
  (migration `0030_invest_memory_vault`), with legacy `invest_memories`
  mirrored during cutover and `invest_memory_housekeeping` scheduled by
  migration `0034`. `invest-ai` reads confirmed, consented, unexpired
  vault rows for Tally's context. Live deployment and the native sync
  path still need verification.
- **Wellness:** `portal_memory_items` is live, mirrored from
  `portal_mira_memories` during cutover, and `mira-chat` reads
  `portal_memory_context`. The housekeeping cron and native device-token
  table were applied 2026-11-28. A real native member turn has not been
  watched end to end.

The vault record carries review dates, expiry, explicit assistant consent
and content-free tombstones. The pre-vault tables did not; they remain
only as legacy/write-through cutover compatibility.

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
   back on its own. [ADR-0046](../adr/0046-identity-privacy-security.md)
   (accepted) keeps Wellness and Invest accounts separate with no server-side link. The HR/Carrières exception does not apply to these vaults.
   It lets a memory cross only as a copy the member carries through the
   system share sheet: one item, shown in full, and kept by the member
   in the other app. The copy arrives with no back-link and no assistant
   consent, and once kept it looks like any memory the member kept (no
   origin line). Only a confirmed memory can be sent, never a draft.
   Dutiva Web (the HR product) never receives one.
3. **Visible, editable, deletable.** The member can list every memory,
   see where it came from, correct it and delete it. Deletion removes local content and queues the synchronized deletion where necessary. Other devices and the server converge after successful synchronization; a pending or refused deletion is not proof of remote erasure. See [reconciliation](#versioned-consent-and-reconciliation).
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

## Versioned consent and reconciliation

The vault protocol is versioned end to end. Each product has its own
account consent epoch; every memory has a monotonic consent revision and
change sequence; every client operation has a durable UUID before its
first send. Creation carries the observed epoch and explicit consent
intent; confirmation and positive grants carry the observed epoch and row
revision; withdrawal, deletion and account-wide revocation reduce access
without needing positive authorization. The server's receipt is atomic
and replay-safe, and the device applies it in the same transaction as the
outbox acknowledgement.

Legacy positive operations are never refreshed silently. Store migration
42 holds a pending legacy create, confirmation or positive grant; the
apps show the row as needing review in English and French. A content-only
patch is held only until its server row is known, then resumes because it
cannot change authorization. "Review and sync again" is a new explicit
member choice that mints new versioned content or confirmation operations
with assistant access off; restoring access remains the separate positive
consent act. A refused withdrawal or deletion stays locally suppressed
until the member retries it or the server outcome is reconciled; local
suppression is never reported as proof that remote withdrawal or deletion
succeeded. Ordinary content patches still use the
column-limited row PATCH during cutover and therefore have no server
receipt; they cannot change confirmation or consent.

## The encryption boundary

Cloud inference needs readable context. So memories an assistant may use
are **not** end-to-end encrypted from the server: they are encrypted at
rest, scoped by row-level security, and sent per turn only as the
minimum needed. Items marked `device_only` never leave the device unless
the member shares one in a specific turn. End-to-end encryption for whole
categories is possible later, at the cost of server-side features for
those items.

## Cloud inference

- **Dutiva providers stay server-side.** Dutiva's model calls stay in
  each product's AI gateway edge function (`mira-chat` in Wellness,
  `invest-ai` in Invest). The apps never hold a Dutiva provider key.
  Later ADRs add a narrow member-owned exception — the person's own
  model, voice or provider with their own key under the rules in
  `AGENTS.md` rule 5 — described below; it does not put Dutiva provider
  keys in a client.
- **Member-controlled envelopes are bounded before parsing.** In
  Wellness, `mira-chat` reads at most 16 MiB of JSON before authorization
  or turn work, using the declared numeric length when present and a
  streaming counter otherwise; it still leaves room for three member
  images just under their existing 4,000,000-character data-URL cap plus
  bounded text, context and routing fields. In Invest, `invest-ai` reads
  at most 8 MiB, leaving room for one attachment at its existing
  6,000,000-character base64 cap plus bounded text and routing fields.
  These are edge-memory transport ceilings, not message-length policies.
  Oversize input is 413 `request_too_large`; malformed or non-object JSON
  stays on the endpoint's ordinary validation path.
- **Providers are data.** Each is an OpenAI-compatible row (`endpoint`,
  `model`, `api_key_env`, `enabled`, `kind`) in the product's provider
  chain tables. OpenRouter is the first cloud provider, staged and
  disabled. A cheaper aggregator is another row, promoted by changing
  routes. Wellness, Invest, Press, Ops, Sentinel and HR refuse an
  invalid OpenAI-compatible endpoint before use — and Wellness/Invest
  also refuse one during provider resolution: HTTPS outside
  loopback-only validation, with no userinfo, query, fragment or
  surrounding whitespace. Wellness/Invest Bedrock rows are the
  deliberate exception because their `endpoint` is an AWS region, not a
  URL.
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
  consent notice before the route flips. Wellness and Invest also enforce
  the boundary in the database, not only in the edge function: an enabled
  external cloud or Bedrock route must be member-facing and
  `requires_consent`, ambient/mixed embedding routes are ineligible for
  external providers, and Canadian residency is not treated as consent.
  The unresolved founder/legal decision is the exact provider-specific
  disclosure and consent copy before any activation, including whether a
  distinct Canadian-processor consent exception is ever permissible; until
  that is decided and written, the technical rule stays conservative.
  Ops, Press and Sentinel also fail closed in the database while that
  decision is unresolved: only providers explicitly classified `local` or
  `self_hosted` may back an active Dutiva-managed route, and `custom` is
  treated as external because those schemas already offer the explicit
  `self_hosted` classification. HR does not yet have that unambiguous
  provider-boundary schema: its `local`/`custom` rows are documented as
  tenant-controlled OpenAI-compatible endpoints, so the exact first-party
  versus external-processor boundary there remains the founder/legal
  decision above. No hosted provider is activated by this rule.
- **Cost control:** a model tier per route, prompt budgets, per-member
  and global spend caps that fail to a clear "try later" state, and
  token and cost telemetry per route, never message bodies. The Wellness
  and Invest backend trees under `backends/` now implement the price/cost
  telemetry and ceiling machinery; active budget values, alerts and provider enablement
  remain rollout configuration and verification.
- **Evals gate every model or provider change.**

## On the device

**One pattern for every assistant**
([ADR-0047](../adr/0047-ai-speech-autonomy.md); this shared implementation
was built starting 2026-11-22). Wellness's Mira and Invest's Tally work the same way, and a
new product's assistant does too.

- **Three places to think,** the same names everywhere, this device's
  choice and never synced (`assistant_brain`, meta `assistant_brain`):
  - `dutiva`, the product's server-side gateway: the default while
    Dutiva's cloud AI is on, and off since 2026-11-28, when `device` is
    the default ([ADR-0047](../adr/0047-ai-speech-autonomy.md);
    one rule for every assistant in `brain.rs`);
  - `device`, a model on this phone, computer or browser;
  - `own`, the person's own model: at a private address over `http`
    (an optional token), or a cloud provider at an `https` address with
    their own key, for every assistant (Mira included, under ADR-0047). The key is typed by the person, kept in the vault's meta
    (`own_model_key`), never synced or shown again, sent only to that
    address, and forgotten when the address changes. In a browser the
    request does not use redirect-following synchronous XHR: the bridge
    starts a nested Fetch worker before the core worker can block, and the
    core sends only the exact validated endpoint, explicit method and
    headers through it with `redirect: error`, `credentials: omit`,
    `cache: no-store`, `referrerPolicy: no-referrer`, bounded bodies,
    a request identity and a timeout. A redirect is a transport failure,
    as it is natively, never a request to the redirect target.
- **One module in the core** (`assistant.rs`) owns all of it: the
  choice, the own model, building a turn, the conversations kept on the
  device (`assistant_threads`, `assistant_messages`, migration 22, which
  moved Mira's and Tally's older tables in and turned Wellness's stored
  `local` into `own`, or into `device` where it was the phone's old model
  server), and proposals. Each product supplies only its own parts (a
  `Persona`): its rules and context, its fixed safety reply (Mira's, the
  server's own words; Tally has none, the 9-8-8 card answers) and its
  proposal grammar (Tally's `REMEMBER:` / `WATCH:`; Mira's has none yet).
- **Safety before any model.** Building a turn runs the crisis rule over
  the person's words and the thread's window (their words, and any fixed
  reply already given) first. A crisis turn reaches no model: the fixed
  reply is filed and shown with the card, or nothing is kept.
- **Building and filing, one path.** `assistant_turn` files the person's
  words and returns the lines (rules and context, the last turns, the
  words); then either the core calls the `own` model at its address
  (`call_own`, streamed off the browser: Mira's `mira_send`, Tally's
  `assistant_own_send`), or the app hands a `device` turn to the engine; `assistant_answer` files the whole reply (a reasoning
  model's working dropped, proposals lifted out, each open until the
  person keeps or dismisses it); `assistant_take_back` returns the words
  when a model can't answer. Mira's greeting and Sunday letter are one-off
  asks (`assistant_ask`, `assistant_asked`).
- **Kept on this device.** `device` and `own` conversations live in the
  vault only: the export carries them, sign-out and erase wipe them.

**No server on the device.** A `device` turn is a hand-off: the app gives
the core's lines to `packages/dutiva_device_ai`, which runs the engine
and **streams** its words back (an event channel on Android and iOS, the
worker's messages in the browser); the screen shows them as they come;
the core files the whole reply at the end. Stopping keeps what had
arrived. Wellness's `dutiva_mind` (a model server on `127.0.0.1`) and the
browser's service-worker relay are gone.

**The engines** (`dutiva_device_ai`), the platform's model first:

- Gemini Nano through ML Kit's Prompt API on Android
  (`generateContentStream`), Apple's on-device model on iOS 26
  (`streamResponse`), Chrome's built-in model in a desktop browser
  (`promptStreaming`);
- otherwise **Gemma 4 E2B** on LiteRT-LM, on Android and in the browser
  only: one file pinned by revision and SHA-256 (ADR-0047), downloaded on
  the person's say with its size shown first (2.6 GB on a phone through
  Android's DownloadManager, Wi-Fi first; 2.0 GB in a browser, into the
  site's private storage, `web/gemma_worker.js` as each app's
  `mind/worker.js`), checked before use, freed after five idle minutes or
  when the OS asks for memory, removable. A file an earlier Invest build
  downloaded unchecked is adopted and checked; Wellness's earlier
  download is kept where it was.
- **No Gemma on iOS:** an iPhone without Apple's model offers no `device`
  choice, and the package adds no iOS dependency.

**The shared model store** ([ADR-0047](../adr/0047-ai-speech-autonomy.md)):
eligible pinned public model files may be reused by participating Dutiva apps, in
`dutiva_device_ai` (`lib/src/model_store.dart` holds the rules every
platform's side follows). Content-addressed — a file lives under its
SHA-256 with a `manifest.json` (the model's name, revision, size, and the
product ids of the installed apps that list it) beside it; only a file
whose hash is on the app's pinned list may enter (`ModelPin`, Gemma's two
builds pinned by revision and SHA-256 as before). Nothing personal can
land there. An app reads a shared file only after checking its hash — or
trusting a `<sha256>.mark` marker that is valid only while the file's
size and modification time are unchanged since this app verified it — and
a file that fails is ignored: the app downloads its own copy on the
person's say, as before. Sharing is on by default with an off switch on
"Where [assistant] thinks"; off means the app neither offers its files
nor reads others'. A file goes only when no installed app lists it (the
screen's "Still used by …" line comes from the manifest), or when the
person removes it. Play asset packs (June's voice on Android) stay
outside it — Google Play installs them per app.

On **Android** the same rules run on Binder calls (`ModelStore.kt`,
`ModelProvider.kt`, `GemmaFile.kt`). A holder's files live in its own
`files/models/` — no shared volume exists — and each app registers a
read-only `ContentProvider` (`<applicationId>.models`) behind one
`signature`-level permission, `ca.dutiva.models.SHARED`, that every
Dutiva app declares and carries: only an app signed with the platform
key ever reaches a peer. A consumer finds a peer's file through
`call("stat")`, opens it through `content://<pkg>.models/file/<sha256>`,
hashes the descriptor once and keeps it open — the engine reads
`/proc/self/fd/N` — and on later launches trusts its own marker while
the holder's size and mtime stand. `call("use")`/`call("unuse")` keep
the holder's manifest of which installed packages list the file; an
entry whose app was uninstalled is pruned on the next read. When a peer
refuses, is missing, or mismatches, the app downloads its own copy on
the person's say. Files an earlier build left (`files/models/<name>`,
`mind/<name>`) are adopted into the store through the same SHA-256
check.

On **the web** the store is one origin, `models.dutiva.ca`
(`deploy/models/`, staged under `/_models` by `tool/deploy_web.sh` and
routed by `deploy/vercel.dart`): a static site that keeps the files in
its own OPFS (`models/<sha256>` + `manifest.json`) and answers only
`*.dutiva.ca` pages, which may frame it (`frame-ancestors`). The frame's
responses carry `Cross-Origin-Resource-Policy: same-site` and their own
`Cross-Origin-Embedder-Policy: require-corp`; CORP alone does not make a
cross-origin frame embeddable inside an isolated app page. Each app page's
own policy also names the store in `frame-src`; deployment generation and
the live smoke refuse a policy that omits it. `device_ai.js` opens the
hidden frame at its clean `/frame` address in deployment; asking the
deployed host for `/frame.html` instead pays the host's clean-URL redirect,
which does not carry the frame isolation headers. A laptop's static test
server still uses the file address. The frame hands each worker a
`MessagePort`; the worker asks `want`, `send`
(the file as a transferable stream, from a byte offset so a partial
copy resumes), `give` (its own verified bytes out), `use`, `unuse` and
`apps`. The store hashes every `give` itself before keeping it, and the
app hashes again before loading — a miss or a failed check is the usual
download, silent to the person. The Gemma worker checks the store
before fetching and offers its file after its check; the ear's worker
does the same around transformers.js's cache for its four pinned ONNX
files. The person's switch lives in the app origin's own storage and
gates both directions.

On **Linux, Windows and macOS desktop builds** the store is the
per-user folder (`IoModelStore` at `$XDG_DATA_HOME/dutiva/models`,
`%LOCALAPPDATA%\Dutiva\models`, `~/Library/Application
Support/Dutiva/models`; the running app's product id comes from its
`dutiva_<app>` executable name). The same manifest and hash rules hold;
the sharing flag is a `.share-<app>` dotfile there. No desktop model
download exists yet — the store is what a desktop model's download will
check first.

**One screen:** "Where [assistant] thinks" (`WhereItThinks` in
`dutiva_device_ai`), each product's words (`ThinksWords`: Invest's `S`,
Wellness's `WellnessThinks` and `WellnessMind`). Under `device`: get the
platform's model, or download or remove Gemma, its size first. Under
`own`: "Find it for me" tries the usual local addresses
(`own_model_suggestions`), and the address, key and model fold under
"Advanced"; plain words say that a cloud provider receives what the
person types, under its terms. The shared store surfaces there too: a
"Share downloaded models with my other Dutiva apps" switch (on by
default), a Gemma that a peer also lists shown once — "{name} ({size}),
also used by …" — and removal answering "Still used by …; it stays
until you remove it there" when the manifest says so.

Not yet run on a real phone or iPhone: the Android and iOS engines and
their streaming are unverified on hardware. On the founder's laptop, in
the browser, Gemma's first turn took 28 s including loading the model,
then 1.2 s for a short turn (before streaming).

The `ai` feature carries memory embeddings and similarity retrieval on the
device. Blink is a trained static neural embedding model — a multilingual token
embedding table with mean pooling, not a transformer — loaded inside
`dutiva-core` through `model2vec-rs`. Its 64 MB int8 weight table and 11.6 MB
tokenizer are pinned by revision and SHA-256 in the shared model store
(ADR-0047); the 86-byte config is pinned in the package. Android, desktop
and browser builds download the files only after the person presses Download Blink on
"Where [assistant] thinks", check both hashes, share one copy with the person's
other Dutiva apps when sharing is on, and install the bytes in the core. iOS
does not expose the download yet, and watch-sized builds can still leave `ai`
out. Until Blink is installed, retrieval falls back to newest-first; no lexical
embedder remains. Once installed, vectors are recomputed under
`blink-multilingual-64m-int8-v1`. The vector and its model version stay in the
encrypted vault, are invalidated when text changes, and are never written to a
server sync payload. Mira and Tally rank the memories they may read by
similarity to the current turn; newest-first remains the tie-break. Small local
models for ambient or conversation work remain future work.

## Next steps

- **Verify and finish Invest's rollout:** confirm migrations
  `0030`–`0034` and the current `invest-bot`/`invest-ai` functions are
  applied/deployed, then run a signed-in native memory sync.
- **Watch Wellness end to end:** a memory kept in the native app reaching
  Mira's context in a real member turn, plus the scheduled housekeeping
  result.
- **Finish Blink's platform reach:** wire the same pinned download through
  the iOS/macOS App Group, then measure startup,
  memory and retrieval quality on physical hardware. Small local models for
  ambient work remain absent.
- **The share and receive flows of ADR-0046,** once a second native
  app exists, and memory screens in the Wear client.

See [Roadmap](Roadmap.md).
