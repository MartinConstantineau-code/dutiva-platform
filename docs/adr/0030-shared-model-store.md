# ADR-0030: One copy of each model on a device, shared by every Dutiva app

**Status:** Accepted (2026-11-25), with both open questions answered as
proposed (at the end). Built (2026-11-25, `docs/devin/archive/platform-shared-models.md`):
the store's rules and tests in `dutiva_device_ai` (`model_store.dart`);
Android's signature-guarded `ContentProvider` and `GemmaFile`'s shared
lookup; the web origin `deploy/models/` for `models.dutiva.ca` (deploy
prepared, not yet served) with Gemma's and the ear's workers sharing
through OPFS and the frame handshake; the desktop folders on Linux,
Windows and macOS; the sharing switch and the "also used by" / "still
used by" lines on "Where [assistant] thinks". Seen: the ear's files
served by the store between two origins in Chrome with hashes matching
their pins, the desktop store exercised on Linux (WSL) and Windows, the
screens in widget tests. Not yet seen: two apps sharing Gemma on one
Android emulator (host memory), the web Gemma path end to end, and
anything on iOS or macOS, which need a Mac runner and the App Group.

**Amended:** 2026-12-07 — Blink multilingual 64M int8, memory retrieval's
static neural embedding model, is pinned as shared-store files (`tokenizer.json`,
`model.safetensors`; its 86-byte config is pinned in the package). Android,
desktop and browser builds expose its download on "Where [assistant] thinks",
verify both hashes, share/reuse the files under the same manifest and switch, and install
the bytes in `dutiva-core`. The iOS/macOS App Group path is not wired for
Blink yet; iOS reports it unsupported rather than downloading outside this ADR.

**Date:** 2026-11-25
**Deciders:** Martin Constantineau (founder)
**Applies to:** `packages/dutiva_device_ai` (and the web ear and voice
loaders that download models), every app that runs a model on the device
(Wellness, Invest, HR, Careers, and any later one), the web hosting
(ADR-0027).
**Amends:** [ADR-0018](0018-one-ai-pattern.md), decision 9 ("each app
downloads its own copy of a model"), and
[ADR-0002](0002-identity-and-cross-domain-memory.md), decision 5 ("no
shared app group or container"), for public model files only.
**Builds on:** [ADR-0016](0016-wellness-mind-on-the-phone.md) (a model
pinned by revision and SHA-256, downloaded on the person's say),
[ADR-0005](0005-local-first.md), [ADR-0008](0008-web-apps.md).

## Current reading

This is the accepted narrow exception to device-container isolation: pinned public model files and the minimal manifest only. No personal embeddings, conversation caches, preferences, account identifiers or credentials may enter. Sharing is default-on with an effective opt-out, and the cross-app presence signal must be disclosed. The December amendment adds the public Blink model files, not generated memory vectors. Verification evidence and platform rollout limitations must not be represented as completed hardware coverage.

The dated text below preserves decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- **The founder's direction (2026-11-25):** a model downloaded on a
  device by one Dutiva app should not be downloaded again by another.
- **What it costs today.** Gemma 4 E2B is about 2.6 GB on a phone and
  2.0 GB in the browser (ADR-0016, the Roadmap). Wellness, Invest, HR's
  Advisor and Careers' Claire each download their own copy under
  ADR-0018 decision 9, as do the browser's speech models per origin. A
  person with three Dutiva apps can hold three copies of the same file
  on a phone with little free space.
- **What is already shared.** ADR-0018's amendment 2 runs the platform's
  model first: Gemini Nano on Android, Apple's on-device model, Chrome's
  built-in model. The operating system downloads those once for every
  app. A person's own model server (`own`) is shared by nature. This ADR
  is about the files Dutiva downloads itself: Gemma and the speech
  models.
- **Why the rules forbid it now.** ADR-0002 decision 5 keeps the apps'
  device storage apart so one product's store, key or session is never
  readable by another. ADR-0018 decision 9 applies that to models. Both
  are about people's data. A pinned model file is not: it is the same
  public file for everyone, checked by its SHA-256.
- **What sharing would still reveal.** A shared store shows one app
  that another Dutiva app downloaded a model on this device. That is a
  weak signal, but it is the kind of link between products ADR-0002
  exists to avoid, so it is named here and the person can turn it off.

## Decision

1. **A shared store for public model files only.** Content-addressed:
   each file is kept under its SHA-256, with a small manifest (the
   model's name, revision, size, and which apps list it). Nothing else
   may be written there: no conversation, key, token, preference,
   account, telemetry, or anything derived from a person. The core's
   and the package's tests enforce that only files whose hash is on a
   pinned list can enter.
2. **Every app checks every file, every time it loads one.** An app
   reads a shared file only if its SHA-256 is on that app's own pinned
   list, and checks the hash before loading (or trusts a verified
   marker only when the file's size and modification time are
   unchanged since the app itself verified it). A file that fails is
   ignored, and the app downloads its own copy as today.
3. **Where the store is, per platform:**
   - **Android:** in the app that downloaded the model, exposed
     read-only to the other Dutiva apps through a `ContentProvider`
     guarded by a `signature`-level permission, so only apps signed
     with Dutiva's key can open it. An app asks the installed Dutiva
     apps in turn and takes the first verified file. If the app holding
     the file is uninstalled, the next app that needs it downloads it
     and becomes its holder.
   - **iOS and macOS:** one App Group, `group.ca.dutiva.models`, used
     for the model store and nothing else. Each app's store, keychain
     and sessions stay in its own container (ADR-0002 decision 5 still
     holds for them).
   - **Linux, Windows and macOS desktop builds:** a per-user folder:
     `$XDG_DATA_HOME/dutiva/models` on Linux,
     `%LOCALAPPDATA%\Dutiva\models` on Windows,
     `~/Library/Application Support/Dutiva/models` on macOS where the
     App Group isn't used.
   - **The web:** one origin, `models.dutiva.ca`, keeps the files in
     its own storage (Origin Private File System). An app's worker opens
     it in a hidden same-site frame and receives the bytes as a
     transferable stream, checks the hash, and loads them. The browser's
     shared HTTP cache across `dutiva.ca` is not relied on: it may evict
     a 2 GB file at any time.
   - **Play asset packs** (June's voice, ADR-0004) are installed per app
     by Google Play and can't be shared; they stay as they are.
4. **Read-only for everyone but the holder.** Only the app that
   downloaded a file may replace or remove it. A file is removed only
   when no installed Dutiva app lists it, or when the person removes it
   (decision 6).
5. **On by default, with an off switch.** "Share downloaded models with
   my other Dutiva apps" sits on each app's "Where [assistant] thinks"
   screen (ADR-0018 decision 8), on by default, with one line saying
   what it shares and what it reveals. Off means that app neither offers
   its files nor reads others', and keeps its own copy.
6. **The person sees one size.** Each app's screen shows the model once:
   "Gemma 4 (2.6 GB), also used by Wellness". Removing it from one app
   removes that app from the manifest; the file goes when no app lists
   it, and the screen says so ("Still used by Invest; it stays until you
   remove it there").
7. **Downloads stay on the person's say** (ADR-0016): finding a
   verified shared file counts as already downloaded; nothing new is
   fetched without the person's yes, on Wi-Fi first as today.

## Consequences

- **Good:** one copy of each model per device; the second Dutiva app's
  assistant is ready at once; less storage and data used.
- **Costs:** four platform mechanisms to build and test, and an App
  Group to provision on Apple's side. The web needs a new origin and a
  frame handshake.
- **Risk:** a Dutiva-signed app with a bug could serve a bad file. The
  hash check in decision 2 makes that a wasted read, never a loaded
  model.
- **Privacy:** an app learns that another Dutiva app downloaded a model
  on this device. It learns nothing about the person's account, data or
  use of that app. The privacy notice of each product says this, and
  decision 5 lets the person turn it off.

## Build order

1. The store's rules in `dutiva_device_ai`: content addressing, the
   manifest, pinned-list checks, the off switch, and tests that only
   pinned hashes enter.
2. Android (signature-permission provider), with two apps on one
   emulator: download in one, use in the other with no download.
3. The web (`models.dutiva.ca`, the frame handshake, OPFS), in Chrome.
4. Linux and Windows folders.
5. iOS and macOS (App Group), when a Mac runner is available.
6. The screens (decisions 5 and 6) in every app with an assistant, and
   the privacy notices' line.

## Answers from the founder (2026-11-25)

1. **On by default:** yes, with the switch in decision 5.
2. **Speech models too:** yes. The browser's ear models (Moonshine,
   Whisper) and any downloaded voice go through the same store.
