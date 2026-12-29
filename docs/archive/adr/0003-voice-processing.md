# ADR-0003: Where a member's voice is processed [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0047](../../adr/0047-ai-speech-autonomy.md).
**Date:** 2026-11-11
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva app that listens or speaks; first Dutiva
Wellness (Mira's voice), and Dutiva Invest if it gains voice.
**Plan:** [Mira's voice](../../plans/mira-voice.md), decision 1.
**Amended:** 2026-11-12, voice packs on the device (below);
decision 2 to be replaced by [ADR-0004](0004-voice-sources.md)
(proposed).

## Current reading

The microphone requires an explicit member gesture. No member audio or synthesized conversation audio is retained; downloadable public voice assets are distinct. [ADR-0004](0004-voice-sources.md) records approved voice-source amendments without making every proposed rule binding. [ADR-0014](0014-wellness-own-voice.md) records the member-owned speech-provider exception. The direct platform cloud recognizer and own cloud speech routes need reconciliation with [ADR-0001](0001-native-platform.md), section 5; do not expand these routes pending resolution.

The dated text below preserves the original rationale and decision history; explicitly superseded statements are not independent requirements.

## Context

Mira's voice turns speech into text (to dictate, and to talk with her in
a call) and text into speech (to read her replies). Where that happens
matters:

- **What a member says to Mira is health-adjacent.** Under Quebec's Law
  25 and PIPEDA it is sensitive, and sending it to a party outside
  Canada is a disclosure the member should choose.
- **Phones' built-in recognizers often send audio away.** Android's
  default recognizer and Apple's server recognition send it to Google or
  Apple. Both platforms can also recognize on the device: Android 13 and
  later through its on-device recognizer, iOS where the language is
  installed. Their voices for reading text aloud are on the device, with
  some network voices that can be avoided.
- **Dutiva runs its own speech-to-text** behind Wellness's `portal-voice`
  function (an OpenAI-compatible endpoint on Dutiva's host). Audio is
  relayed, never stored. Its text-to-speech is not configured yet.
- **The web app uses Chrome's recognizer,** which sends audio to Google,
  and its own service first when configured. Members already have a
  switch, "Let Mira use services outside Canada", off by default.

## Decision

1. **Listening, in this order:**
   1. **on the device,** when the platform can recognize the member's
      language there; the app asks for on-device recognition and never
      accepts a recognizer that may send audio away;
   2. **Dutiva's own service** (`portal-voice`), when it is configured;
   3. **the platform's cloud recognizer,** only when the member has
      turned on "Let Mira use services outside Canada";
   4. **otherwise no listening:** the controls are absent, never dead.
2. **Speaking, in this order:** a voice on the device (never one that
   needs the network); else Dutiva's own service when it has a voice;
   otherwise no speaking, and the controls are absent.
3. **Nothing is stored.** Audio exists for one phrase, in memory, and is
   either recognized on the device or relayed and discarded. Only the
   text the member keeps or sends becomes part of their record, with
   the same consent, export and erasure as typed text.
4. **The member starts every listening.** A tap opens the microphone;
   there is no wake word and no call that starts by itself. Dictated
   words land in a field and are sent only by the member.
5. **The rule lives in the core** (`voice::listen_route`, and for
   speaking `voice::speak_route`, since replaced by ADR-0004's
   `speak_plan` and `line_source`), so every app and device chooses the
   same way.

## Consequences

- **Fewer devices can listen** than with the platforms' cloud
  recognizers: Android before 13, and phones without the language on the
  device, depend on Dutiva's service, or on the member's consent.
- **The privacy notices** say speech is processed on the device or by
  Dutiva's own service, and never stored; this joins the
  separate-accounts wording for legal review
  ([draft](../../drafts/privacy-separate-accounts.md)).
- **The stores' privacy labels** list microphone use for this purpose
  only, with no audio collected.
- **The web differs** (Chrome's recognizer without the consent switch).
  Bringing the web in line is a change for the Wellness repo, noted
  there, not made here.
  The platform's native web app (ADR-0008) is in line since 2026-11-21:
  it listens on the device with its own speech model, Dutiva's service
  only while that model first downloads, and never the browser's
  recognizer ([Voice](../../wiki/Voice.md#the-ear-in-a-browser)).

## Rules for code (binding until superseded)

- No speech is processed off the device except by the product's own
  `portal-voice`, or by the platform's cloud recognizer with the
  "services outside Canada" consent on.
- No audio is written to disk, logs, crash reports or analytics (as
  amended below: the product's own voice assets may be stored).
- The microphone is opened only by a member's tap, and closed when the
  phrase, the call or the screen ends.
- A control for listening or speaking appears only where its route
  exists.

## Amendment (2026-11-12): voice packs on the device

Put to the founder with [ADR-0004](0004-voice-sources.md), with no
objection. Mira will speak recorded lines bundled with the app, and may
one day speak with a voice and model downloaded to the device. Those are
the product's own files, not a member's audio.

- **"No audio is written to disk"** covers the member's audio and every
  synthesized line: neither is ever written to disk, logs, crash reports
  or analytics, and synthesized lines are not cached.
- **The product's own voice assets may be stored** in the app's private
  data: the bundled recorded pack, and a downloaded voice (clip or
  conditioning) or model. Each product keeps its own copy (ADR-0002).
- **Decision 2, the speaking order,** stays as written until ADR-0004 is
  accepted, which replaces it (recorded, local, server, platform,
  captions).

Every other decision and rule here stands.
