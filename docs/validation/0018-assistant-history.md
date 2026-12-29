# Historical decision and implementation record: ADR-0018

Preserved from the merged [baseline ADR](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/8a748e80f9498782a2a2fd7df6dd33d7efb47212/docs/adr/0018-one-ai-pattern.md). The current [ADR-0018](../archive/adr/0018-one-ai-pattern.md) governs; this historical record is not a competing source of current requirements. Relative ADR links were adjusted for the new directory.

# ADR-0018: One AI pattern across the Dutiva apps

**Status:** Accepted (2026-11-22) for the pattern; the founder chose
that every app's assistant works the same way. Built 2026-11-22 as
amended (one change: the core's `assistant.rs`, both bindings,
`dutiva_device_ai`, both apps and the shared screen); not yet run on a
phone or an iPhone.
**Date:** 2026-11-22
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva assistant: Wellness's Mira, Invest's
Tally, and any product added later.
**Builds on:** [ADR-0002](../archive/adr/0002-identity-and-cross-domain-memory.md)
(nothing crosses between products),
[ADR-0005](../archive/adr/0005-local-first.md) (engines are platform plugins, never in
the core), [ADR-0012](../archive/adr/0012-wellness-own-model-own-storage.md),
[ADR-0014](../archive/adr/0014-wellness-own-voice.md),
[ADR-0015](../archive/adr/0015-invest-tally-own-and-device-models.md),
[ADR-0016](../archive/adr/0016-wellness-mind-on-the-phone.md),
[ADR-0017](../archive/adr/0017-one-shared-look.md) (one shared look).

## Current reading

Authoritative shared pattern: dutiva (product-owned gateway), device (shared plugin hand-off, no local server), own (member-selected endpoint). ADR-0001 authorizes in-service/self-hosted and external inference; authorization does not switch hosted AI on. The November 28 operational cloud-off decision remains recorded. ADR-0030 permits shared pinned public model assets; ADR-0031 requires per-product facades. ADR-0034 governs autonomy, with stricter product-specific data/action limits preserved. Own-cloud direct calls remain an explicit policy reconciliation item, not a general exemption for Dutiva credentials.

The dated text below retains original rationale and decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- **The two products agree in rules but not in code.** Both let the
  person choose where the assistant thinks, keep those conversations in
  the vault, check for a crisis before any model, and keep a key only in
  the vault. But:
  - the choices are named differently (Wellness: `dutiva`, `local`;
    Invest: `dutiva`, `device`, `own`);
  - the phone runs a model through two packages:
    - Wellness's `dutiva_mind` serves Gemma behind an `OpenAI`-style
      address on `127.0.0.1`, which the core treats as the member's own
      model;
    - Invest's `dutiva_device_ai` is a plugin the app calls between
      two core calls (`tally_local_turn`, `tally_local_answer`), and
      also runs Gemini Nano and Apple's model;
  - the browser already shares one Gemma worker
    (`packages/dutiva_device_ai/web/gemma_worker.js`, ADR-0015 and
    ADR-0016 amendments of 2026-11-22);
  - each app draws its own settings screen.
- **A future product would choose again,** unless the pattern is
  written down.
- **The founder's direction (2026-11-22):** future apps handle AI and
  local AI the same way, as they share one look.

## Decision

1. **Three places to think, the same names everywhere.** Every
   assistant offers:
   - `dutiva`, the product's server-side gateway and the default;
   - `device`, a model on this phone, computer or browser;
   - `own`, the person's own model.

   The choice belongs to this device and never syncs. Wellness's
   `local` becomes `own`.
2. **The core builds every turn and files every reply.** The product's
   rules, the context, the memories the person lets the assistant read,
   and the history are all assembled in `dutiva-core`. The app never
   writes a prompt or interprets a reply. The core speaks to every model
   that isn't Dutiva's through one interface, the `OpenAI` chat API at an
   address (`model_api.rs`).
3. **Original local-address design (superseded by amendment 1).** `dutiva_device_ai`
   becomes the only package that runs models on the device; it absorbs
   `dutiva_mind`. It serves every engine behind the one `OpenAI`-style
   address:
   - **on a phone or computer:** `127.0.0.1` with a random token the app
     gives the core;
   - **in the browser:** the service-worker relay, with no network
     request.

   The engines it serves:
   - **the platform's own model** where there is one: Gemini Nano on
     Android, Apple's on iOS and macOS, Chrome's built-in model;
   - **otherwise Gemma 4** on LiteRT-LM. It is pinned by commit and
     SHA-256 (ADR-0016), downloaded only on the person's say with its
     size shown first, checked before use, freed from memory when idle,
     and removable.

   So `device` is, to the core, an own model at a private address. A
   product needs no device code of its own.
4. **Safety before any model.** The core's crisis rule checks the
   person's words and the thread's recent turns first. A crisis turn
   never reaches a `device` or `own` model: it gets the product's fixed
   safety reply and the crisis card. Speech for a safety reply never
   goes to the person's own provider (ADR-0014).
5. **The person's own model.** An `OpenAI`-compatible server:
   - **On their device or home network:** `http` is allowed only at a
     private address (`private_endpoint`), with an optional token.
   - **A cloud provider with their own key:** allowed only where the
     product's own ADR says so. Today that is Invest's Tally
     (ADR-0015) and Wellness's speech (ADR-0014); Wellness's Mira
     stays private-only (ADR-0012).

   Wherever a key is allowed, it is:
   - typed by the person, kept in the vault's meta, never synced, and
     never shown again;
   - sent only to that address;
   - forgotten when the address changes.
6. **`device` and `own` conversations stay on this device.** They live
   in the vault, are never sent to Dutiva's server, and aren't on the
   person's other devices. The export carries them; sign-out and erase
   wipe them.
7. **A local model proposes; the person and the server decide.** A
   reply from a `device` or `own` model may carry proposals (a memory to
   keep, an action in the product's grammar). They stay drafts until the
   person confirms. Anything that changes the server's state goes
   through the server's own checks, and no verdict is written on the
   device (AGENTS.md rules 3 and 4).
8. **One screen shape: "Where [assistant] thinks".**
   - One settings place with the three choices.
   - Under `device`: get the platform's model, or download or remove
     Gemma, with the size shown first.
   - Under `own`: "Find it for me" tries the usual local addresses, and
     the address, token and key fields fold under "Advanced".
   - Plain words say whose model it is, that Dutiva's server doesn't
     check it, what it can see, and (for a cloud key) that the provider
     receives what the person types.

   The screen is built from shared widgets in `dutiva_device_ai`, styled
   by the shared look (ADR-0017). The words are each product's `Msg`s,
   in English and French with the same hedges.
9. **Product data isolation (public model file exception: ADR-0030).** Each app downloads its own
   copy of a model, in its own storage or origin. There is no shared app
   group or container (ADR-0002), and no key or conversation crosses.
10. **A new product adopts this ADR in its own ADR.** That ADR names its
    assistant, its fixed safety reply, what the assistant may see, and
    whether an own cloud key is allowed. AGENTS.md rule 5's exception
    covers the product only once that ADR is accepted.

## Amendment (2026-11-22): simple, few dependencies

The founder asked for a simple design with as few dependencies as
possible, consolidated where it makes sense, and settled five points.
Where they differ from the decision above, these stand.

1. **No server on the device (replaces decision 3's local address).**
   A `device` turn is a hand-off, as Invest's Tally works: the core
   builds the turn (rules, context, memories, history, after the crisis
   check), the app hands it to `dutiva_device_ai`, which runs the engine,
   and the core files the reply (lifting any proposals). No port, no
   token, no server to start or keep alive, the same plugin call on
   Android, iOS and in the browser's worker. `dutiva_mind`'s phone
   server and the browser's service-worker relay go; its Gemma engine
   moves into `dutiva_device_ai`. Building the turn, the crisis check and
   filing are one code path in the core; only the last step differs
   (the core calls an `own` model at its address, or hands a `device`
   turn to the app).

   **It streams.** The engine sends its words as they come
   (`dutiva_device_ai` returns a stream, not a finished string), and the
   screen shows them as they arrive, as Mira's phone server does today;
   the core files the whole reply at the end. Without this the person
   would wait for the full answer before seeing a word, which is how
   Invest's hand-off works now and is slower in practice. The
   transport itself costs less than the server did (no loopback request,
   no JSON or event framing), but both are milliseconds beside the
   seconds the model takes.
2. **The platform's model first, Gemma as fallback.** `dutiva_device_ai`
   runs Gemini Nano on Android (ML Kit GenAI), Apple's on-device model
   on iOS and macOS, and Chrome's built-in model in the browser, where
   present. Otherwise Gemma 4 on LiteRT-LM (Android and the browser
   only), pinned and downloaded on the person's say (ADR-0016). **No
   Gemma on iOS:** an iPhone without Apple's model offers no `device`
   choice, so no new iOS dependency.
3. **The person chooses private or cloud, for every assistant (replaces
   decision 5's per-product rule).** `own` is one mechanism everywhere:
   a model at a private address (`http` allowed, optional token), or a
   cloud provider at an `https` address with the person's own key. The
   screen says plainly that a cloud provider receives what they type,
   under its terms. The key rules of decision 5 stand, and a crisis turn
   still never reaches an `own` or `device` model. For Mira this amends
   ADR-0012.
4. **One assistant module in the core (sharpens decision 2).** One
   module owns where the assistant thinks (`dutiva`, `device`, `own`),
   the own model and its key, building a `device` or `own` turn, the
   conversations kept on the device, and proposals. Each product
   supplies only what is its own: its prompt, its context, its fixed
   safety reply and its proposal grammar. `local.rs` and
   `tally_local.rs` fold into it; Wellness's `local` becomes `own`, the
   stored choice migrated.
5. **One change.** The core, both bindings, `dutiva_device_ai`, both
   apps and the shared "Where [assistant] thinks" screen land together.

## Build order

Built 2026-11-22, in one change as the amendment's point 5 asks, and by
the amendment where it differs from the steps below (no local address:
step 2 moved the engine, not the server; step 3 made Invest's hand-off
stream rather than move it onto a server). See
[Memory and AI](../wiki/Memory-and-AI.md#on-the-device).

1. Rename Wellness's `local` to `own` in the core, keeping a migration
   for the stored choice.
2. Move `dutiva_mind`'s Android server and its LiteRT-LM engine into
   `dutiva_device_ai`. Serve Gemini Nano and Apple's model behind the
   same address, and delete `dutiva_mind`.
3. Move Invest's `device` path onto the local address. The core's own
   model path then replaces the plugin calls between
   `tally_local_turn` and `tally_local_answer`, and the core's prompt,
   crisis rule and proposals apply unchanged.
4. Build the shared "Where [assistant] thinks" widgets, and move both
   apps' settings screens onto them.

Each step updates the [Memory and AI](../wiki/Memory-and-AI.md) page
and both bindings where the core's API changes, in the same commit.

## Consequences

- A new product gets a device model, an own model and the safety rule
  by implementing its turn in the core, with no device code of its own.
- The shared plugin hand-off carries on-device engines, so platform
  models and Gemma can be tested once, not per product.
- Public model files may be shared under ADR-0030; private data and
  credentials remain isolated.

## Amended 2026-11-28: one brain for every assistant, and the cloud off

**The cloud AI is off.** The founder turned Dutiva's cloud AI off on
2026-11-28 until he turns it back on: every assistant thinks on the device
(the browser, the phone, the computer) or with the person's own model.
The providers are switched off on the servers (`dutiva`'s
`digitalocean_gradient`; `INVEST`'s OpenRouter and Puter routes), and the
core's default follows: with the cloud off, an assistant whose person
never chose, or who chose `dutiva`, thinks on the `device`.

**One brain in the core.** The choice of where an assistant thinks, the
person's own model and its key, and the cloud switch now live in one
module, `brain.rs`, for all six assistants: Mira and Tally (`assistant`),
HR's Advisor, Careers' Claire, Press's Paige, Ops's Helm and Sentinel's
Vigil. Each assistant keeps its public functions and its own stored
names (a `BrainSlot`); the rule (`pick_brain`) and the storage are
written once. Turning the cloud back on is one constant, `CLOUD_AI`,
and a new release; the core's own tests run with it on, so the server
paths stay covered, and `pick_brain` is tested both ways.

**Ready on the device, not an error.** With the default on the device,
an assistant whose device has no model yet failed with a generic
message. Now every assistant (Mira, Tally, the Advisor, Claire, Paige,
Helm, Vigil) shows one shared card where it talks, from
`dutiva_device_ai` (`DeviceSetupGate`, `DeviceSetupCard`) in the words of
`DeviceSetupText`: while it thinks on this device and no model there can
answer, it offers the platform's own model to turn on, Gemma to
download (its size shown first), or says plainly that this browser or
device can't run one. Once a model can answer, the card steps aside.

**Warm, on opening and on coming back.** `DeviceAi.warmUp` readies the
model that will answer before the first turn: AICore's `warmup()` for
Gemini Nano on Android, Apple's `prewarm()` on iOS, and in the browser
Chrome's model (a session made and dropped) or Gemma's engine loaded in
its worker. The card calls it on opening and again whenever the app
comes back to the foreground, after checking the device again.

**AICore's limits, each answered.** Gemini Nano through AICore answers
only while the app is the top foreground app; a background call, a
foreground service's included, is refused (`BACKGROUND_USE_BLOCKED`).
So no closed-app work runs Gemini Nano: the background look stays rules
in the core, and anything a model must write there waits for the app to
open, or uses Gemma (not AICore). The plugin retries `BUSY` up to three
times with backoff (AICore's own delay when it gives one) while nothing
has been said; a spent daily share (`PER_APP_BATTERY_USE_QUOTA_EXCEEDED`)
falls back to Gemma when its file is here; each refusal reaches the app
by name (`busy`, `background`, `quota`).


**Nearly instant when nothing needs thinking.** Most of a device turn's
wait is the model reading the instructions and the conversation before
its first word, so in the browser what it has read is kept
(`web/device_ai.js`, `web/gemma_worker.js`). The last reply's session
stays open: a next turn that starts with exactly what that session has
read sends only its new words. Chrome's model also keeps one session
per set of instructions (the last two) that has read them alone, and
copies it for any other turn, so a new conversation or a slid history
window doesn't read the instructions again. A session past three
quarters of its room, a cancelled reply, or a failed one is dropped; a
kept session that fails before a word is said is tried once more from
the start. Nothing is answered from a conversation other than the one
asked: the match is on every line.

On phones the same. Gemma on Android (LiteRT-LM) keeps the last reply's
conversation open the same way (closed past 3,000 tokens, and with the
engine), and a stop now stops it mid-reply (`cancelProcess`) instead of
letting it finish unheard. Gemini Nano gets the instructions as a prompt
prefix (ML Kit's implicit prefix cache, where the phone offers
`PREFIX_CACHING`), so AICore keeps them read between calls; the text it
reads is the same either way. Apple's model on iOS keeps the last reply's
session (`LanguageModelSession`) and sends only the new words when the
next turn matches; the turn's lines now reach the phone as well as its
flattened text. The Android code is compiled; the iOS code is not (it
needs a Mac).

And a message that is only a greeting, a thank-you or a goodbye, in
English or French (`quickReply`, the words in `QuickReplyText`), is
answered at once with no model, in `DeviceAi.reply`, after the core's
crisis check and filed by the core like any reply. Anything more
("thanks, and one more thing", "ok", "yes") goes to the model. It is
the package's one rule.
