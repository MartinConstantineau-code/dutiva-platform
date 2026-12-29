# Draft: shared model files, in each product's privacy notice

**Status:** draft for the founder and for legal review, 2026-11-25.
**For:** [ADR-0047](../adr/0047-ai-speech-autonomy.md), succeeding
[archived ADR-0030](../archive/adr/0030-shared-model-store.md) — one copy of each
model on a device, shared by every Dutiva app. The privacy consequence
the ADR names: an app can learn that another Dutiva app downloaded a
model on this device. The notice should say that plainly, say what never
moves, and point to the switch.
**Not legal advice.** Legal review of the carried copy under Law 25
([privacy-separate-accounts](privacy-separate-accounts.md)) covers this
in the same pass before any of it is published.
**Next review:** before any notice text is published or treated as legally reviewed.

**Reconciliation before publication (2026-12-29):** retain the proposed wording below for review, not as current verified release copy. [The shared model implementation](../wiki/Memory-and-AI.md#on-the-device) describes pinned files, participating apps, validation markers, platform differences and the off switch. The shared manifest contains model/app usage information, not private conversations or accounts; disclosure must address that metadata. Confirm exact switch text, product names and actual distribution on each platform before publishing. June's Play asset packs are outside this shared store.

The text goes into each product's own notice, in that product's repo. It
promises only what the code holds today: the store carries pinned public
model files only — Gemma's builds and the ear's speech models — and every
app checks a file's SHA-256 before loading it. French is
[FR self-authored], hedge for hedge with the English. Each paragraph
names that product's own screen; the switch words are the ones the
screens ship.

## Dutiva Invest

**Where:** the Invest repo, `src/app/Legal.tsx`, after the separate
accounts paragraph, and the native app's privacy link once it has one.
Invest's catalogue uses straight apostrophes; keep its style when
pasting.

**EN**

> If you use more than one Dutiva app on this device, a model file one
> app downloads — an open model such as Google's Gemma, or a speech
> model — may be kept once and shared with your other Dutiva apps, so it
> is not downloaded again. These are public files; each app checks the
> file's hash before using it. Sharing them lets one app learn that
> another Dutiva app on this device downloaded a model. Nothing else
> moves between the apps this way: no conversation, key, account, or
> anything about you. "Share downloaded models with my other Dutiva
> apps" on the "Where Tally thinks" screen turns this off; it is on by
> default.

**FR**

> Si vous utilisez plus d'une application Dutiva sur cet appareil, un
> fichier de modèle téléchargé par une application — un modèle ouvert
> comme Gemma de Google, ou un modèle vocal — peut être conservé une
> seule fois et partagé avec vos autres applications Dutiva, sans être
> téléchargé de nouveau. Ce sont des fichiers publics; chaque
> application vérifie l'empreinte du fichier avant de l'utiliser. Ce
> partage permet à une application d'apprendre qu'une autre application
> Dutiva sur cet appareil a téléchargé un modèle. Rien d'autre ne passe
> entre les applications de cette façon : aucune conversation, clé,
> compte, ni rien à votre sujet. « Partager les modèles téléchargés avec
> mes autres applications Dutiva » sur l'écran « Où Tally réfléchit »
> désactive ce partage; il est activé par défaut.

## Dutiva Wellness

**Where:** the Wellness repo's privacy page (`docs/CANONICAL_FACTS.md`
governs the claims), and the member app's privacy link.

**EN**

> If you use more than one Dutiva app on this device, a model file one
> app downloads — an open model such as Google's Gemma, or a speech
> model — may be kept once and shared with your other Dutiva apps, so it
> is not downloaded again. These are public files; each app checks the
> file's hash before using it. Sharing them lets one app learn that
> another Dutiva app on this device downloaded a model. Nothing else
> moves between the apps this way: no conversation, key, account, or
> anything about you. "Share downloaded models with my other Dutiva
> apps" on the "Where Mira thinks" screen turns this off; it is on by
> default.

**FR**

> Si vous utilisez plus d'une application Dutiva sur cet appareil, un
> fichier de modèle téléchargé par une application — un modèle ouvert
> comme Gemma de Google, ou un modèle vocal — peut être conservé une
> seule fois et partagé avec vos autres applications Dutiva, sans être
> téléchargé de nouveau. Ce sont des fichiers publics; chaque
> application vérifie l'empreinte du fichier avant de l'utiliser. Ce
> partage permet à une application d'apprendre qu'une autre application
> Dutiva sur cet appareil a téléchargé un modèle. Rien d'autre ne passe
> entre les applications de cette façon : aucune conversation, clé,
> compte, ni rien à votre sujet. « Partager les modèles téléchargés avec
> mes autres applications Dutiva » sur l'écran « Où Mira réfléchit »
> désactive ce partage; il est activé par défaut.

## HR, Careers and later products

The same paragraph, with that product's assistant and screen name, once
its assistant offers a model on the device. Nothing in the store depends
on the product, so no wording beyond the name should differ.
