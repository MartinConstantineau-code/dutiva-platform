/// Dutiva Wellness's design tokens and theme: colour, shape, type, spacing
/// and motion for every Wellness client, generated from
/// `tokens/wellness.json`, and [wellnessTheme] over them.
///
/// A separate library from Invest's ([DutivaTokens] in
/// `dutiva_design.dart`): the products have different palettes and colour
/// roles, and a Wellness app imports only its own.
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
