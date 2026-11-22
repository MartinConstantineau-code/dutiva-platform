# ADR-0018: One AI pattern across the Dutiva apps

**Status:** Accepted (2026-11-22) for the pattern; the founder chose
that every app's assistant works the same way. The build order below is
not built.
**Date:** 2026-11-22
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva assistant: Wellness's Mira, Invest's
Tally, and any product added later.
**Builds on:** [ADR-0002](0002-identity-and-cross-domain-memory.md)
(nothing crosses between products),
[ADR-0005](0005-local-first.md) (engines are platform plugins, never in
the core), [ADR-0012](0012-wellness-own-model-own-storage.md),
[ADR-0014](0014-wellness-own-voice.md),
[ADR-0015](0015-invest-tally-own-and-device-models.md),
[ADR-0016](0016-wellness-mind-on-the-phone.md),
[ADR-0017](0017-one-shared-look.md) (one shared look).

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
3. **One device package, one local address.** `dutiva_device_ai`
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
9. **Nothing is shared between products.** Each app downloads its own
   copy of a model, in its own storage or origin. There is no shared app
   group or container (ADR-0002), and no key or conversation crosses.
10. **A new product adopts this ADR in its own ADR.** That ADR names its
    assistant, its fixed safety reply, what the assistant may see, and
    whether an own cloud key is allowed. AGENTS.md rule 5's exception
    covers the product only once that ADR is accepted.

## Build order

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
- The local address carries every on-device engine, so the platform's
  model and Gemma are tested once, not per product.
- Two copies of a 2 GB model sit on a phone that has both apps; that is
  the price of keeping products apart.
