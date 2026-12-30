/// Dutiva Économie's generated design tokens. Wave R1 scaffolding uses the
/// shared Dutiva palette unchanged; this product-local source is the seam
/// for the approved controlled accent-palette system.
library;

import 'package:material_ui/material_ui.dart';

import 'dutiva_design.dart' show DutivaTokens, dutivaTheme;

export 'dutiva_design.dart';

part 'src/economie_tokens.g.dart';

/// Économie's small controlled set of calm accent palettes. These choices
/// reuse the designed token colours; products and screens never invent a
/// palette colour inline.
enum EconomiePaletteChoice { forest, navy, gold, clay }

/// The product tokens for [choice]. The shared surfaces, text, status
/// colours, spacing, shape and motion stay constant; only the accent and its
/// soft wash change.
EconomieTokens economiePaletteTokens(EconomiePaletteChoice choice, Brightness brightness) {
  final base = brightness == Brightness.dark ? EconomieTokens.dark : EconomieTokens.light;
  return switch (choice) {
    EconomiePaletteChoice.forest => base,
    EconomiePaletteChoice.navy => base.copyWith(signal: base.navy, signalSoft: base.navySoft),
    EconomiePaletteChoice.gold => base.copyWith(signal: base.gold, signalSoft: base.goldSoft),
    EconomiePaletteChoice.clay => base.copyWith(signal: base.clay, signalSoft: base.claySoft),
  };
}

/// Builds Économie's [ThemeData] from the shared base and its product token
/// overlay. Controlled calm accent choices change only the accent tokens
/// before this seam builds the platform theme.
ThemeData economieTheme(EconomieTokens t, Brightness brightness) {
  final sharedTokens = (brightness == Brightness.dark ? DutivaTokens.dark : DutivaTokens.light)
      .copyWith(
        void_: t.void_,
        floor: t.floor,
        panel: t.panel,
        raised: t.raised,
        line: t.line,
        lineStrong: t.lineStrong,
        text1: t.text1,
        text2: t.text2,
        text3: t.text3,
        signal: t.signal,
        signalSoft: t.signalSoft,
        pos: t.pos,
        neg: t.neg,
        warn: t.warn,
        info: t.info,
        onFill: t.onFill,
        scrim: t.scrim,
        navy: t.navy,
        navySoft: t.navySoft,
        gold: t.gold,
        goldSoft: t.goldSoft,
        clay: t.clay,
        claySoft: t.claySoft,
        shadow: t.shadow,
        ambient: Colors.transparent,
      );
  final shared = dutivaTheme(sharedTokens, brightness);
  return shared.copyWith(extensions: [sharedTokens, t]);
}
