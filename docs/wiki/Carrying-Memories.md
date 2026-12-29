# Carrying a memory between apps

## Overview

Dutiva keeps private product information and permissions separate. An account is needed only for product capabilities that require it. Personnel and Carrières are the narrow HR-account exception: they have separate app vaults and candidate/employer visibility rules ([product decision](../adr/0051-hr-careers.md#5-careers-is-the-candidate-facing-app-inside-the-hr-product-boundary), [Carrières](Careers-App.md)). Sharing public model files is a different, limited mechanism described in [Memory and AI](Memory-and-AI.md#on-the-device).

You can choose to send the words of a confirmed memory from one app to another using your device’s sharing menu. Your account and the memory’s origin are not sent. A memory kept only on this device cannot be sent using this sharing action. The system sharing menu may offer apps outside Dutiva; you choose the destination. Once kept, a copy is independent, so editing or deleting either copy does not change the other. The receiving app asks you whether to keep the text, and the assistant cannot read the saved memory until you allow it. Sending works on multiple platforms; the receiving implementation described here is currently Android-only, not a promise that all apps accept shares.

[Understanding Dutiva](../README.md) · [Detailed reference index](Home.md)

## More technical details

The privacy boundary is the product, not necessarily the app: see the HR/Carrières exception above. The approved isolation rule is [ADR-0046](../adr/0046-identity-privacy-security.md).
What makes them one family is that a member can carry their own words
from one to another, one memory at a time, by their own hand, and that
it feels the same in every app. This page is how that works.

## The pieces

| Piece | Where | What it does |
|---|---|---|
| The rules | `core/dutiva-core/src/memory.rs` | `carry_text(id)`: the words of a confirmed memory not kept on this device only, and nothing else. `carried_text(raw)`: what arrived, cleaned for the member to read (line endings made plain, control characters dropped, trimmed). `keep_carried(text, kind, device_only)`: a new memory, `imported`, confirmed by that act, no provenance, no assistant consent. Both bindings ([Core](Core.md#the-core-api)). |
| The mechanism | `packages/dutiva_carry` | `carry(text)`: plain text to the operating system's share sheet (`share_plus`), with no subject, title or file. `CarryInbox`: text shared into the app, held in memory until the app shows it. Android receives through a small plugin; nothing is stored. |
| The words | `package:dutiva_l10n` (`CarryText`) | The same sentences in every app, naming this app (`{app}`), the likely destination (`{other}`) and this app's assistant (`{assistant}`). [FR self-authored]. |
| The screens | each app's `carry_screens.dart` | The send sheet and the receive screen, in that app's own design system: Wellness's paper and sage, Invest's panels and lines. |

## Sending

From a kept memory (Wellness: the send button on What Mira knows;
Invest: "Send to another app" in a memory's sheet):

1. The core gives the words, or refuses: a draft is not the member's yet,
   and a memory kept on this device only was promised never to leave it.
2. A sheet shows exactly those words, says nothing else goes with them
   (not the account, not where they came from), and names the likely
   destination ("choose Dutiva Invest next").
3. "Choose where to send" opens the system's share sheet. The member
   picks the app, or anything else the share sheet offers; Dutiva cannot
   and does not try to know which.

## Receiving

Each receiving app declares itself a share target for plain text in its own
manifest (Android: `ACTION_SEND`, `text/plain`), on a `singleTask`
activity so the share reaches the one running app rather than opening a
second one over the sender. The package declares none, so depending on
it never makes an app a receiver; Dutiva Web never declares one.

1. The plugin takes the text once and empties the intent, so a rotation
   or a return to the app never offers it again. It holds at most 20,000
   characters, in memory only.
2. The signed-in app shows it on the current tab, inside the app lock;
   shared while signed out, it waits for sign-in; if the app closes
   first, it is gone and nothing was kept.
3. The receive screen shows every word in an editable field, the kind
   where the app has kinds (Invest), "Keep on this device only", and that
   the assistant will not read it until allowed. Keep and "Let it go"
   stay in reach at the bottom, above the keyboard.
4. Only "Keep it" writes anything, through `keep_carried`. Beyond 4,000
   characters the screen says so and waits for a shorter text.

Once kept, the copy looks like any memory the member kept: no origin line
or badge. The member allows the assistant to read it there (Wellness:
the eye on What Mira knows; Invest: "Tally can read this" in its sheet).

## Platforms

- **Sending** works wherever the share sheet does: Android, iOS, macOS,
  Windows, and the web.
- **Receiving** is Android today. iOS needs a share extension (a Mac to
  build it); desktop systems have no share target for apps like these.

## Tests

- The core: what may be sent, how arriving text is cleaned, and that a
  kept copy is `imported`, confirmed, unreadable by the assistant, and
  refused when empty, too long or of an unknown kind; both bindings call
  all three.
- `dutiva_carry`: what arrives waits until taken, once.
- `dutiva_l10n`: both languages, the same placeholders, and both
  products' copy rules.
- Each app: the receive screen shows the full text and keeps nothing
  until Keep; "Let it go" keeps nothing; too long waits; a device-only
  memory has no send action; the send sheet shows the words and names the
  other app.
