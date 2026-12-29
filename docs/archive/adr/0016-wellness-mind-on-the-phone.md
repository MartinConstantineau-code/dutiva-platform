# ADR-0016: Mira's mind on the member's phone [superseded]

**Status:** superseded — retained for history.
**Superseded:** 2026-12-29; active successor(s): [ADR-0047](../../adr/0047-ai-speech-autonomy.md), [ADR-0049](../../adr/0049-wellness.md).
**Original status:** see the pre-migration revision; decision substance below is retained as history.
**Date:** 2026-11-21
**Deciders:** Martin Constantineau (founder)
**Applies to:** Wellness's downloadable device models, including Android and browser support; shared execution is governed by ADR-0018.
**Builds on:** [ADR-0012](0012-wellness-own-model-own-storage.md) (Mira on
the member's own model; its prompt, crisis rule and history),
[ADR-0011](0011-wellness-open-signup-ai-invite.md), decision 4 (a
member's own local model, never on a crisis turn), AGENTS.md rule 5 (the
one exception: a member's own local model on their device, no key).

## Current reading

The final amendment and ADR-0018 replace the localhost model server and browser relay with the shared plugin hand-off. ADR-0030 supersedes per-app public model copies. Keep pinned integrity checks, explicit downloads, removal and lifecycle management. The recorded benchmarks are evidence, not hardware-wide guarantees.

The dated text below retains original rationale and decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- Mira's cloud AI goes through Wellness's server and its provider chain
  (OpenRouter today), invite-only (ADR-0011). A member may already point
  Mira at a model of their own on their computer or home network
  (ADR-0012): the core talks to it through the `OpenAI` chat API at a
  private address, keeps the conversations in the vault, and never lets
  a crisis turn reach it.
- The founder asked that members can download a model to their phone,
  Gemma 4 for example.
- Gemma 4's phone sizes (researched 2026-11-21): E2B (2.58 GB) and E4B
  (3.65 GB) as `.litertlm` files for Google's LiteRT-LM runtime,
  Apache-2.0, in `litert-community` repositories on Hugging Face, not
  gated. Google's figures on a Galaxy S26 Ultra: E2B decodes about 52
  tokens/s on the GPU (about 0.7 GB of memory), 47 on the CPU (about
  1.7 GB); E4B 22 and 18. On supported phones Android's AICore also
  offers Gemma 4 as Gemini Nano.
- Google Play's packs hold at most 1.5 GB each, so E2B can't come through
  Play the way June's voice does (ADR-0004) without splitting the file.

## Decision

1. **One model, Gemma 4 E2B**, the instruction-tuned
   `gemma-4-E2B-it.litertlm` from `litert-community/gemma-4-E2B-it-litert-lm`
   at a pinned revision (`2e12bfd8`), 2,588,147,712 bytes, SHA-256
   `181938105e0eefd105961417e8da75903eacda102c4fce9ce90f50b97139a63c`. E4B
   and AICore are later choices, each its own amendment.
2. **Downloaded from that pinned address, checked, then used.** Android's
   DownloadManager fetches it (it resumes and survives the app closing),
   on Wi-Fi only unless the member allows mobile data. The finished file
   is checked against the SHA-256 above before anything loads it; a file
   that fails is deleted. The request carries nothing about the member.
   This is the one download from a third-party host in the product, and
   it is the member's choice.
3. **Offered only where the phone can run it:** at least 6 GB of memory,
   a 64-bit ABI, and about 3.1 GB free. Elsewhere the card says why.
4. **The core doesn't change.** `dutiva_mind` runs the model with
   LiteRT-LM (the GPU where the phone has one, else the CPU) behind a
   small server on `127.0.0.1` that answers ADR-0012's two calls
   (`GET /v1/models`, `POST /v1/chat/completions`, streamed or whole).
   Every request needs a random token the app gives the core once (other
   apps on the phone can reach localhost; they can't guess it). The core
   keeps it as the member's own model (`set_local_model`), so its prompt,
   its crisis rule (a crisis turn never reaches the model), the history,
   what memories Mira may read, and the vault-only conversations all
   apply unchanged.
5. **The phone's memory comes first.** The model loads on Mira's first
   turn (up to about 10 s), is freed after five minutes without one, and
   at once when the OS asks for memory back.
6. **Remove** deletes the file; if Mira thought there, she goes back to
   Dutiva's cloud and the conversations stay.
7. **Words:** bilingual `Msg`s (`WellnessPhoneMind`), the source and the
   size said before the download, the crisis reply said plainly.

## Consequences

- A member with a capable phone can talk with Mira with nothing leaving
  the phone, invite or not (the cloud AI is invite-only, ADR-0011).
- The app grows by LiteRT-LM's native libraries; the model itself is
  never in the app's download.
- Not yet seen on a phone: LiteRT-LM's Kotlin API was written to its
  published documentation (0.19.1), including that each streamed
  `Message` is a piece of the reply. The first run on a phone settles it.
- **Invest's [ADR-0015](0015-invest-tally-own-and-device-models.md)** plans a
  `device` brain inside the core for Tally (the platform's model, else a
  downloaded Gemma, through LiteRT), not built yet. This one needs no
  core change, because the phone's runtime speaks ADR-0012's API on
  localhost. Once the core's `device` seam has engines, Wellness's phone
  model can move onto it, so both products share one.
- Open: E4B on phones with 12 GB or more; AICore (Gemini Nano) where the
  phone has it; iOS; running both June (about 1 GB) and Gemma 4 at once on
  a 6 GB phone during a voice call.

## Amendment (2026-11-22): Mira's mind in the browser

The founder asked (2026-11-22) that the web app have it too (ADR-0008,
full parity). It runs the same way, with the core unchanged:

- **The model:** litert-community's web build of Gemma 4 E2B
  (`gemma-4-E2B-it-web.litertlm`, the same pinned revision, 2,008,432,640
  bytes, SHA-256 `3a08e8d9…a35af35b5`), run by Google's LiteRT-LM for the
  web (`@litert-lm/core` 0.19.0) on WebGPU, in a worker
  (`packages/dutiva_device_ai/web/gemma_worker.js`, installed as
  `web/mind/worker.js`; since the same day Invest's Tally runs in it
  too, [ADR-0015](0015-invest-tally-own-and-device-models.md)). The
  runtime is the app's own file (`tool/fetch_web_gemma.sh`), never a
  CDN.
- **The download:** into the site's private storage (the origin's
  private file system), resumed where it stopped (an HTTP range) while
  the app is open, then hashed in the worker before it counts. The
  member is asked to keep the page open. A browser can't tell Wi-Fi from
  mobile data, so the screen has no Wi-Fi switch.
- **The address is the phone's.** The core asks the member's own model at
  `http://127.0.0.1:47321`, as on a phone. In a browser nothing listens
  there: the app's service worker answers the core's request (a request
  from the core's own worker, which it controls) by asking the page,
  which asks the model's worker. The call never reaches the network, and
  only this site's pages reach it, so there's no token. The core's
  prompt, crisis rule, history and vault-only conversations apply as on
  a phone. In the browser, replies arrive whole: the browser's core reads
  a response whole (ADR-0012).
- **Offered where it can run:** WebGPU, 8 GB of memory where the browser
  says, and room for the file. Elsewhere the card says why, and that
  includes a browser without WebGPU.
- **Words:** `WellnessPhoneMind`'s `…Web` entries ("on this device", "in
  your browser").
- **Measured** in Chrome on the founder's laptop (2026-11-22): the model
  loads and answers the first turn in 28 s; after that, a short turn
  takes 1.2 s, in English or French.
- **Seen live** (2026-11-22, wellness.dutiva.ca): a synchronous request
  from a worker to `http://127.0.0.1:47321/v1/models` got the service
  worker's own answer, with no network request and no permission prompt.
  Not yet seen: a turn with the model downloaded on the live site, and
  any phone's browser.

## Amendment (2026-11-22): no server on the phone

[ADR-0018](0018-one-ai-pattern.md)'s amendment of the same day, now
built, replaces this ADR's model server: `dutiva_mind` and its
`127.0.0.1` address, and the browser's service-worker relay, are gone. A
turn on this device is a hand-off: the core builds it, `dutiva_device_ai`
runs Gemma (or the platform's own model, first) and streams its words to
the screen, and the core files the reply. What stays: the pinned file and
its SHA-256 check, the download on the member's say with its size shown,
Wi-Fi first, freeing the model when idle, Remove, and a crisis turn never
reaching the model. A model this ADR's build downloaded stays usable.
