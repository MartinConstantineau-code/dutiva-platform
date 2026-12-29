# ADR-0014: Mira's voice and ears on the member's own provider [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0047](../../adr/0047-ai-speech-autonomy.md), [ADR-0049](../../adr/0049-wellness.md).
**Date:** 2026-11-21
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Wellness: the core (`own_voice.rs`), both
bindings, the app and its web app.
**Amends:** [ADR-0006](0006-who-pays.md), decision 6 (members' own cloud
keys), and AGENTS.md rule 5 (no provider keys in any client), for speech
only. **Builds on:** [ADR-0012](0012-wellness-own-model-own-storage.md)
(Mira on the member's own model), [ADR-0004](0004-voice-sources.md) (one
voice per call, a voice's id), [ADR-0011](0011-wellness-open-signup-ai-invite.md)
(the cloud AI is invite-only).

## Current reading

Member-owned speech is a recorded accepted exception to the older blanket client-key prohibition; Dutiva-owned keys never ship to clients. Resolve whether the direct external route remains authorized under ADR-0001. Crisis replies must not use generated own-provider speech; speech input can reach a chosen recognizer before text-based crisis detection, and that limitation must be disclosed. One voice per call remains binding.

The dated text below retains original rationale and decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- Mira's call speaks with the platform's voice or in captions: the
  product's server voice (June from `portal-voice`, `voiceServerVoice`)
  is not built, and the cloud AI is invite-only (ADR-0011).
- The founder asked (2026-11-21) that members can bring their own voice
  models if they want, a cloud provider with their own key included
  (OpenRouter's `/api/v1/audio/speech` and `/audio/transcriptions` were
  named), not only a model on their own computer.
- Until now a member's own provider meant a private address only, and
  members' own cloud keys were rejected (ADR-0006, decision 6; ADR-0012,
  decision 3) so that no provider key sits in a client and no words go
  to a third party's cloud without Dutiva's agreement with it.

## Decision

1. **A member may set their own speech provider** in "Mira & your data":
   any service that speaks the `OpenAI` audio API
   (`POST {base}/audio/speech`, `POST {base}/audio/transcriptions`):
   - on their own computer or network (Kokoro, Piper, Speaches, LocalAI;
     `http` allowed only at a private address, as ADR-0012's
     `private_endpoint`), with an optional token;
   - or a cloud provider at an `https` address (OpenRouter, `OpenAI`,
     others), with **their own key**.
   Two switches, each off until the member turns it on: **her voice**
   (speaking) and **her ears** (listening). Models and the voice's name
   are the member's to choose, with suggestions.
2. **The member's key is theirs, and it stays in their vault.** It is
   typed by the member, kept in the encrypted vault (never synced, never
   sent to Dutiva's server, never shown again), and sent only to that
   provider's host, in its `Authorization` header, over `https` (or to a
   private address). This is a speech-specific exception to AGENTS.md rule 5, and
   it narrows ADR-0006 decision 6 to Dutiva's own keys: Dutiva never
   holds, supplies or pays for a member's provider. Forgetting the
   provider forgets the key.
3. **Plain words about where speech goes.** The setup says, before the
   switches turn on: "What Mira says (her voice) and what you say aloud
   (her ears) go to {host}, under your account there. Dutiva doesn't see
   it, and that provider's terms apply." A cloud address shows its host
   on the switches' screen.
4. **Safety first, as everywhere.** A safety reply never plays in a
   generated voice (ADR-0004's safety sources: the recording, the
   platform voice, captions), so a member's provider never says one.
   What they say aloud is transcribed by their provider, and the core's
   crisis rule reads the text on the device as it does every turn
   (ADR-0005); the 9-8-8 card shows as always.
5. **One voice per call (ADR-0004).** The member's voice is a voice of
   its own, `own@1`; a call in it never falls back to another voice (a
   line that fails finishes in captions). The core reports it as the
   service's voice (`voice_server_voice`), so the speaking plan, the
   player and the lips work unchanged; each sentence's lip track is
   estimated from its words (`lipsync::estimate_track`), as for the
   platform voice.
6. **The core decides and calls; the app draws.** `own_voice.rs` keeps
   the settings, checks the address, calls the provider (speech per
   sentence, as 16-bit PCM in a WAV; transcription from the phrase's
   WAV), and answers `voice_caps`, `voice_server_voice`, `transcribe` and
   the speech parts for the member's choice. It needs no sign-in to
   Dutiva's cloud AI: the member pays their provider, so ADR-0011's
   invite list does not apply to it.

## Consequences

- **The web app's policy widens again:** `connect-src` already allows
  any `https:` origin (ADR-0012) and localhost; a provider must allow
  the site's origin (CORS), and OpenRouter and `OpenAI` do.
- **Cost and privacy are the member's,** stated on the screen; Dutiva's
  costs don't move.
- **Not decided here:** Dutiva's own server voice (June from
  `portal-voice`) and OpenRouter as Dutiva's provider behind it; that is
  the Wellness repo's `portal-voice` secrets and its parts engine.
