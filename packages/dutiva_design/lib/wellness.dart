/// Dutiva Wellness's tokens and theme. `tokens/wellness.json` is a feature
/// overlay on the shared base (ADR-0017): shared surfaces, roles, shape,
/// spacing, layout and motion come from `dutiva.json`, while Wellness keeps
/// only its hero art, mood colours, `artTint` and Lora title face.
///
/// A separate library because the Wellness feature tokens and Mira's
/// palette are Wellness's own; [wellnessTheme] itself is [dutivaTheme] with
/// those distinctions over it.
library;

import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'dutiva_design.dart' show DutivaTokens, dutivaTheme;

export 'dutiva_design.dart' show systemBarsFor;
export 'motion.dart';

part 'src/wellness_tokens.g.dart';
part 'src/mira_tokens.g.dart';

/// Lora (OFL), bundled in this package as its two variable files: page and
/// card titles, as the prototype sets them. Its weight is an axis, set
/// from the style.
const wellnessDisplayFamily = 'packages/dutiva_design/${WellnessFonts.display}';

/// Where the bundled face cannot draw a character, the platform's serif.
const wellnessDisplayFallback = ['serif', 'Georgia', 'Noto Serif'];

/// A title in the display face: page titles, card titles, the welcome.
TextStyle wellnessDisplay({double size = WellnessTypeScale.title, Color? color}) => TextStyle(
  fontFamily: wellnessDisplayFamily,
  fontFamilyFallback: wellnessDisplayFallback,
  fontSize: size,
  fontWeight: FontWeight.w500,
  fontVariations: const [FontVariation('wght', 500)],
  height: 1.22,
  color: color,
);

/// Adds the bundled fonts' licence to the app's licence page (the OFL
/// asks that it travel with the font). Call once, at start.
void registerWellnessFontLicenses() => LicenseRegistry.addLicense(() async* {
  for (final (name, file) in [('Lora', 'Lora-OFL.txt')]) {
    final text = await rootBundle.loadString('packages/dutiva_design/fonts/$file');
    yield LicenseEntryWithLineBreaks([name], text);
  }
});

/// Builds Wellness's [ThemeData] from the shared base, with only
/// Wellness's permitted product distinctions: Lora titles, Mira's palette,
/// and the feature colours carried in [WellnessTokens]. Shared surfaces,
/// accents, controls, shapes, spacing and motion come from [dutivaTheme]
/// (ADR-0017).
ThemeData wellnessTheme(WellnessTokens t, Brightness brightness) {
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
        // Invest's gold atmosphere is its own overlay, never inherited here:
        // Wellness's ambient pools are stilled.
        ambient: Colors.transparent,
      );
  final shared = dutivaTheme(sharedTokens, brightness);
  final text = shared.textTheme;
  return shared.copyWith(
    extensions: [
      sharedTokens,
      t,
      brightness == Brightness.dark ? MiraPalette.evening : MiraPalette.day,
    ],
    appBarTheme: shared.appBarTheme.copyWith(titleTextStyle: wellnessDisplay(color: t.text1)),
    textTheme: text.copyWith(
      titleLarge: wellnessDisplay(color: t.text1),
      headlineMedium: wellnessDisplay(size: WellnessTypeScale.heading, color: t.text1),
      headlineLarge: wellnessDisplay(size: WellnessTypeScale.page, color: t.text1),
    ),
  );
}
