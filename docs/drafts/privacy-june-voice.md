# Privacy review: June, Mira's donated voice (draft)

**Status:** draft for a privacy advisor or lawyer, 2026-11-14. It is a
reading of the documents and the code, not legal advice. Nothing here
is decided until the founder and counsel agree.
**Covers:** June on the member's own device (`june-pocket@1`, Pocket
TTS), Wellness only, English only. The server voice (Chatterbox) is
noted where it would change the answer; it isn't built.
**Decisions it serves:** [ADR-0004](../adr/0004-voice-sources.md),
open question 4, and the [store delivery amendment](../adr/0004-voice-sources.md#amendment-2026-11-14-how-junes-files-reach-a-phone).

## 1. What June is

June's voice comes from one real person: an anonymous donor to
Kyutai's voice donations dataset (`kyutai/tts-voices`,
`voice-donations/3973_enhanced.wav`). The donor recorded a clip and gave
it to Kyutai. Kyutai publishes the clip under CC0.

Dutiva turns that clip into a small "voice state" once, on a
developer's machine. The app then speaks any sentence in that voice on
the member's phone.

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
anyone reproduce it. The donor is anonymous to us (only an id, 3973),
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

The donor gave consent to Kyutai. Three things are open:
- whether that consent covers a named assistant's voice in a
  commercial wellness app (nothing we've read forbids it; the donor
  never specifically agreed to it either);
- whether cloning was explicitly covered. The dataset bundle says the
  clip opens with the donor's consent to cloning; nobody has confirmed
  that by listening yet;
- if consent doesn't stretch that far, whether another basis works,
  such as legitimate interest under the GDPR.

The founder asked Kyutai on 2026-11-14 for their Acceptable Use Policy,
how a donor's withdrawal reaches dataset users, and what the donor
agreed to. No reply yet. **June doesn't ship before the answer.**

### 4.4 CC0 doesn't settle this

CC0 waives copyright. It doesn't waive the donor's data-protection
rights, or any right in their own voice and likeness. Quebec's Civil
Code protects a person's voice as part of their image and privacy
(articles 35 and 36). **For counsel:** whether that reaches an
anonymous donor's voice used under their consent to Kyutai.

## 5. If the donor withdraws

This is the case we must be ready for before shipping.

1. **Finding out.** We need a channel: Kyutai's answer tells us which.
   Until then, a scheduled check of the dataset (the file still there,
   at the same revision, and no withdrawal notice) every month, by a
   named person.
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

1. **Wait for Kyutai's answer** before any release with June.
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
4. Does the donor's consent to Kyutai cover this use? If not, what
   basis do we rely on?
5. Does Quebec's protection of a person's voice reach an anonymous
   donor's voice used this way?
6. What withdrawal timeline is reasonable?
7. Is the planned disclosure enough, or is a watermark expected?
