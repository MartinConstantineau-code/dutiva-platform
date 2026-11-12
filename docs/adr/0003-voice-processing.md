# ADR-0003: Where a member's voice is processed

**Status:** Accepted (2026-11-11)
**Date:** 2026-11-11
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva app that listens or speaks; first Dutiva
Wellness (Mira's voice), and Dutiva Invest if it gains voice.
**Plan:** [Mira's voice](../plans/mira-voice.md), decision 1.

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
5. **The rule lives in the core** (`voice::listen_route`,
   `voice::speak_route`), so every app and device chooses the same way.

## Consequences

- **Fewer devices can listen** than with the platforms' cloud
  recognizers: Android before 13, and phones without the language on the
  device, depend on Dutiva's service, or on the member's consent.
- **The privacy notices** say speech is processed on the device or by
  Dutiva's own service, and never stored; this joins the
  separate-accounts wording for legal review
  ([draft](../drafts/privacy-separate-accounts.md)).
- **The stores' privacy labels** list microphone use for this purpose
  only, with no audio collected.
- **The web differs** (Chrome's recognizer without the consent switch).
  Bringing the web in line is a change for the Wellness repo, noted
  there, not made here.

## Rules for code (binding until superseded)

- No speech is processed off the device except by the product's own
  `portal-voice`, or by the platform's cloud recognizer with the
  "services outside Canada" consent on.
- No audio is written to disk, logs, crash reports or analytics.
- The microphone is opened only by a member's tap, and closed when the
  phrase, the call or the screen ends.
- A control for listening or speaking appears only where its route
  exists.
