# Draft: separate accounts, in each product's privacy notice

**Status:** draft for the founder and for legal review, 2026-11-11.
**For:** [ADR-0046](../adr/0046-identity-privacy-security.md); original
action item 5 in [archived ADR-0002](../archive/adr/0002-identity-and-cross-domain-memory.md) ("say plainly that accounts are separate per product and
that nothing moves between them unless the member sends it"), now that
carrying a memory is built ([Carrying memories](../wiki/Carrying-Memories.md)).
**Not legal advice.** Action item 6 (legal review of decision 6 and of the
carried copy under Law 25) comes before any of this is published.
**Next review:** before any notice text is published or treated as legally reviewed.

**Reconciliation before publication (2026-12-29):** the sample notice text below is retained as a historical drafting input, not approved copy. Check current product names, actual notice locations, accountless modes, the Personnel/Carrières shared account boundary in [ADR-0051](../adr/0051-hr-careers.md), organization record retention, current share targets and the [public-model sharing exception](privacy-shared-models.md). In particular, “nothing moves” and account deletion statements must not imply no public model metadata crosses apps, immediate remote erasure, or deletion of an independently kept copy. Use the [current sharing implementation](../wiki/Carrying-Memories.md) for factual checks.

The text goes into each product's own notice, in that product's repo. It
promises only what the code and ADR-0002 hold today, and says decision 6
plainly instead of implying more. French is [FR self-authored], hedge for
hedge with the English.

## Dutiva Invest

**Where:** the Invest repo, `src/app/Legal.tsx`, a second paragraph after
`privacyBody` (or a new `accountsBody` shown under it), and the native
apps' privacy link once they have one. Invest's catalogue uses straight
apostrophes; keep its style when pasting.

**EN**

> Your Dutiva Invest account is separate from every other Dutiva
> product. Each product has its own account, servers and data, and Dutiva
> does not link or combine them: not by your email address, a device
> identifier, or anything derived from them. If you use the same email
> address in two products, each product has it, but the accounts are not
> connected. Nothing moves from Invest to another Dutiva app unless you
> send it yourself: one memory at a time, as plain text, through your
> device's share sheet. The other app shows you the words and asks before
> keeping a copy. A copy carries no link back to where it came from, and
> changing or deleting one never changes the other. Deleting your Invest
> account deletes only your Invest account and data.

**FR**

> Votre compte Dutiva Invest est distinct de tout autre produit Dutiva.
> Chaque produit a son propre compte, ses propres serveurs et ses propres
> données, et Dutiva ne les relie ni ne les combine : ni par votre adresse
> courriel, ni par un identifiant d'appareil, ni par quoi que ce soit qui
> en est dérivé. Si vous utilisez la même adresse courriel dans deux
> produits, chacun la détient, mais les comptes ne sont pas reliés. Rien
> ne passe d'Invest à une autre application Dutiva à moins que vous ne
> l'envoyiez vous-même : un souvenir à la fois, en texte brut, par le menu
> de partage de votre appareil. L'autre application vous montre les mots
> et vous demande avant d'en garder une copie. Une copie ne garde aucun
> lien avec sa provenance, et modifier ou supprimer l'une ne change jamais
> l'autre. Supprimer votre compte Invest supprime seulement votre compte
> et vos données Invest.

## Dutiva Wellness

**Where:** the Wellness notice, section 4 "Your data", as a new paragraph
before the one pointing to the Privacy policy. Today that notice lives in
Dutiva Web's legacy portal (`src/features/health/portal/healthWellnessNotice.ts`
in the HR repo, served at `dutiva.ca/wellness/legal/wellness`); at the
cutover it moves to the Wellness repo, and this paragraph goes with it.
The standalone site's waitlist notice (`src/i18n/messages/privacy.ts`)
needs no change: it covers no account.

**EN**

> Your Dutiva Wellness account is separate from every other Dutiva
> product, including Dutiva's HR product. Each product has its own
> account, servers and data, and Dutiva does not link or combine them:
> not by your email address, a device identifier, or anything derived
> from them. If you use the same email address in two products, each
> product has it, but the accounts are not connected. An organization that
> sponsors your access never sees your individual check-ins, habits,
> journal entries or conversations. Nothing moves from Dutiva Wellness to
> another Dutiva app unless you send it yourself: one memory at a time, as
> plain text, through your device's share sheet. The other app shows you
> the words and asks before keeping a copy. Dutiva's HR product never
> receives anything sent this way. A copy carries no link back to where it
> came from, and changing or deleting one never changes the other.
> Deleting your Dutiva Wellness account deletes only your Dutiva Wellness
> account and data.

**FR**

> Votre compte Dutiva Mieux-être est distinct de tout autre produit
> Dutiva, y compris le produit RH de Dutiva. Chaque produit a son propre
> compte, ses propres serveurs et ses propres données, et Dutiva ne les
> relie ni ne les combine : ni par votre adresse courriel, ni par un
> identifiant d’appareil, ni par quoi que ce soit qui en est dérivé. Si
> vous utilisez la même adresse courriel dans deux produits, chacun la
> détient, mais les comptes ne sont pas reliés. Une organisation qui
> parraine votre accès ne voit jamais vos propres points du jour,
> habitudes, entrées de journal ni discussions. Rien ne passe de
> Dutiva Mieux-être à une autre application Dutiva à moins que vous ne
> l’envoyiez vous-même : un souvenir à la fois, en texte brut, par le menu
> de partage de votre appareil. L’autre application vous montre les mots
> et vous demande avant d’en garder une copie. Le produit RH de Dutiva ne
> reçoit jamais rien envoyé de cette façon. Une copie ne garde aucun lien
> avec sa provenance, et modifier ou supprimer l’une ne change jamais
> l’autre. Supprimer votre compte Dutiva Mieux-être supprime seulement
> votre compte et vos données Dutiva Mieux-être.

## What each sentence rests on

| Sentence | Source |
|---|---|
| Separate account, servers and data per product | ADR-0002 decision 1; one Supabase project per product |
| Not linked or combined, by email, device id or derived key | Decision 2 and its rules for code (no cross-project query, no shared service key, no identifier stable across products) |
| The same email in two products | Decision 6, said plainly as the ADR asks |
| A sponsor never sees individual check-ins, habits, journal entries | Wellness `docs/CANONICAL_FACTS.md` ("Confirmed with the founder"); the notice's "readable only by you". "Conversations" is added here: chat messages are in the same owner-only tables |
| One memory at a time, plain text, the share sheet; shown and kept only with consent | Decision 3; `carry_text` and `keep_carried` in the core; each app's receive screen |
| No link back; changing one never changes the other | Decision 3 ("a copy, not a link"; `provenance = []`) |
| The HR product never receives anything sent this way | Decision 4 and answered question 3; Dutiva Web declares no share target |
| Deleting deletes only this product | Decision 1 and the rules for code; each product's own erasure (`portal-account` for Wellness) |

## For legal review

1. **Decision 6.** The notices say the same email in two products is held
   by each, unconnected. Is that disclosure enough under Law 25 and
   PIPEDA, given that Dutiva as one company could in principle see both?
2. **The carried copy.** Each copy is the member's own act, shown in full
   before it leaves and before it is kept. Does that need more than this
   paragraph (for example, a line in the app at the moment of sending),
   given that Wellness information is sensitive?
3. **"Conversations".** The Wellness sentence adds conversations to the
   fact sheet's list of what a sponsor never sees. Confirm, and update
   `CANONICAL_FACTS.md` to match if so.
4. **Dutiva's Privacy policy.** The Wellness notice points to a Privacy
   policy that "describes how personal information is collected, used,
   and retained across Dutiva services". Check that it does not imply a
   shared account or shared data across products, and that each product's
   notice stays true on its own (ADR-0002, Consequences).
5. **App stores.** The stores' privacy labels (Apple's privacy details,
   Google Play's data safety form) should say the same: no data shared
   with Dutiva's other apps.
