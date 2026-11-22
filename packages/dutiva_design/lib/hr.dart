/// Dutiva HR's design: the shared Dutiva base ([DutivaTokens], ADR-0017)
/// with HR's own second accents ([HrAccents], ADR-0019), and [hrTheme]
/// over both.
///
/// HR adds only what makes it itself: navy for its chrome, gold for its
/// care moments. Every shared role (surfaces, text, the one green for
/// links, focus, selection and primary actions, the statuses) is read from
/// [DutivaTokens.of], as in every Dutiva app. The accents are generated
/// from `tokens/hr.json` into `src/hr_tokens.g.dart`.
library;

import 'package:material_ui/material_ui.dart';

import 'dutiva_design.dart';

export 'dutiva_design.dart';

part 'src/hr_tokens.g.dart';

/// HR's theme for [brightness]: the shared theme, with HR's accents
/// installed beside the shared tokens.
ThemeData hrTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final base = dutivaTheme(dark ? DutivaTokens.dark : DutivaTokens.light, brightness);
  return base.copyWith(
    extensions: [...base.extensions.values, dark ? HrAccents.dark : HrAccents.light],
  );
}
