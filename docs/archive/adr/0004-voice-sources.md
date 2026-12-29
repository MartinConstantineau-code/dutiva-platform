# ADR-0004: Where Mira's voice comes from: one contract for every source [superseded]

**Status:** superseded — retained for history.
**Superseded:** 2026-12-29; active successor(s): [ADR-0047](../../adr/0047-ai-speech-autonomy.md).
**Original status:** see the pre-migration revision; decision substance below is retained as history.
**Date:** 2026-11-12
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva app that speaks; first Wellness (Mira).
June-specific engine and delivery decisions apply to Wellness.
**Amends:** [ADR-0003](0003-voice-processing.md), proposed speaking order
and voice-asset treatment.
**Plan:** [Mira's avatar and call](../../plans/mira-avatar.md).
**Engineering contract:** [Voice](../../wiki/Voice.md).
**Decision history and technical evidence:**
[ADR-0004 voice history](../../validation/0004-voice-history.md).

## Current reading

Retain the source-independent architecture proposal, the individually
approved local Pocket TTS choice, one voice per call, opt-in store
delivery and browser support. June's server source is reserved, not
authorized for rollout by the local-first decision. No release gate is
waived. Member-owned speech follows [ADR-0014](0014-wellness-own-voice.md);
direct external routes remain the open policy issue in ADR-0001.

## Context

ADR-0003 distinguishes local recognition/speech from network processing.
Mira's avatar adds recorded and generated voice sources. A stable
source/voice contract avoids rebuilding playback and lipsync when an
engine changes, while protecting privacy, voice consistency and core
portability.

## Decision

The following eight decisions retain their original identifiers and
proposed status except where a later founder-approved amendment explicitly
settles a point.

1. **Voice identity is separate from execution location.** Identify
   a voice by id/version and an approved recipe (source/conditioning
   digest, model revision, settings, seed and listening approval).
   Sources advertise that identity; the core validates compatibility.
2. **Proposed source order.** For a call's chosen voice: compatible
   approved recording, qualified local engine, compatible product
   server source if authorized and available, non-network platform
   voice, then captions. Select the voice at call start; the order
   is not permission to switch voices mid-call. The November 21
   decision defers June's server engine; do not silently substitute a
   network source. The binding listening order remains ADR-0003.
3. **One voice per call (founder reaffirmed November 14).** A failed
   or rejected line finishes in captions, not a different voice.
   Source changes between lines require an approved same-speaker
   listening test. Only a safety reply may use its recording or a
   platform voice independently of the call voice.
4. **Safety replies.** Never synthesize them through June, another
   cloned/generative engine or a member-owned speech provider.
   Use an approved recording in the language, else non-network
   platform speech, else captions. The core carries the server's
   safety mark to every affected sentence; device crisis handling
   remains available independently of the network.
5. **One exact speech-part contract.** Sources other than platform
   speech and captions deliver sentence parts with versioned timing
   track, PCM, sample rate, voice and index. Existing readers ignore
   optional extra keys; breaking changes require a new version.
   Both bindings use the same pull contract. Playback and exact
   lipsync use heard time rather than a source-specific clock.
   Platform speech keeps estimated timing. Wire details belong in
   [Voice](../../wiki/Voice.md#exact-speech-the-wire-format).
6. **Core owns rules, not runtimes.** Source selection, voice matching,
   safety, device eligibility and track rules are portable core
   logic. Engines, signature/hash verification, downloads,
   calibration and platform SDKs are outside `dutiva-core`.
   The dedicated speech crate depends on the core, not conversely.
   Keep the voice engine out of unrelated and unsupported device
   builds; feature and CPU gates remain mandatory.
7. **Bilingual pronunciation.** Core-owned lexicon, respellings and
   say-as data are exported to the server with generator checks.
   No espeak-ng in the product, server or device. Voice support
   is language-specific; preserve native French speech rather than
   assuming an English clone is adequate.
8. **Audio retention boundary.** Member audio and synthesized lines
   are not persisted, cached, logged, sent to analytics or included
   in crash reports. Approved product recordings, public weights
   and voice assets are separate and may be stored only under their
   applicable delivery, integrity and privacy rules. Retained text
   follows ADR-0003 and the product record rules.

## Amendment (2026-11-13): the server's safety mark

The product chat service marks safety deltas and replacements. The
core propagates the mark to affected sentences and selects approved
recording, platform or captions; the app does not infer safety from
the wording or choose a generated source. Deploy the server mark
before or with any release that speaks June, without removing the
offline crisis path. Packs without approved recipes are ineligible.
See [the safety wire contract](../../wiki/Voice.md#safety-replies-the-servers-mark).

## Amendment (2026-11-13): the engines, after the listening test

The founder selected Pocket TTS for the local engine; the November 21
test confirmed `june-pocket@1`. Chatterbox was originally reserved for
server speech, but June's server deployment was deferred November 21.
Different engine voices remain distinct until a same-speaker test
passes. No clipped endings: the engine and player preserve the last
sound before the mic reopens. English first; French uses the platform
voice or captions until an approved native French open voice and
language-specific timing/pronunciation are ready. The engine pins,
licenses and measurements are retained in the
[voice history](../../validation/0004-voice-history.md#amendment-2026-11-13-the-engines-after-the-listening-test).

## Amendment (2026-11-14): the CPU pins belong to `local-voice` builds only

Do not raise the CPU baseline of an entire product to optimize an
optional engine. Release/Wear/Invest builds must not inherit local
voice pins. A compatible release strategy remains open: runtime
dispatch, baseline-compatible core with explicit device qualification,
or separately loaded engine artifact. November 21 disassembly showed
the optimized instructions can escape the engine in a whole-library
release build. The release guard remains in force until the safe
strategy is approved and verified. Detailed disassembly and CPU
evidence: [voice history](../../validation/0004-voice-history.md#amendment-2026-11-14-the-cpu-pins-belong-to-local-voice-builds-only).

## Amendment (2026-11-14): how June's files reach a phone

**Accepted November 21.** The engine itself never downloads. Android
release delivery uses opt-in, on-demand Play packs (model and voice
separate); iOS store delivery remains to be verified. Show download
size, prefer Wi-Fi, let the user remove the files, verify every file
against its compiled approved recipe before loading, and refuse
tampered files or manifests. The platform plugin delivers the folder.
The user choice is device-local, off by default. The bundled approved
recorded pack is separate. No unapproved third-party or server-supplied
native release download route; debug USB copy remains development only.
Without qualifying delivery and release engine, June is unavailable.
Public model sharing under [ADR-0030](0030-shared-model-store.md)
does not itself authorize distributing donor voice assets across apps.
The browser-specific amendment below is a narrow delivery exception.

## Amendment (2026-11-14, second review): the engine's own gate, and one voice per call stands

The engine must pre-check the actual prepared sentence against its
token/frame budget before generation. A refusal uses captions, never
another ordinary voice in the same call (founder reaffirmed).
Budget measurements and implementation details are preserved in
[voice history](../../validation/0004-voice-history.md#amendment-2026-11-14-second-review-the-engines-own-gate-and-one-voice-per-call-stands).

## Options considered

### Option A: Server first, hard-coded (the plan as first written)

Rejected: tied the playback contract to a network source and left
voice identity implicit.

### Option B: A typed source with a reserved device slot, one exact contract (chosen)

Proposed architecture: a portable voice identity/source contract,
one playback path, heavy engines isolated. Supports the subsequent
local-first choice without a new playback design.

### Option C: Build June on the device now

The later founder decision selects local June; preserve Option B's
source-independent architecture and all release gates.

## Trade-off analysis

Local speech reduces network disclosure and dependency, but device
capability, asset size, licensing and performance vary. The shared
contract costs some core/binding complexity in exchange for a stable
interface and consistent safety. No benchmark is a universal
compatibility guarantee.

## Consequences

- One core source/voice contract and a common exact playback path.
  Only platform speech contributes to its learned pace.
- Preserve bilingual disclosure that the voice is synthetic; a
  watermark is not a substitute for visible disclosure.
- Donor permission, withdrawal, voice version retirement, licensing
  and applicable privacy review remain explicit shipment gates.
- Device availability and capabilities must be truthful; a qualified
  fallback is a different call voice, not a mid-call replacement.

## Rules for code (binding once accepted)

Decisions 1–8 are proposed except for the explicitly accepted
amendments. Keep existing safety, release and privacy controls;
do not weaken them on the basis of a proposal. Test the exact part
contract, recipe integrity, safety mark propagation, no mid-call
voice substitution, engine refusal and feature isolation. Keep
both binding surfaces and the wiki synchronized.

## Open questions

1. Close the native release CPU compatibility strategy and prove it
   on supported physical hardware; no general native release approval
   is implied by Android pack implementation.
2. Choose and approve a native French open voice and its phonetics.
3. Decide whether to add a synthetic watermark beyond disclosure.
4. Obtain the donor policy/consent and withdrawal answer and privacy
   review before shipping June; establish recurring withdrawal checks.
   See [privacy review](../../drafts/privacy-june-voice.md). Preserve
   the historical request to Kyutai and listening/consent verification
   in the evidence record.
5. Verify download ceiling, iOS delivery and platform-specific
   compatibility; any separate app group must be confined to
   Wellness. Resolve remaining browser performance gates.
6. Full acceptance of this ADR and any new server speech route remain
   separate decisions; resolve external speech routing with ADR-0001.

## Action items

Verify backward-compatible tracks, language/source compatibility,
recorded safety playback, source refusal, engine integrity, build
isolation, and actual native/browser performance. Keep the existing
implementation and outstanding proof in the [voice history](../../validation/0004-voice-history.md).
Do not claim release or donor clearance from a compile or a listening test.

## Amendment (2026-11-21): the listening test, and June on every phone

The founder chose Pocket TTS in the recorded blind comparison and
directed local June, not a voice server. That is the product direction,
not a claim all hardware can run the engine. Where a phone does not
qualify, select its non-network woman's voice or captions at call start.
The server source remains reserved for a separate future decision.

## Amendment (2026-11-21): June ships on Android

The heading records the Android implementation milestone, not a
production release. On-demand model and voice packs and the app/plugin
delivery surface were implemented; release builds still exclude the
engine under the CPU gate. Mobile-data confirmation is through the
store; final eligibility may be decided after download/warmup and
the member can remove the packs. First-call offer, captions-only
setting, license screen, iOS and actual release proof remain open as
recorded. See [Android evidence](../../validation/0004-voice-history.md#amendment-2026-11-21-june-ships-on-android).

## Amendment (2026-11-22): June in the browser

The founder requested web parity. The browser uses a separate
feature-gated worker adapter with the same approved model, seed,
speech-part and preflight rules. It may fetch public pinned upstream
weights from the recorded Hugging Face source and the approved
voice/config/tokenizer files from the product origin, only on the
member's choice and with integrity checks before load. This is not
authorization for arbitrary external native downloads or for sending
member audio/text to that model host. The core decides eligibility
using capability and measured warmup; slower browsers choose
platform speech or captions at call start. Retain the browser's
matching preflight and feature-isolation checks. Threaded and
WebGPU routes remain open, not approved replacements.
[Browser evidence](../../validation/0004-voice-history.md#amendment-2026-11-22-june-in-the-browser).
