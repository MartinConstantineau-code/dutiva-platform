# Brand and editorial refinement — December 2026

**Status:** implemented in the site generator; awaiting review in the
merge request, dated 2026-12-23. Follows the founder's comprehensive
brand and marketing copy refinement direction of the same day, which
superseded the morning's store-first tagline.

This document records the editorial audit, the material wording changes
and their rationale, and the items that remain founder decisions. It is
the reading companion for the merge request; the binding decisions are
amended into [ADR-0025](../archive/adr/0025-one-marketing-site.md).

## Addendum — December 24, 2026: the suite, the rows and the French-first names

Implemented in the same merge request, on the founder's direction of the day:

1. **The portfolio rows return.** The homepage presents the products as
   the previously approved rows — two groups, "For organizations" and
   "For you", which the founder approved — under the eyebrow "The Dutiva
   suite", the heading "Different needs. One standard." and the message
   "Purpose-built products. Distinct identities. Designed in Canada."
2. **Two-part product descriptions** (the founder's words): each row
   pairs a voice line ("Navigate the rules. Build the culture.") with a
   plain description ("Grounded guidance for the people who make your
   organization work."). The voice lines were written alongside the
   names and deliberately echo them ("Your voice. Amplified." for
   Communication, "Clarity for your wealth." for Investissement).
   Library's pair — "Your files. Yours alone." — is the editor's draft
   in the same voice, the one piece of copy awaiting the founder's word.
   French pairs are self-authored and marked as usual.
3. **The store strip** reads exactly "One sign-in. One store. / Access
   remains scoped by product. Private records stay private." The editor
   notes the tension recorded in item 7 below.
4. **The stage line** is the founder's sentence, verbatim: "All apps
   shown here are in active development and will continue to evolve as
   we build them."
5. **The French-first rename.** Every product's marketing name is now a
   French name used identically in both languages: Personnel, Santé,
   Communication, Carrières, Gestion, Investissement, Contrôle, Archive.
   This follows the Novera pattern — marketing leads, app internals keep
   their names until migration — and resolves the Bill 96 question by
   construction, since the descriptive part of each trademark is French
   everywhere. docs/brand/product-names.md is amended in the same
   commit. Dated What's-new entries keep the names of their day.
6. **Editorial consequences of the rename.** Short forms in running
   prose are the French words capitalized, in English text too — a
   deliberate brand voice in the manner of Québec institutions that
   operate in English. Domain artifacts are untouched: a press release
   is still a press release, a press kit still a press kit, an HR
   wellness action plan still a domain artifact.
7. **Two accuracy notes for the founder.** (a) Dropping "Our goal" from
   the store strip leaves "One sign-in. One store." reading as a present
   capability; neither exists yet — the original brief directed that a
   unified store and single sign-in not be presented as existing. The
   strip sits under the active-development line, which softens but does
   not remove the misread. (b) « Personnel » is also the French nav
   label of the personal section: the HR product's name and the
   individual audience's label now share a word. Both are presented as
   directed; either can be adjusted in one line each.

## What the audit found

The site had already been through three disciplined copy passes
(2026-11-28, 2026-11-30, 2026-12-23), so the audit confirmed strengths
worth preserving: honest availability states, careful hedges,
forbidden-word tests, complete bilingual comparison matrices. The
weaknesses were of four kinds:

1. **Positioning.** The home led with architecture ("One record. Every
   function.", "local-first", "six views") rather than the value that
   architecture serves. Architecture was presented as the promise; it
   is the evidence.
2. **Terminology drift.** The canonical names
   (docs/brand/product-names.md) were not applied consistently: the
   "Core (Ops)" hybrid, "Invest"/"Placements" surviving in current copy
   after the Novera marketing rename, navigation labelled "Platform"
   while the footer said "Products".
3. **French quality.** A minority of strings missed the space before
   « ? » that the rest of the site uses; anglicisms survived
   ("patterns", "Insights", "via Dutiva"); register varied
   ("Comment ça fonctionne" against the site's "Comment ça marche").
4. **Overclaim edges.** The About page said every app "opens without a
   connection" and "runs on Android and iOS" — broader than the
   security page's carefully scoped truths.

## Material wording changes

### Positioning (the directed change)

- **Tagline:** "Clarity for the decisions that matter" /
  « La clarté pour les décisions qui comptent » — the founder's final
  words, chosen the same evening while reviewing the implementation
  (after the afternoon's "Everything that matters, in good order."),
  with the "Dutiva · Canadian technology" eyebrow restored above the
  hero. Replaces "One record. Every function." everywhere: hero, page
  title, social-sharing artwork (regenerated), and the artwork's alt
  text.
- **Supporting line:** "When it matters most." /
  « Quand ça compte le plus. » — again the founder's own words,
  replacing the afternoon's descriptive sentence in the hero. The
  factual breadth (organizations and individuals, built in Canada,
  privacy, the product list) stays in the page's meta description,
  where a searcher needs it.
- **Primary call to action:** "Begin" / « Commencer » — the founder's
  word, replacing "Explore the products".
- **Architecture as evidence.** The store strip keeps its honest
  direction wording ("One sign-in. One store. Our goal." with access
  scoped by product) — durable either way, per the site rules. The
  section that was "Trust, built into the record" is now "Proof, not
  promises" / « Des preuves, pas des promesses »: the section's content
  (verifiable citations, two languages from the start, encrypted local
  records) is exactly that.
- **Views become products.** "Six views. One direction." became
  "What Dutiva makes" / « Ce que Dutiva conçoit ». "View" was
  architecture vocabulary; the cards are products, named as such.
- **Calls to action.** "Explore free plans" (misleading — the page
  shows every plan) and "See it work" (ambiguous — the anchor shows
  cards, not anything working) became "Begin" and
  "Plans and pricing".

### Balance

- The Personal section now names and links its four products (Wellness,
  Novera, Library, Careers) directly, so no product is a second-class
  citizen of the home page, and its heading echoes the promise:
  "Everything personal, in good order too." /
  « Tout ce qui compte pour vous, en bon ordre aussi. »
- The home FAQ names the personal products in its answer rather than
  gesturing at categories, and gains a real pricing answer (free plans
  don't expire; paid plans are an early preview, nothing is on sale),
  replacing the weak "Do I need the cloud?" question.

### Terminology (canonical names enforced)

- **Novera** everywhere in current marketing copy, both languages: the
  security page's data-residency list, the help hub description, the
  audience pages, the footer's privacy links, the comparison popovers
  ("Novera never trades for you"). Dated What's new entries keep the
  names their day used — they are a record, not copy.
- **Ops, not "Core (Ops)".** The hybrid contradicted
  docs/brand/product-names.md, which knows no "Core". If the store-first
  view naming returns, it should return by a naming decision, not by
  marketing drift. **Flagged for the founder** (below).
- **"Products", not "Platform"** in the header, matching the footer;
  "platform" stops being a marketing word for the family.

### French quality

- Missing spaces before « ? » restored in ten strings (mocks, previews,
  security, the audience pages, support) to match the site's dominant
  convention.
- Anglicisms out: « patterns » became « motifs » (consistent with the
  existing « Tendances et motifs » row), « Insights sur… » became
  « Analyse… » in HR's comparison rows, « via Dutiva » became « qui
  recrutent avec Dutiva » (four places).
- Register unified: "Comment ça marche" everywhere; "Ce que ça fait"
  everywhere (gender-neutral, conversational, consistent).

### Accuracy

- About: the encrypted-records item now matches the security page's
  scope ("what an app keeps on your device sits in an encrypted
  database, and its key never leaves the device"), dropping the
  universal "opens without a connection". The phone/web item adopts the
  security page's careful "same app on phones, computers and the web"
  framing instead of "runs on Android and iOS".
- About: the floating-point line condensed; "promises" became
  "commitments" to match the French « engagements » in strength.
- The audience page for individuals says "your investments", not "your
  money": Novera is an informational journal, and the narrower word is
  the accurate one.
- "More of the assistant running on our servers" (implementation
  detail) became "more assistant replies" on the plans page.

### Redundancy

- The home-only footer link "Ellis — your HR assistant" is gone: it
  labelled one assistant but linked all of them, duplicated the footer's
  existing "The assistants" link, and existed on one page only.

### What was deliberately not touched

- **Pricing data.** Every price, entitlement, limit, comparison row,
  bundle and billing note is unchanged. The only comparison-row edits
  are the French labels of two rows; no entitlement meaning changed.
- **Published What's new entries.** The unreleased 2026-12-23 entry
  added by this merge request was revised to describe what actually
  ships (new tagline included); the published entries stand.
- **HR's carried pages** (legal hub, help, guides, blog): imported data
  governed by the HR repo's own fact sheet and the importer's FIXES.
- **The security page.** It was already the standard other pages were
  aligned to.

## Items that need a founder decision

1. **"Core".** The morning's amendment made Core the target view name
   linked to Ops's route; the canonical-names document does not know
   it. This refinement uses Ops/Opérations everywhere. If Core is a
   real product-direction name, it belongs in
   docs/brand/product-names.md by decision, with migration rules like
   Novera's.
2. **Weak plan differentiation (capacity vs capability).** As directed,
   marketing does not conceal these. Honest instances visible in the
   comparisons: Ops Growth/Professional differ in capacity only
   (already noted in the plan copy); Library's tiers are capacity-only;
   Careers Plus/Pass differ little beyond volume. Whether any of these
   should gain real capability differences is a business decision, not
   a copywriting one.
3. **French punctuation refinement.** The site now uses a plain space
   before « ? » consistently. Typographically, a narrow no-break space
   is the correct Quebec French convention and would also prevent
   line-break orphans; converting is a mechanical but wide sweep of
   every French string and was deferred rather than done halfway.
4. **HR's four hero actions.** "Create your workspace", "Browse
   templates", "Sign in", "See plans" is heavier than the two-or-three
   pattern elsewhere. Each serves a distinct visitor state, so it was
   left as approved — flag if it should slim down.

## Verification

- `dart test`: 63/63 pass, including every forbidden-word,
  required-disclaimer, bilingual-pair, link-resolution and size-budget
  guard.
- `dart run tool/build.dart --check`: `public/` matches the sources.
- EN and FR rendering checked in a browser at phone, tablet and desktop
  widths, both themes.
- The social-sharing artwork was regenerated at 1200×630 in the same
  design system (cream, navy, forest green, Manrope) and its alt text
  updated to match.
