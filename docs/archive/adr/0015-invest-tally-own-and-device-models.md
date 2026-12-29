# ADR-0015: Tally on the device and on the holder's own model [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0047](../../adr/0047-ai-speech-autonomy.md), [ADR-0050](../../adr/0050-invest.md).
**Date:** 2026-11-21
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Invest: the core (`tally_local.rs`), both
bindings, the app (phone, tablet, laptop, web).
**Amends:** [ADR-0006](0006-who-pays.md), decision 6 (members' own cloud
keys), and AGENTS.md rule 5 (no provider keys in any client), for
Tally's words only. **Builds on:** [ADR-0005](0005-local-first.md)
(platform models in platform plugins, never in the core),
[ADR-0012](0012-wellness-own-model-own-storage.md) (Mira on the member's
own model), [ADR-0014](0014-wellness-own-voice.md) (a member's own key,
kept in their vault), [ADR-0013](0013-invest-steadying.md) (no model
writes a crisis reply).

## Current reading

ADR-0018 governs the shared device hand-off, runtime selection and hosted-AI off state; ADR-0030 governs approved public model sharing rather than per-app downloads. ADR-0034 governs proposal limits. Local replies do not receive server claim/figure checks; do not present prompt instructions as equivalent enforcement. Internal-tier calls remain governed by ADR-0036.

The dated text below retains original rationale and decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- Every Tally turn goes to Invest's server (`invest-ai`) and its
  provider chain. It is invite-only and costs Dutiva per turn.
- The founder asked (2026-11-21) that holders can bring their own
  models, and that Tally can run on the phone itself ("the server can be
  each phone"), for example Gemma on the device. Asked to choose, he
  picked:
  - the platform's own model first (Gemini Nano through Android's
    AICore, Apple Foundation Models), otherwise a downloaded Gemma;
  - a holder's own model on their computer or home network, or a cloud
    provider with their own key;
  - Tally answers and proposes; the server still checks and applies
    what she proposes;
  - a conversation with a local or own model stays on this device.

## Decision

1. **Where Tally thinks: `dutiva`, `device` or `own`.** The holder
   chooses in Tally's settings. `dutiva` (the default) is today's
   server. The choice is this device's own; it never syncs.
2. **`device`: the phone or the browser runs the model.**
   - The platform's model where the device has one: Gemini Nano through
     AICore on Android, Apple Foundation Models on iOS and macOS.
   - Otherwise Gemma, downloaded once on the holder's say (its size
     shown first, Wi-Fi suggested) and run by Google's on-device runtime
     (LiteRT), with WebGPU in the browser.
   - The engines are platform plugins in the app (ADR-0005), never in
     `dutiva-core`. The core builds the turn (rules, context, history)
     and files the reply; the app only runs the model between the two.
3. **`own`: the holder's own model**, any server that speaks the
   `OpenAI` chat API (`POST {base}/v1/chat/completions`):
   - on their own computer or network (Ollama, LM Studio, llama.cpp),
     `http` only at a private address (`private_endpoint`), with an
     optional token;
   - or a cloud provider at an `https` address (OpenRouter, `OpenAI`,
     Gemini's `OpenAI`-compatible endpoint, others) with **their own
     key**. The key is typed by the holder, kept in the vault's meta,
     never synced, never shown again, sent only in `Authorization` to
     that address. Changing the address forgets the key.
4. **Safety first, before any model.** The core checks the holder's
   words and the thread's recent turns with the crisis rule. A crisis
   turn never reaches a model (device, own or Dutiva's): the app shows
   the 9-8-8 card as today, and nothing is sent or kept.
5. **The conversation stays on this device.** A `device` or `own`
   thread lives in the vault (`tally_local_threads`,
   `tally_local_messages`), is never sent to Dutiva's server, and
   doesn't appear on the holder's other devices. The export carries it.
   Sign-out and erase wipe it with the rest of the vault.
6. **What a local Tally sees:** the portfolio as this device last
   synced it (holdings, weights, cash, the day's steadying), the
   Charter's summary, and only the memories the holder lets the
   assistant read. Live quotes, news and the web stay the server's
   tools: she says when she has none.
7. **She proposes; the server decides.** A local reply may end with
   proposals in Tally's action grammar (`add_watchlist`, `pin_memory`,
   the drafts). The core keeps them with the message; the holder sends
   one to the review inbox, where the server checks it as it checks its
   own and applies it only on the holder's OK. No verdict is written on
   the device (AGENTS.md rule 3).
8. **The words say whose model it is.** The settings screen says, in
   plain words, that a device or own model isn't checked by Dutiva's
   server, that a cloud provider with the holder's key receives what
   they type under that provider's terms, and that Tally is
   informational, not investment advice, on every model.

## Consequences

- AGENTS.md rule 5 gains a third exception: Tally on the holder's own
  model with their own key, or on the device, never on a crisis turn.
- **The web app's policy widens** for `/app`: `connect-src` allows
  `http://localhost`, loopback and any `https:` origin (a holder's own
  model or provider), as Wellness's does (ADR-0012).
- **Cost:** device and own turns cost Dutiva nothing and need no
  invitation to the cloud AI.
- **Not checked by the server:** a device or own model's reply skips
  `invest-ai`'s reply gates (claim and figure checks). The prompt
  carries the hard lines; the screen says so.
- **Sizes:** Gemma is a download of about 1 to 3 GB, kept in the app's
  private storage, removable from the settings screen.
- **Phases** ([the plan](../../plans/invest-tally-local.md)): the holder's
  own model first, then the device engines, then proposals to the inbox.

## Amendment (2026-11-22): Gemma in the browser on LiteRT-LM

The browser first ran Gemma through MediaPipe's LLM API, which Google
now lists as maintenance-only, pointing web projects to LiteRT-LM's.
Wellness's Mira runs Gemma 4 in the browser on LiteRT-LM
([ADR-0016](0016-wellness-mind-on-the-phone.md), 2026-11-22). The
founder asked (2026-11-22) that Invest use the same runtime:

- **One worker for both products.** `packages/dutiva_device_ai/web/
  gemma_worker.js`, installed as each app's `web/mind/worker.js` with
  LiteRT-LM for the web by `tool/fetch_web_gemma.sh` (which replaces
  `tool/fetch_web_genai.sh`). It downloads, checks and runs the model,
  and holds no rule. Each product's site keeps its own copy of the model
  (separate origins, ADR-0002).
- **The same file as Wellness's,** pinned: Gemma 4 E2B's web build
  (`gemma-4-E2B-it-web.litertlm`, 2.0 GB) at the repository's commit
  `2e12bfd8`, checked by SHA-256. `GemmaModel` names that commit for the
  phone's file too. Before, it was the `-gpu` file (2.3 GB) from the
  repository's latest, unchecked.
- **The model's own chat format.** LiteRT-LM applies Gemma 4's
  template. `gemmaPrompt`, which wrote it by hand and used Gemma 3's
  turn markers, is gone; `askGemma` hands the worker the system words
  and the holder's turn.
- **Off the page's thread.** The model runs in the worker, and the page
  only relays.
- **A holder who downloaded the first build's file** downloads Gemma
  again: the old file (Cache Storage `dutiva-gemma`) is dropped when
  Gemma is downloaded or removed.
