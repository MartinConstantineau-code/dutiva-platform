# ADR-0017: One shared look across the Dutiva apps

**Status:** Accepted (2026-11-22) for the principle: the founder chose
one shared design base. The open decisions below are still to be made,
and none of it is built.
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
   - `onFill`, the scrim, the focus ring;
   - shape (`control` 12, `panel` 16, `sheet` 28, `pill`), spacing,
     the type scale, motion, breakpoints and touch targets;
   - the accessibility floor: text 4.5:1 and control edges 3:1 on every
     surface, both themes.
2. **A product adds only what makes it itself.** A product's file
   (`invest.json`, `wellness.json`, later others) may set its accent
   (with its wash and pressed shade), a second accent (Wellness's clay
   and gold), roles only it has (Wellness's hero banner, mood dots,
   `artTint`; Mira's own palette in `mira.json`), its title face, and
   nothing else. It may not redefine a shared role.
3. **One generator, every client.** `tool/gen_tokens.dart` merges the
   base with a product's file and writes Flutter, Kotlin and Swift as
   today, and also a CSS custom-property file per product, so the web
   sites and any app outside this repo (Dutiva Web) read the same
   values instead of copying them. The generated files are never
   edited.
4. **Two designed themes, both shared.** Light and dark are designed
   once, in the base. A product's accent is chosen to hold the floor in
   both.
5. **Native stays native.** The shared look is colour, shape, spacing
   and type scale. Behaviour stays each platform's (AGENTS.md, rule 8):
   the platform's navigation, controls, transitions and back gestures,
   and tabular figures for money.
6. **A shared look is not shared infrastructure.** No shared account,
   sign-in, storage, keychain group, analytics identifier or service
   between products ([ADR-0002](0002-identity-and-cross-domain-memory.md)).
   Each product keeps its own name, mark and fact sheet.

## Open decisions

To be made by the founder before or during the build, each recorded
here when made:

- **The role names.** Invest's (`floor`, `panel`, `signal`), Wellness's
  (`bg`, `surface`, `accent`), or new neutral ones.
- **The dark page.** Invest's moss `#0F1B14` or Wellness's `#141A13`
  (and the surface steps above it).
- **Each product's accent.** Invest's forest `#27573A` / `#7FBF9A`
  against Wellness's sage `#3A744A` / `#93AF8B`: one shared green, or
  one per product.
- **The faces.** The Invest app uses the platform's own font (decided
  2026-11-11) and its web Inter and JetBrains Mono; the Wellness app and
  web use the bundled DM Sans, with Lora for titles (decided
  2026-11-19). One answer for every app and site (the platform font, or
  one bundled pair), or a shared text face with a title face per
  product.
- **Invest's web brand.** Whether `BRAND.md` and `tokens.css` move to
  the calm palette (and so to the shared base), retiring "obsidian
  terminal".

## Build order

1. Add `dutiva.json` and teach `gen_tokens.dart` to merge it, with the
   values each product has today, so nothing on screen changes; the
   contrast test (`tokens_test.dart`) runs on every merged palette.
2. Make the open decisions above; move both apps' screens to the shared
   names.
3. Generate the CSS file and move the web sites to it.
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
