/// Dutiva Économie's generated design tokens. Wave R1 scaffolding uses the
/// shared Dutiva palette unchanged; this product-local source is the seam
/// for the approved controlled accent-palette system.
library;

import 'package:material_ui/material_ui.dart';

import 'dutiva_design.dart' show DutivaTokens, dutivaTheme;

export 'dutiva_design.dart';

part 'src/economie_tokens.g.dart';

/// Builds Économie's [ThemeData] from the shared base and its product token
/// overlay. Wave R1 begins with the shared palette unchanged; controlled calm
/// accent choices arrive in the appearance slice without changing this seam.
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
