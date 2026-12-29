# Wellness app: Mira and member data

Santé offers choices about Mira and processing of your information. The details below describe the settings and provider behavior; they do not authorize new processing. See [Memory and AI](Memory-and-AI.md).

## More technical details

## Contents

- [Mira & your data](#mira--your-data)
  - [Her voice: the member's own provider](#her-voice-the-members-own-provider)
  - [Own server at boot](#own-server-at-boot)

## Mira & your data

Mira's own voice (June on the phone from Google Play's packs, ADR-0047,
`june_setup.dart`), added 2026-11-21, is offered only where the phone can
run it, downloads once with its size shown, and has Remove.

[ADR-0047](../adr/0047-ai-speech-autonomy.md). One row on You
("Mira & your data", under the preferences, above Your data; not in the
preview) opens a calm screen of two choices, each a set of large
selectable cards (`ChoiceCard`: an icon in a soft circle, a title, one
plain line, a state chip, and for the chosen one the accent border and a
check, so the choice reads without colour). Nothing technical shows on
it: addresses, tokens and keys sit under "Advanced" on the pages it
opens.

- **Where Mira thinks** ([ADR-0047](../adr/0047-ai-speech-autonomy.md)).
  One card names where she thinks now ("Dutiva's cloud", "Mira thinks on
  this device", or "Your own model" with its name) with "On", or "Invite
  only" when the server's `cloud_ai_access` says no (ADR-0049), with a
  gentle line that a model of the member's own still works; unknown
  (offline) shows nothing rather than guess. It opens the shared "Where
  Mira thinks" screen (`mira_thinks.dart`: `dutiva_device_ai`'s
  `WhereItThinks` in Wellness's words, `WellnessThinks`), the same screen
  Invest's Tally has:
  - three choices: Dutiva's cloud, this device, your own model;
  - **this device:** the platform's own model (Gemini Nano, Apple's,
    Chrome's: "Get" it where it can be fetched), else Gemma 4 E2B,
    "Download Gemma 4 E2B (2.6 GB)" (2.0 GB in a browser), Wi-Fi only on
    a phone, its progress, Stop, and Remove (asked first); once it can
    answer, Mira thinks there;
  - **your own model:** "Find it for me" tries the core's
    `own_model_suggestions` and names what it found; the found models
    as chips; under a folded "Advanced", the address (`http` only on
    this computer or the home network, `https` for a provider), the key
    or token (obscured, never filled back; empty keeps a kept one) and
    the model's name. A plain note says a cloud provider receives what
    the member says, under its terms; "Use this model" keeps it and
    switches; "Forget this model" asks first (an adaptive dialog:
    Cancel, keep the conversations, or delete them too:
    `clear_own_model(forget_talks)`).
  Back on Mira & your data after a change, Mira's conversations are the
  new mind's and a line says so.
- **A turn on this device** (`mira_device.dart`): the core builds it
  (`assistant_turn`, after the crisis check, filing the member's words),
  `dutiva_device_ai` streams the engine's words into her bubble as they
  come, and the core files the whole reply (`assistant_answer`); a model
  that can't answer gives the words back to the composer; Stop keeps
  what had arrived. A crisis turn never reaches the model: the core files
  the fixed reply and the 9-8-8 card shows. Her greeting on Today and the
  Sunday letter are asked of the same model (`assistant_ask`).
- **Where your words are kept.** Three cards: "Synced with Dutiva" (the
  default), "This device only" (asked first in the adaptive confirm, then
  `set_storage_mode('device')`; the card links to Your data for the copy
  that is the member's backup; back to synced asks nothing), and "Your
  own server", which opens a sheet (a dialog from 840): paste the connect
  link (`https://…/app/?server=…&key=…`) and the address and public key
  fill themselves under "Advanced"; "Connect" keeps them and opens the
  app again. "Back to Dutiva's server" asks first, then does the same.
- **Mira.** On her own model her header says "On your computer ·
  <model>" under her presence line, on this device "Mira thinks on this
  device", and the photo button is gone (a local model reads none; the
  core refuses `local_no_photos`).
  Switching minds reloads her conversation (`MiraConversation.brainChanged`):
  the core answers every Mira call from the mind chosen, so the threads
  shown are that mind's. A model's failures read in plain words
  (`miraFailure`: not answering, a missing model, a token needed).
  The crisis path is unchanged.

### Her voice: the member's own provider

A third section on Mira & your data, **Her voice**
([ADR-0047](../adr/0047-ai-speech-autonomy.md)), with one card that opens
`OwnVoiceScreen` (`own_voice_setup.dart`): presets for OpenRouter,
OpenAI and "On my computer" (Kokoro's usual address, which speaks but
doesn't listen) fill the address and models; the member's key is typed
once, saved into the vault and never shown again ("A key is kept");
after saving, the line naming where speech goes, then two switches,
"Mira speaks with this voice" and "Mira listens through this service"
(each off without its model), and "Forget this service" after a
confirm. A switch asks the core again where speech goes
(`Speech.refresh`). The card says "Through {host}" once kept. A call in
the member's voice goes through `serverSpeech` with `own@1`
(`core.ownSpeech`, one part per sentence). 3 tests (`own_voice_test.dart`).

### Own server at boot

The member's own server is kept in the plain preferences
(`wellness.server_url`, `wellness.server_key`; `Prefs.ownServer`), since
the app needs it before any vault opens. `main.dart` and the background
sync open the core against it when both are set (`serverFor`), and
against the build's `SUPABASE_URL` and key otherwise. Each server keeps
its own vault, so records never mix: on a device the file is
`wellness.db` for Dutiva's and `wellness-<host>-<tag>.db` for another
(the tag is eight hex digits of the address); in the browser the vault
is `dutivaVault('wellness')` or `dutivaVault('wellness-<tag>')`, each
with its own window lock. Switching servers saves the preferences, then
`AppRestart` opens the app again: a new tree and a new boot on a device,
a page reload on the web. The vault for the new server starts signed
out, and sign-in shows one quiet line, "Signing in to your own server:
<host>", with "Use Dutiva's server". A connect link opened as the web
app's own address is offered in a confirm ("Connect to this server?"),
never applied unasked, and dropped from the address bar either way; a
server that isn't `https` is refused.
