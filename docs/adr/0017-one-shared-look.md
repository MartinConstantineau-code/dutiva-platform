# ADR-0017: One shared look across the Dutiva apps

**Status:** Accepted (2026-11-22): the founder chose one shared design
base, and the same day took the recommended answers to its five open
questions (below). Build order steps 1 and 2 are built: the base
(`tokens/dutiva.json`), read by Invest and HR (ADR-0019), and Wellness
on the shared names, values, shapes, motion and platform text, with
only its feature art, mood colours, hero treatment and Lora titles as
its product layer.
**Date:** 2026-11-22
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva client: the Invest and Wellness apps (phone,
laptop, web app, watch), their web sites, Dutiva Web, and any app added
later.
**Builds on:** [ADR-0001](0001-native-platform.md), section 6 (one token
source, every client), [ADR-0002](0002-identity-and-cross-domain-memory.md)
(nothing joins one product's people with another's),
[ADR-0008](0008-web-apps.md) (web apps at parity),
[ADR-0013](0013-invest-steadying.md) (Invest's calm palette).

## Current reading

The last accepted amendment governs shared palette, access settings and semantic roles; product-specific drawings and title faces are the permitted visual distinctions. ADR-0027 supersedes the copied-token website arrangement. [ADR-0038](0038-cognitive-accessibility.md) extends the shared access settings and motion rules for cognitive accessibility. Token values and implementation details are maintained in their generated-source specifications, with accessibility requirements retained.

The dated text below retains original rationale and decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- **Each product has its own token file** in
  `packages/dutiva_design/tokens/` (`invest.json`, `wellness.json`), with
  its own colour role names: Invest says `floor`, `panel`, `signal`;
  Wellness says `bg`, `surface`, `accent`. A screen in one app cannot
  be read in the other's terms.
- **The palettes have already converged.** In light both are cream
  page, paper cards, navy ink and forest green with gold (`#FDF8EC`,
  `#FFFEF9`, `#18233A`, `#27573A`); in dark both are deep moss, a shade
  apart (`#0F1B14` against `#141A13`). The shapes (pills, 12, 16, 28)
  and the native-feel rules are already the same.
- **The web sites are separate.** Invest's web brand (`docs/BRAND.md`,
  `src/styles/tokens.css`) still describes the near-black "obsidian
  terminal" look the native apps left on 2026-11-20; Wellness's web has
  its own `src/index.css`. Nothing generates them from this repo.
- **The founder's direction (2026-11-22):** unify the apps so they have
  one look across the ecosystem, from one shared base.

## Decision

1. **One shared base, one set of names.** A new
   `packages/dutiva_design/tokens/dutiva.json` holds what every Dutiva
   app shares, under one set of semantic role names used by every
   product:
   - the neutral surfaces (page, floor, panel, raised), lines and
     control edges, and three text levels, in both themes;
   - the status colours (positive, negative, caution, informational)
     and the status-to-colour mapping rule;
   - the accent (`signal`, one green for every product, decided
     below), `onFill`, the scrim, the focus ring;
   - shape (`control` 12, `panel` 16, `sheet` 28, `pill`), spacing,
     the type scale, motion, breakpoints and touch targets;
   - the accessibility floor: text 4.5:1 and control edges 3:1 on every
     surface, both themes.
2. **A product adds only what makes it itself.** A product's file
   (`invest.json`, `wellness.json`, later others) may set roles only
   a feature of its own draws (Wellness's hero banner, mood dots,
   `artTint`; Mira's own palette in `mira.json`), its title face, and
   nothing else. It may not redefine a shared role. (Amended: there
   are no per-product second accents; navy, gold and clay are shared.)
3. **One generator, every client.** `tool/gen_tokens.dart` merges the
   base with a product's file and writes Flutter, Kotlin and Swift as
   today, and also a CSS custom-property file per product, so the web
   sites and any app outside this repo (Dutiva Web) read the same
   values instead of copying them. The generated files are never
   edited. (Amended 2026-11-23, [ADR-0025](0025-one-marketing-site.md):
   the marketing site generates its CSS in its own repo from a checked
   copy of `dutiva.json`.)
4. **Two designed themes, both shared.** Light and dark are designed
   once, in the base, accents included, and every colour holds the
   floor in both.
5. **Native stays native.** The shared look is colour, shape, spacing
   and type scale. Behaviour stays each platform's (AGENTS.md, rule 8):
   the platform's navigation, controls, transitions and back gestures,
   and tabular figures for money.
6. **A shared look is not shared infrastructure.** No shared account,
   sign-in, storage, keychain group, analytics identifier or service
   between products ([ADR-0002](0002-identity-and-cross-domain-memory.md)).
   Each product keeps its own name, mark and fact sheet.

## Decided (2026-11-22)

The founder took these recommendations, and moved Invest's web brand
to the calm palette:

1. **The role names are Invest's:** `void`, `floor`, `panel`, `raised`,
   `line`, `lineStrong`, `text1` to `text3`, `signal` and
   `signalSoft`, `pos`, `neg`, `warn`, `info`, `onFill`, `scrim`.
   They are already generated for Flutter, Kotlin and Swift and used
   by the Invest app and the watch. Wellness's shared roles take these
   names (`bg` becomes `floor`, `surface` becomes `panel`, `accent`
   becomes `signal`, `border` becomes `line`, `text` becomes `text1`,
   and so on); its own roles (`clay`, `gold`, the hero banner, the
   mood dots, `artTint`) stay in `wellness.json`.
2. **The dark page is Invest's moss ladder:** `void` `#0B140E`,
   `floor` `#0F1B14`, `panel` `#16241B`, `raised` `#1C2D22`, the one
   whose contrast pairs `tokens_test.dart` already measures. Wellness's
   dark moves to it (from `#141A13`, a shade apart); its hero and Mira
   colours are re-checked against it.
3. **One shared green:** forest `#27573A` in light and `#7FBF9A` in
   dark, as `signal`. Wellness's sage `#3A744A` / `#93AF8B` gives way
   to it (Wellness's `accentStrong` is already `#27573A`). A product
   shows itself through its art and its name, not a different colour
   (Amended, point 5).
4. **The platform's own font, everywhere.** The apps (and the Flutter
   web apps) use the platform's font for text, with tabular figures
   for money, as AGENTS.md rule 8 asks; the web sites use the system
   font stack (`system-ui`), so a site and its app read alike in the
   same browser and no text face is downloaded. Retired: Inter and
   JetBrains Mono (Invest's web), DM Sans (Wellness, 2026-11-19).
   **A title face is the one place a product may differ:** Wellness
   keeps Lora for page and card titles; Invest has none.
5. **Invest's web brand moves to the calm palette.** Invest's
   `docs/BRAND.md` and `src/styles/tokens.css` take the shared base
   (through the generated CSS of the Decision section, point 3), retiring "obsidian
   terminal" and its near-black and signal green.

## Amended (2026-11-22)

The founder compared the base with Wellness and took four of Wellness's
choices for every app:

1. **The page is the light cream.** `floor` is `#FDF8EC`, Wellness's
   and the HR, Press and Ops prototypes' page; Invest's `#F7EEDA`
   becomes `void`, the deepest rung. Invest's screens read lighter.
2. **Prose reads larger, data stays dense.** `body` is 15 and
   `bodyLarge` 17, Wellness's sizes, for comfortable reading; data
   values (figures, tables, money) keep 14 and 15 under their own
   names, `data` and `dataLarge`, which `dataStyle` uses.
3. **Lora titles for HR, Press and Ops.** The calm, person-facing
   products take Lora, the face Wellness bundles, as their title face
   (decision 4 allows one per product). Invest and Sentinel keep the
   platform's font for titles. HR's is in `tokens/hr.json`; Press's and
   Ops's take the same shape when their apps start.
4. **One set of sensory and access settings, in every app.** Wellness's
   settings (low stimulation, reduced motion, larger text,
   reading-friendly type, hide counts, focus) become one shared
   package, with the same names and behaviour in every app, kept on the
   device and never synced. Built (2026-11-23) and extended by
   [ADR-0038](0038-cognitive-accessibility.md): `packages/dutiva_access`
   holds the seven settings, their kept names (`<app>.low_stimulation`…),
   larger text, reduce motion, reading-friendly type, high contrast and
   the switches; each app decides what its quiet, its words for counts
   and its focus are. The native apps use the same package.
5. **One palette for every app, Wellness and Invest included.** No
   product has colours of its own. HR's navy and gold and Wellness's
   clay join the base as shared roles: `navy` and `navySoft` (an ink
   accent: a thread's knots, a meter's fill), `gold` and `goldSoft`
   (care moments, the decisions about a person), `clay` and
   `claySoft` (a warm highlight). Light gold is `#7A5F10` and light
   clay `#8E5235`, a shade deeper than Wellness's `#8A6D14` and
   `#955738`, so both hold 4.5:1 on every rung and on their own fills.
   Every app's top bar stays on the cream page; navy is never a bar.
   Only a feature's drawing keeps its own colours (Wellness's mood
   dots, hero banner, Mira's room, `artTint`). A product shows itself
   through its name, its mark, its art and its title face.

What stays Invest's: the role names (the watch apps' Kotlin and Swift
use them), the native shapes, and the one forest green.

## Build order

1. Add `dutiva.json` and teach `gen_tokens.dart` to merge it, with the
   values each product has today, so nothing on screen changes; the
   contrast test (`tokens_test.dart`) runs on every merged palette.
2. Move Wellness to the shared names and to the decided values (the
   dark ladder, the shared green, the platform font); re-check its
   hero, Mira and mood colours against the contrast floor.
3. Generate the CSS file and move the web sites to it, Invest's onto
   the calm palette, with `BRAND.md` rewritten to match.
4. Bring any other app (Dutiva Web) onto it.

Each step updates the [Design system](../wiki/Design-System.md) page in
the same commit.

## Consequences

- One change to the base changes every app, so a base change is
  checked in every product, at phone and laptop sizes, in light and
  dark.
- A product can no longer drift on a neutral or a status colour; it
  can only differ where decision 2 lets it.
- The web sites stop carrying their own copy of the palette.
