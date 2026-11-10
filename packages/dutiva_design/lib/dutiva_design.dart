/// Dutiva design system: semantic tokens and the two designed themes.
///
/// The tokens are generated from `tokens/invest.json` (the one source every
/// client shares) into `src/tokens.g.dart`: run `dart run tool/gen_tokens.dart`
/// after changing them. Screens read colours through [DutivaTokens.of] by
/// meaning (`panel`, `text2`, `neg`), never as literals, and never branch on
/// the theme. Dark is the signature; light is a designed peer.
library;

import 'package:flutter/material.dart';

part 'src/tokens.g.dart';

/// Tabular figures, so columns of money line up.
const moneyFigures = [FontFeature.tabularFigures()];

/// The style for a data value (an amount, a balance): the data face with
/// tabular figures. Until the face is bundled, the platform's monospace
/// stands in.
TextStyle dataStyle({double size = TypeScale.body, Color? color, FontWeight? weight}) => TextStyle(
  fontFamily: Fonts.data,
  fontFamilyFallback: const ['monospace'],
  fontFeatures: moneyFigures,
  fontSize: size,
  color: color,
  fontWeight: weight,
);

/// Builds a [ThemeData] from a token set.
ThemeData dutivaTheme(DutivaTokens t, Brightness brightness) {
  final scheme = ColorScheme(
    brightness: brightness,
    primary: t.signal,
    onPrimary: t.onFill,
    secondary: t.info,
    onSecondary: t.onFill,
    // Selections (chips, segmented buttons) ride the accent wash: signal
    // owns interaction, info only informs.
    secondaryContainer: t.signalSoft,
    onSecondaryContainer: t.text1,
    error: t.neg,
    onError: t.onFill,
    surface: t.panel,
    onSurface: t.text1,
    surfaceContainerLowest: t.void_,
    surfaceContainerLow: t.floor,
    surfaceContainer: t.panel,
    surfaceContainerHigh: t.raised,
    surfaceContainerHighest: t.raised,
    onSurfaceVariant: t.text2,
    outline: t.lineStrong,
    outlineVariant: t.line,
    scrim: t.scrim,
  );
  final control = BorderRadius.circular(Radii.control);
  final panel = BorderRadius.circular(Radii.panel);
  final controlShape = RoundedRectangleBorder(borderRadius: control);
  final border = OutlineInputBorder(
    borderRadius: control,
    borderSide: BorderSide(color: t.lineStrong),
  );
  // Disabled controls dim to text3 on their surface, never to a faded accent.
  final disabled = WidgetStateProperty.resolveWith<Color?>(
    (s) => s.contains(WidgetState.disabled) ? t.text3 : null,
  );
  final base = Typography.material2021(platform: TargetPlatform.android).englishLike;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: Fonts.text,
    scaffoldBackgroundColor: t.floor,
    extensions: [t],
    dividerColor: t.line,
    // Selections ride the accent wash.
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: t.signal,
      selectionColor: t.signalSoft,
      selectionHandleColor: t.signal,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: t.floor,
      foregroundColor: t.text1,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      color: t.panel,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: panel,
        side: BorderSide(color: t.line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.raised,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: panel,
        side: BorderSide(color: t.lineStrong),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.raised,
      modalBackgroundColor: t.raised,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.panel)),
      ),
      dragHandleColor: t.lineStrong,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(borderSide: BorderSide(color: t.signal, width: 2)),
      errorBorder: border.copyWith(borderSide: BorderSide(color: t.neg)),
      focusedErrorBorder: border.copyWith(borderSide: BorderSide(color: t.neg, width: 2)),
      labelStyle: TextStyle(color: t.text2),
      helperStyle: TextStyle(color: t.text3),
      errorStyle: TextStyle(color: t.neg),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: t.signal,
        foregroundColor: t.onFill,
        disabledBackgroundColor: t.raised,
        disabledForegroundColor: t.text3,
        minimumSize: const Size(64, 48),
        shape: controlShape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: t.text1,
        side: BorderSide(color: t.lineStrong),
        minimumSize: const Size(64, 48),
        shape: controlShape,
      ).copyWith(foregroundColor: disabled),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: t.signal,
      foregroundColor: t.onFill,
      elevation: 0,
      highlightElevation: 0,
      shape: RoundedRectangleBorder(borderRadius: panel),
    ),
    // Chips are the one place pills belong (BRAND.md).
    chipTheme: ChipThemeData(
      backgroundColor: t.panel,
      selectedColor: t.signalSoft,
      checkmarkColor: t.signal,
      side: BorderSide(color: t.lineStrong),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(color: t.text1),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: t.signal,
        shape: controlShape,
      ).copyWith(foregroundColor: disabled),
    ),
    textTheme: base
        .copyWith(
          labelSmall: base.labelSmall?.copyWith(fontSize: TypeScale.labelSmall),
          labelMedium: base.labelMedium?.copyWith(fontSize: TypeScale.label),
          bodySmall: base.bodySmall?.copyWith(fontSize: TypeScale.bodySmall),
          bodyMedium: base.bodyMedium?.copyWith(fontSize: TypeScale.body),
          bodyLarge: base.bodyLarge?.copyWith(fontSize: TypeScale.bodyLarge),
          titleLarge: base.titleLarge?.copyWith(fontSize: TypeScale.title),
        )
        .apply(bodyColor: t.text1, displayColor: t.text1, fontFamily: Fonts.text),
  );
}
