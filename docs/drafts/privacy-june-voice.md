# Privacy review: June, Mira's donated voice (draft)

**Status:** draft for a privacy advisor or lawyer, 2026-11-14. It is a
reading of the documents and the code, not legal advice. Nothing here
is decided until the founder and counsel agree.
**Covers:** June on the member's own device (`june-pocket@1`, Pocket
TTS), Wellness only, English only. The server voice (Chatterbox) is
noted where it would change the answer; it isn't built.
**Decisions it serves:** [ADR-0047](../adr/0047-ai-speech-autonomy.md);
original open question 4 in [archived ADR-0004](../archive/adr/0004-voice-sources.md)
and its [store delivery amendment](../archive/adr/0004-voice-sources.md#amendment-2026-11-14-how-junes-files-reach-a-phone).
**Next review:** before any publication, launch copy or reliance on the draft as legal/privacy approval.

**Reconciliation before publication (2026-12-29):** the November review below is dated evidence and working analysis, not a new legal assessment. [ADR-0047](../adr/0047-ai-speech-autonomy.md) and [the current voice reference](../wiki/Voice.md) distinguish the approved local June direction from the reserved server speech interface. Donor withdrawal, applicable terms, acceptable-use policy, counsel review, actual distribution and release evidence still need confirmation. The current repository review did not re-check Kyutai's documents or the founder's correspondence.

## 1. What June is

June's voice comes from one real person: an anonymous donor to
Kyutai's voice donations dataset (`kyutai/tts-voices`,
`voice-donations/3973_enhanced.wav`). The donor recorded a clip and gave
it to Kyutai. Kyutai publishes the clip under CC0.

Dutiva turns that clip into a small "voice state" once, on a
developer's machine. The app then speaks any sentence in that voice on
the member's phone.

## What Kyutai's documents say

Read on 2026-11-14: the donation project's Privacy Policy ("v1",
undated) and its Terms of Use (effective 26 June 2025), both on
kyutai.org, linked from unmute.sh/voice-donation. Paraphrased, with
their section numbers:

- **What donors agreed to.**
  - Donors gave express consent to two purposes: training Kyutai's TTS
    models and making them public; and releasing an open dataset of
    their recordings and voice embeddings (Privacy Policy §§2 and 4).
  - Donors licensed the contribution so that anyone may download,
    modify and use it for any purpose, commercial or not, subject to
    Kyutai's Acceptable Use Policy (Terms §5, the licence; CC0 named as
    the example).
  - Donors were told plainly that others may replicate their voice and
    make it say things they never said, and they accepted that
    (Privacy Policy, introduction; Terms §7). Donors are 18 or older
    (Terms §6).
- **What the voice data is.** Kyutai treats the recording, the voice
  embedding and any synthetic recording as the donor's personal data.
  It says an embedding captures the voice's distinctive
  characteristics and can be used to identify, mimic or tell speakers
  apart (Privacy Policy §3). It doesn't call any of it biometric or
  special-category data.
- **Our role.** Anyone using the dataset is a separate, independent
  controller. Kyutai takes no responsibility for their processing
  (Privacy Policy §6). Users must process the data under every
  applicable data protection and privacy law (Privacy Policy §7, Terms
  §7), including when they take it outside the EU.
- **The Acceptable Use Policy.** It is referred to several times. The
  Privacy Policy says it forbids using a donor's voice in any unlawful
  way. It also obliges users to review the dataset's updates regularly,
  to spot withdrawals and deletion requests (§8). Neither document
  links to it or gives its text. It still isn't found published.
- **Withdrawal.**
  - A donor may withdraw at any time, by email to unmute@kyutai.org.
  - Kyutai then deletes the donor from its own database, and from the
    published datasets on Hugging Face and Freesound, on a best-effort
    basis.
  - Kyutai says it can't guarantee that earlier users stop. There is no
    notice to users and no deadline: a user learns of a withdrawal only
    by watching the dataset (Privacy Policy §8).
- **Retention.** Kyutai keeps the data for as long as the dataset is
  public, and its own records for 15 years (Privacy Policy §5).
- **Law.** The donor's terms are governed by French law, with the
  courts of Paris (Terms §9).

**Not addressed:** wellness or health uses, named characters,
impersonation as such, a rule against re-identifying donors (donors are
only asked not to say anything that identifies them, Terms §4), and the
Acceptable Use Policy's own text.

## 2. What we hold, where, and for how long

| Item | What it is | Personal data? | Where it is | How long |
|---|---|---|---|---|
| The donor's clip | A recording of the donor's voice | Yes: the donor's voice | The founder's computer only, as far as checked on 2026-11-14: the Hugging Face download cache (`.cache/huggingface/hub/models--kyutai--tts-voices`). Not in the repo, not in the app, not on a server today. The listening-test kits may hold more copies | Until a decision below; see section 7 |
| The voice state (`june-pocket.safetensors`, 512 KB) | Numbers computed from the clip that make the model speak like the donor | Likely yes: derived from the donor's voice, and it reproduces it | In the voice pack, on every member's phone that turns June on | Until the member removes it, uninstalls the app, or we retire the voice |
| The model (`model.safetensors`, 219 MB) | Kyutai's Pocket TTS weights, with the voice-cloning encoder zeroed | No | In the model pack, on the same phones | As the voice state |
| The recipe (`approved.rs`, `june-pocket@1.recipe.json`) | Hashes, the clip's source and revision, settings | It names the donor's dataset entry (`3973`), which is public | In the code | As long as the voice is approved |
| What June says | Audio generated on the phone, sentence by sentence | Not the donor's recording, but in the donor's voice | Memory only. Never written to disk, logs, crash reports or analytics (ADR-0004, decision 8) | Seconds: it is played and dropped |

What the app **cannot** do: clone anyone. The shipped model is
Kyutai's "without voice cloning" variant (`docs/NOTICES.md`), so the
app has no way to turn a member's voice, or anyone else's, into a new
voice. The member's own speech is handled by the separate listening
path (ADR-0003) and never reaches June.

## 3. Members: what changes for them

**On the device, nothing new leaves the phone.** The reply text Mira
already received is turned into sound locally. No new data goes to
Dutiva, Kyutai or anyone else.

**The download.** Under the proposed delivery amendment, the packs come
from Google Play, the store that installed the app. Play already knows
the member's account as the installer. The request carries nothing
from Dutiva: no member id, no Wellness data. Members choose to
download; the default is off.

**Later, the server voice.** If Mira's voice ever comes from Dutiva's
server, her reply text goes to a host in Canada for synthesis. That
host is a processor for Wellness. That path needs its own review before
it ships: the host, its contract, and the consent wording.

## 4. The donor: the questions that matter

### 4.1 Is the donor's voice personal data for us?

Probably yes. A voice can identify a person, and the voice state lets
anyone reproduce it. Kyutai's own policy treats the embedding as the
donor's personal data, one that can identify the speaker. The donor is anonymous to us (only an id, 3973),
but anonymity to us may not be enough if the voice itself can identify
them to people who know them.

Is it **biometric** data, a special category? Under the GDPR (Article
9), biometric data is special category when it is processed to
uniquely identify someone. We never identify anyone with it; we only
use the voice to speak. So a reasonable reading is: personal data, not
special category. **For counsel to confirm.**

### 4.2 Which law applies?

- **Canada.** Dutiva is Canadian. PIPEDA applies to commercial use, and
  Quebec's Law 25 for Quebec members. Quebec also requires
  declaring biometric databases to its privacy regulator, the
  Commission d'accès à l'information. **For counsel:** does that cover
  a voice state used only to speak, and not to identify?
- **GDPR.** Kyutai is in France, and the donor may be in Europe.
  Kyutai's Privacy Policy treats every user of the dataset as an
  independent controller of the donor's voice data. Whether the GDPR
  reaches Dutiva directly, a Canadian company not offering services in
  the EU, is a separate question. **For counsel:** whether we are a
  controller under the GDPR, and if so what that requires (a record of
  processing, a lawful basis, a representative in the EU).

### 4.3 What is our lawful basis?

The donor gave express consent to Kyutai, and Kyutai's documents now
answer most of what was open (see "What Kyutai's documents say"):
- **Commercial use, by anyone: covered.** The licence lets anyone use
  the contribution for any purpose, commercial or not, subject to the
  Acceptable Use Policy.
- **Cloning: covered.** Donors were warned that others may replicate
  their voice to say things they never said, and they accepted it.
  The bundle's claim that the clip opens with the donor's consent to
  cloning still hasn't been confirmed by listening; it now matters
  less.
- **Still open:**
  - The Acceptable Use Policy's text, which the licence is subject to.
  - Whether Kyutai's consent covers our own processing, or whether we
    need our own basis as an independent controller. Kyutai's consent
    was given to Kyutai, for Kyutai's purposes. A reasonable reading is
    that we need our own basis, such as legitimate interest, informed
    by what the donor accepted. **For counsel.**
  - Whether a donor's general acceptance fits a named assistant in a
    wellness app. Nothing forbids it; the donor never specifically
    agreed to it.

The founder asked Kyutai on 2026-11-14 for their Acceptable Use Policy,
how a donor's withdrawal reaches dataset users, and what the donor
agreed to. The published documents answer the last two in part; no
reply yet, and the Acceptable Use Policy is still missing. **June
doesn't ship before the answer.**

### 4.4 CC0 doesn't settle this

CC0 waives copyright. It doesn't waive the donor's data-protection
rights, or any right in their own voice and likeness. Quebec's Civil
Code protects a person's voice as part of their image and privacy
(articles 35 and 36). **For counsel:** whether that reaches an
anonymous donor's voice used under their consent to Kyutai.

## 5. If the donor withdraws

This is the case we must be ready for before shipping.

1. **Finding out.** Kyutai sends no notice: users must watch the
   dataset's updates, and the Acceptable Use Policy obliges them to
   (Privacy Policy §8). So we need a scheduled check of
   `kyutai/tts-voices`, by a named person: the clip still there, and no
   newer revision that removes or changes it. Weekly is a safe start,
   since "regularly" isn't defined. The check could be automated: a job
   that compares the latest revision with the pinned one and alerts
   when the clip changes or disappears.
2. **Stopping new installs.** Remove the voice pack from the Play
   release. New members can no longer get June.
3. **Stopping existing phones.** An app update that withdraws
   `june-pocket@1` from `approved.rs`. The engine then refuses the pack
   on its hash check, and the plan falls back to the phone's own voice.
   The app doesn't yet delete a refused pack: that step is to build,
   with the store delivery. A phone that never updates keeps the files
   until it does.
4. **Our own copies.** Delete the clip from the founder's computer and
   any backups. Delete the voice state from every build output.
5. **Telling members.** One line in the app: Mira's voice has changed,
   and why, without naming the donor.

Open: **how fast is fast enough?** A target, for example 30 days from
the notice to a release, should be agreed with counsel.

## 6. Being honest with members

- **Mira's voice is synthetic, and members should be told.** The app
  shows "Software, not a therapist" today. There is no line yet saying
  her voice is synthetic, or that it's based on a real person's donated
  voice. ADR-0004 assumes such a disclosure, visible whichever source
  speaks. **A gap to close before June ships:** a bilingual `Msg`,
  shown in the voice settings and on the call screen.
- **The credit.** Pocket TTS is credited (CC BY 4.0) on the Licences
  screen (`docs/NOTICES.md`).
- **No watermark** is planned for June on the device. Pocket TTS adds
  none. ADR-0004 keeps the disclosure from ever depending on a
  watermark; open question 3 asks whether one is needed anyway.

## 7. Recommendations

1. **Wait for Kyutai's answer,** above all the Acceptable Use Policy's
   text, before any release with June.
2. **Get counsel's view** on sections 4.1, 4.2 and 4.4, in that order.
3. **Keep the clip in one place.** The app doesn't need it: only the
   voice state ships. Keep one copy, with its hash, in a controlled
   location, and delete the stray copies once the listening tests are
   done. Keep it only while it's still needed (for the server voice,
   or for regenerating the voice state).
4. **Write the withdrawal runbook** (section 5) into the repo, and
   name who runs the monthly check.
5. **Add the synthetic-voice disclosure** (section 6) before release.
6. **Record the processing** in Wellness's record of processing
   activities, whatever the GDPR answer: what, why, where, how long.
7. **Review the server voice separately** when it's built.

## 8. Questions for counsel

1. Is the voice state personal data, and is it biometric (special
   category) when used only to speak?
2. Does Quebec's biometric database declaration apply?
3. Are we a controller under the GDPR for the donor's data?
4. Kyutai's donors consented to Kyutai, and licensed any use subject
   to the Acceptable Use Policy. As an independent controller, can we
   rely on that, or do we need our own basis (legitimate interest)?
5. Does Quebec's protection of a person's voice reach an anonymous
   donor's voice used this way?
6. What withdrawal timeline is reasonable?
7. Is the planned disclosure enough, or is a watermark expected?
