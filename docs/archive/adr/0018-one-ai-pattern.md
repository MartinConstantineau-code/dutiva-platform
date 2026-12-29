# ADR-0018: One AI pattern across the Dutiva apps [superseded]

**Status:** superseded — retained for history.
**Superseded:** 2026-12-29; active successor(s): [ADR-0047](../../adr/0047-ai-speech-autonomy.md).
**Date:** 2026-11-22
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva assistant, subject to its product-specific rules.
**Builds on:** [ADR-0001](0001-native-platform.md),
[ADR-0002](0002-identity-and-cross-domain-memory.md),
[ADR-0005](0005-local-first.md),
[ADR-0012](0012-wellness-own-model-own-storage.md),
[ADR-0014](0014-wellness-own-voice.md),
[ADR-0015](0015-invest-tally-own-and-device-models.md),
[ADR-0016](0016-wellness-mind-on-the-phone.md),
[ADR-0017](0017-one-shared-look.md).

## Current reading

One execution pattern, independently configured in each product, with
product-specific context and authority. The decisions below integrate the
accepted amendments; [the preserved decision history](../../validation/0018-assistant-history.md)
retains the earlier alternatives, implementation details and evidence.
ADR-0001 records the unresolved reconciliation of direct member-owned
external calls with the product-gateway requirement.

## Context

Separate device runtimes, settings and turn handling duplicated the same
rules across products. The founder chose a shared pattern with few
dependencies, without joining product data.

## Decision

1. **Three execution choices.** `dutiva` uses the product-owned server
   gateway; `device` uses a model on the current device; `own` uses the
   person's selected endpoint. The choice is device-local and never
   synced. With hosted AI disabled, unset and `dutiva` choices resolve
   to `device`; the UI discloses unavailability and offers setup where
   supported. Authorization of in-service/self-hosted and external
   inference under ADR-0001 is not activation of a route.
2. **Shared turn ownership.** The Rust core owns the shared assistant
   rules, context construction, permitted memories, history, crisis
   check, filing and proposals. Each product supplies its own prompt,
   context limits, fixed safety reply and proposal grammar. The UI
   displays and transports; it does not invent product rules. Product
   server paths retain their own authoritative context and validation.
3. **One device hand-off, no local server.** The shared device plugin
   runs the engine and streams its reply; the core files the result.
   Prefer the supported platform model (Android, Apple, browser);
   the recorded Gemma/LiteRT-LM fallback is Android and browser only,
   not iOS. Models are pinned by revision and hash, obtained with the
   person's permission and size shown first, verified, removable, and
   freed when idle. Unsupported devices show the limitation rather
   than silently sending content elsewhere. See [ADR-0030](0030-shared-model-store.md)
   for public model sharing.
4. **Safety before models.** The core checks the person's words and
   recent turns before inference. A crisis turn receives the product's
   fixed reply and crisis card, never a device or own-model response;
   product-specific restrictions on server inference remain binding.
   Safety speech never goes to the person's own provider
   (ADR-0014). Background work must respect runtime availability and
   the same crisis and autonomy rules.
5. **Member-owned endpoints.** The accepted November 22 amendment
   permits the person's own OpenAI-compatible model at a private
   address (HTTP only at private addresses, optional token), or HTTPS
   with the person's own cloud key. A key is entered by the person,
   stored only in the vault, never synced or shown again, sent only
   to its configured address and forgotten when that address changes.
   Disclose that an own cloud provider receives the person's input
   under its terms. These existing direct routes remain the recorded
   policy conflict in ADR-0001; this consolidation neither expands nor
   revokes them. Dutiva's credentials are never shipped to clients.
6. **Conversation isolation.** Device and own conversations live in
   this product's local vault, not on Dutiva's server or other devices;
   export includes them, sign-out and erase wipe them. This local
   storage guarantee does not mean a chosen remote own provider
   receives no content.
7. **Proposals, not verdicts.** Local model replies may propose only
   what the product permits. Confirmation and autonomy follow
   [ADR-0034](0034-assistant-autonomy.md), subject to the unresolved
   memory exception and stricter product-specific rules. Server
   changes go through ordinary server checks; clients never write
   authoritative verdicts.
8. **One settings pattern.** Every product uses the shared bilingual
   "Where [assistant] thinks" screen: three choices, setup/download/
   removal, own endpoint discovery and advanced fields, clear
   disclosure of context, provider, and absence of Dutiva server
   reply checks for local/own models. Design follows ADR-0017.
9. **Product isolation.** No shared private data, account credentials,
   preferences, conversation or inference cache. ADR-0030 permits
   only pinned public model files and the minimal manifest across
   apps; sharing has an effective opt-out. ADR-0031 governs product
   facades and builds.
10. **Product adoption.** Each product's ADR specifies its assistant,
    fixed safety reply, permitted context and action limits, and any
    narrower own-model restriction. Shared execution cannot override
    those domain constraints.

## Amendment (2026-11-22): simple, few dependencies

Integrated in decisions 1–5 and 10: no device model server or browser
relay; streamed plugin hand-off; platform model first; the recorded
private/cloud own-model choice; shared turn machinery. The original
amendment is preserved in the [decision history](../../validation/0018-assistant-history.md#amendment-2026-11-22-simple-few-dependencies).

## Build order

The original migration order is historical and retained in the
[decision history](../../validation/0018-assistant-history.md#build-order).
Current implementation guidance: [Memory and AI](../../wiki/Memory-and-AI.md#on-the-device).
Update both applicable binding surfaces and the wiki with core changes.

## Consequences

- Shared execution and settings reduce duplication while product
  context, data and authority remain isolated.
- Device capability and model availability vary; no hidden fallback
  to an external service is authorized.
- The shared cache is limited to public model assets; private session
  reuse must match the actual conversation and discard failed or
  cancelled sessions.

## Amended 2026-11-28: one brain for every assistant, and the cloud off

The founder switched hosted AI off until explicitly reenabled. The shared
core owns selection and the off-state default. Device readiness, warmup,
background restrictions, session reuse, cancellation and deterministic
bilingual greeting replies are implementation details preserved in the
[decision history](../../validation/0018-assistant-history.md#amended-2026-11-28-one-brain-for-every-assistant-and-the-cloud-off).
Simple greeting replies occur after the crisis check; they do not replace
model processing for substantive requests. Recorded implementation
evidence is not proof of physical-device or production rollout coverage.
