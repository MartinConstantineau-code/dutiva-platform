# Unifying the look

Back to [Home](Home.md). The brief for anyone, person or agent,
redesigning a Dutiva app or site so the ecosystem has one look. The
decision is [ADR-0017](../adr/0017-one-shared-look.md) (accepted
2026-11-22): **one shared base, and a product adds only what makes it
itself.** Step 1 is built (the base, `tokens/dutiva.json`, read by
Invest and HR); this page says where things stand and what to keep.
HR, Press, Ops and Sentinel join as native apps
([ADR-0019](../adr/0019-hr-press-ops-sentinel-native.md)).

## Read first

- [`AGENTS.md`](../../AGENTS.md): rules 7 and 8 (adaptive, native feel)
  and the product non-negotiables.
- [ADR-0017](../adr/0017-one-shared-look.md): what is shared, what a
  product may add, the build order, and the open decisions.
- [Design system](Design-System.md): today's tokens, theme and the
  native-feel table with what each app has done.
- The token files in `packages/dutiva_design/tokens/` (`invest.json`,
  `wellness.json`, `mira.json`, and `dutiva.json` once it exists).
  `tool/gen_tokens.dart` writes the Flutter, Kotlin and Swift constants
  from them. **Edit the JSON, never a generated file.**
- Each product's brand and claims, in its own repo: Invest's
  `docs/BRAND.md`, `EXPERIENCE.md` and `docs/FACTS.md`; Wellness's
  `src/index.css` and `docs/CANONICAL_FACTS.md`.

## Decided: do not reopen

| Date | Decision |
|---|---|
| 2026-11-10 | Native shapes everywhere, web included: pill buttons and chips, 12 px fields, 16 px cards and floating buttons, 28 px sheets and dialogs. Replaced the web's near-square corners |
| 2026-11-11 | Invest's apps use the platform's own font, with tabular figures for money; Inter and JetBrains Mono are the web's only |
| 2026-11-18 | Wellness keeps its original "calm & organic" colours; the navy-and-metallic-gold palette of that day was undone |
| 2026-11-19 | Wellness's type is the bundled DM Sans, with Lora for titles; its light theme is the prototype's palette |
| 2026-11-20 | Invest's native apps use the calm palette (ADR-0013): cream, paper, navy ink, forest, gold; moss and parchment in dark. Wellness's dark is one even moss, no ambient pools |
| 2026-11-22 | One shared base for every app (ADR-0017), with Invest's role names, Invest's dark moss ladder, one shared green (`#27573A` light, `#7FBF9A` dark), the platform's own font everywhere (the system font stack on the web; Wellness keeps Lora for titles only), and Invest's web brand on the calm palette. Retired: "obsidian terminal", Inter, JetBrains Mono, DM Sans, Wellness's sage |
| 2026-11-22 | One palette for every app (ADR-0017, Amended, point 5): navy, gold and clay are shared roles in the base, no product has colours of its own, every top bar is on the cream page; only a feature's drawing (mood dots, hero, Mira) keeps its own. HR adds only Lora titles (`tokens/hr.json`) |
| 2026-11-22 | From Wellness, for every app (ADR-0017, Amended): the page is the light cream `#FDF8EC`; prose at 15 and 17 with data at 14 and 15 (`data`, `dataLarge`); Lora titles for HR, Press and Ops; one shared set of sensory and access settings |
| 2026-11-23 | One set of sensory and access settings (`packages/dutiva_access`): the six names (`AccessText`), how they are kept (`<app>.low_stimulation`…), larger text one step over the device's, reduce motion joined to the device's, reading-friendly type that loosens the lines, and one panel of switches. What an app quiets, which numbers become words and what its focus keeps are that app's own |
| Always | No emoji. Icons from `lucide_icons_flutter` only |

## Not covered: ask the founder

ADR-0017 settles the base. Anything it does not settle (a new
product's title face, a new shared role, a change to a value in the
base) goes to the founder and into an ADR; do not pick it silently. A
product never gets colours of its own (Amended, point 5).

## Rules every screen keeps

- **Colours by meaning:** read tokens by role (`DutivaTokens.of`,
  `WellnessTokens.of`), never a hex value, and never branch on the
  theme. A status's colour comes from `tokens.status(...)`.
- **One accent** for links, focus, primary actions and selection.
  Status colours carry status only.
- **A move carries its sign:** `+` or `−`, never hue alone.
- **Two designed themes,** light and dark, each a peer, not an
  inversion.
- **The contrast floor:** text 4.5:1 and control edges 3:1 on every
  surface, both themes (`tokens_test.dart`).
- **Native feel:** a bottom bar on phones and a rail on wide windows;
  adaptive controls; predictive back on Android and swipe back on iOS;
  haptics on commits and toggles; edge to edge; sheets clear of the
  keyboard and the navigation bar; 48 px targets.
- **Adaptive:** design at phone size, then widen; two panes from 840 px;
  keyboard, mouse and trackpad everywhere; the web app at parity
  ([ADR-0008](../adr/0008-web-apps.md)).
- **Motion:** short and functional; reduced motion stills pages,
  sheets, dialogs and fold-outs, not only the app's own animations.
- **Words:** every string an `{ en, fr }` pair with the same hedge
  strength; new French marked `[FR self-authored]`; each product's
  vocabulary (Invest says "portfolio"); money through `formatMoney`,
  never a bare `$`.
- **Speed:** measure in the browser with the CPU slowed. Shadows, blur
  and vector art are paid on every frame there (Design system, Motion
  cost in the browser).

## The assistant, the same way

An assistant on any app or site follows
[ADR-0018](../adr/0018-one-ai-pattern.md):

- **Where it thinks:** the same three choices (`dutiva`, `device`,
  `own`) on one settings screen, "Where [assistant] thinks", built from
  the shared widgets.
- **What the app does:** it never writes a prompt or reads a reply's
  meaning; the core does both.
- **Safety:** a crisis turn never reaches a device or own model.
- **Proposals:** what a local model proposes is a draft until the
  person confirms it.
- **The words:** they say whose model it is and what it sees, and show
  a model's size before it downloads.

A new product adopts ADR-0018 in an ADR of its own.

## Shared look, separate products

A shared look is not shared infrastructure
([ADR-0002](../adr/0002-identity-and-cross-domain-memory.md)): no
shared account, sign-in, storage, keychain or app group, analytics
identifier or service between products. Each keeps its own name, mark,
fact sheet and claims (Invest is informational tooling, not advice).
What stays distinct on purpose: Mira's art and her rooms, Wellness's
hero banner and mood dots, the watch's dark-only theme.

## Known gaps

- Press, Ops and Sentinel have no token file yet; Press and Ops take
  Lora titles, like HR, when their apps start.
- Wellness's gold and clay are a shade lighter than the shared ones in
  light (`#8A6D14`, `#955738`); they take the shared values when
  Wellness moves onto the base (step 2).
- The shared sensory and access settings (`packages/dutiva_access`,
  ADR-0017, Amended) are in Wellness and HR; Invest has not joined yet.

- Wellness still uses its own role names (`bg`/`surface`/`accent`),
  its lighter dark page (`#141A13`), its sage accent and DM Sans: all
  to move (ADR-0017, build order step 2).
- Invest's web brand (`BRAND.md`, `tokens.css`) still describes
  near-black "obsidian terminal"; it moves to the calm palette (step
  3).
- The web sites keep their own copies of the palette (`tokens.css`,
  `index.css`); nothing generates them yet (ADR-0017, decision 3).
- The Swift tokens have never been built with Xcode.

## Done means

- Seen on a device or emulator, at phone and laptop sizes, in English
  and French, light and dark, and in the web app.
- `dart run tool/gen_tokens.dart --check`, `flutter analyze && flutter
  test` in each app and `packages/dutiva_design`, and `dart run
  tool/check_docs.dart` pass.
- The [Design system](Design-System.md) page and ADR-0017 updated in the
  same commit.
