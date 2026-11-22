/// Dutiva HR's design: the shared Dutiva base ([DutivaTokens], ADR-0017)
/// with HR's own second accents ([HrAccents], ADR-0019) and its title face
/// ([HrFonts.display], Lora), and [hrTheme] over them.
///
/// HR adds only what makes it itself: navy for its chrome, gold for its
/// care moments, Lora for its titles. Every shared role (surfaces, text, the
/// one green for links, focus, selection and primary actions, the statuses)
/// is read from [DutivaTokens.of], as in every Dutiva app; everything but a
/// title is in the platform's own font. The accents are generated from
/// `tokens/hr.json` into `src/hr_tokens.g.dart`.
library;

import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'dutiva_design.dart';

export 'dutiva_design.dart';

part 'src/hr_tokens.g.dart';

/// Lora (OFL), bundled in this package (the face Wellness's titles use).
const hrDisplayFamily = 'packages/dutiva_design/${HrFonts.display}';

/// Where Lora cannot draw a character, the platform's serif.
const hrDisplayFallback = ['serif', 'Georgia', 'Noto Serif'];

/// A title in HR's display face: page and card titles.
TextStyle hrDisplay({double size = TypeScale.title, Color? color}) => TextStyle(
  fontFamily: hrDisplayFamily,
  fontFamilyFallback: hrDisplayFallback,
  fontSize: size,
  fontWeight: FontWeight.w600,
  fontVariations: const [FontVariation('wght', 600)],
  height: 1.18,
  color: color,
);

/// Adds Lora's licence to the app's licence page; call once at start-up.
void registerHrFontLicenses() => LicenseRegistry.addLicense(() async* {
  final text = await rootBundle.loadString('packages/dutiva_design/fonts/Lora-OFL.txt');
  yield LicenseEntryWithLineBreaks(['Lora'], text);
});

/// HR's theme for [brightness]: the shared theme, with HR's accents
/// installed beside the shared tokens and its titles in Lora.
ThemeData hrTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final base = dutivaTheme(dark ? DutivaTokens.dark : DutivaTokens.light, brightness);
  TextStyle? title(TextStyle? s) => s?.copyWith(
    fontFamily: hrDisplayFamily,
    fontFamilyFallback: hrDisplayFallback,
    fontWeight: FontWeight.w600,
    fontVariations: const [FontVariation('wght', 600)],
  );
  final text = base.textTheme;
  return base.copyWith(
    extensions: [...base.extensions.values, dark ? HrAccents.dark : HrAccents.light],
    textTheme: text.copyWith(
      displayLarge: title(text.displayLarge),
      displayMedium: title(text.displayMedium),
      displaySmall: title(text.displaySmall),
      headlineLarge: title(text.headlineLarge),
      headlineMedium: title(text.headlineMedium),
      headlineSmall: title(text.headlineSmall),
      titleLarge: title(text.titleLarge),
    ),
  );
}
