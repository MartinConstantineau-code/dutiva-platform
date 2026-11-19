/// Dutiva Wellness's design tokens and theme: colour, shape, type, spacing
/// and motion for every Wellness client, generated from
/// `tokens/wellness.json`, and [wellnessTheme] over them.
///
/// A separate library from Invest's ([DutivaTokens] in
/// `dutiva_design.dart`): the products have different palettes and colour
/// roles, and a Wellness app imports only its own.
library;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'dutiva_design.dart' show DutivaTokens, systemBarsFor;

export 'dutiva_design.dart' show systemBarsFor;

part 'src/wellness_tokens.g.dart';
part 'src/mira_tokens.g.dart';

/// Newsreader (OFL), bundled in this package as one variable file: page
/// and card titles keep the web's bookish voice. Its weight and optical
/// size are axes, set from the style.
const wellnessDisplayFamily = 'packages/dutiva_design/${WellnessFonts.display}';

/// Where the bundled face cannot draw a character, the platform's serif.
const wellnessDisplayFallback = ['serif', 'Georgia', 'Noto Serif'];

/// A title in the display face: page titles, card titles, the welcome.
TextStyle wellnessDisplay({double size = WellnessTypeScale.title, Color? color}) => TextStyle(
  fontFamily: wellnessDisplayFamily,
  fontFamilyFallback: wellnessDisplayFallback,
  fontSize: size,
  fontWeight: FontWeight.w500,
  fontVariations: [
    const FontVariation('wght', 500),
    FontVariation('opsz', size.clamp(6, 72).toDouble()),
  ],
  letterSpacing: -0.2,
  height: 1.2,
  color: color,
);

/// Adds the bundled fonts' licence to the app's licence page (the OFL
/// asks that it travel with the font). Call once, at start.
void registerWellnessFontLicenses() => LicenseRegistry.addLicense(() async* {
  final text = await rootBundle.loadString('packages/dutiva_design/fonts/Newsreader-OFL.txt');
  yield LicenseEntryWithLineBreaks(const ['Newsreader'], text);
});

/// Builds Wellness's [ThemeData] from a token set: calm, warm and round.
///
/// - Sage owns interaction; clay is the warm second accent and the colour
///   of a problem, as on the web (errors are clay, never red).
/// - Navy is strategic: the header (and hero surfaces) in the dark theme;
///   the page itself is deep green-charcoal, and the light header is the
///   page cream, so the light theme looks untouched.
/// - Cards and sheets are paper on the page: `surface` on `bg`, hairline
///   edges, no elevation.
/// - Shapes follow the web, already round: fields 16, cards 24, sheets
///   and dialogs 32, buttons and chips pills.
/// - Transitions and back gestures are the platform's own.
/// - Mira's palette rides along: the day room in light, the evening room in
///   dark ([MiraPalette]).
ThemeData wellnessTheme(WellnessTokens t, Brightness brightness) {
  final scheme = ColorScheme(
    brightness: brightness,
    primary: t.accent,
    onPrimary: t.accentFg,
    primaryContainer: t.accentSoft,
    onPrimaryContainer: t.text,
    secondary: t.clay,
    onSecondary: t.accentFg,
    secondaryContainer: t.accentSoft,
    onSecondaryContainer: t.text,
    tertiary: t.clay,
    onTertiary: t.accentFg,
    error: t.clay,
    onError: t.accentFg,
    errorContainer: t.claySoft,
    onErrorContainer: t.text,
    surface: t.surface,
    onSurface: t.text,
    surfaceContainerLowest: t.surface2,
    surfaceContainerLow: t.bg,
    surfaceContainer: t.surface,
    surfaceContainerHigh: t.surface,
    surfaceContainerHighest: t.surface,
    onSurfaceVariant: t.text2,
    outline: t.borderStrong,
    outlineVariant: t.border,
  );
  const pill = StadiumBorder();
  final field = OutlineInputBorder(
    borderRadius: BorderRadius.circular(WellnessRadii.control),
    borderSide: BorderSide(color: t.borderStrong),
  );
  final disabled = WidgetStateProperty.resolveWith<Color?>(
    (s) => s.contains(WidgetState.disabled) ? t.text3 : null,
  );
  final base = Typography.material2021(platform: TargetPlatform.android).englishLike;
  final labels = WidgetStateProperty.resolveWith<TextStyle?>(
    (s) => TextStyle(
      fontSize: WellnessTypeScale.label,
      fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
      color: s.contains(WidgetState.selected) ? t.text : t.text2,
    ),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: WellnessFonts.text,
    scaffoldBackgroundColor: t.bg,
    extensions: [t, brightness == Brightness.dark ? MiraPalette.evening : MiraPalette.day],
    dividerColor: t.border,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: t.accent,
      selectionColor: t.accentSoft,
      selectionHandleColor: t.accent,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: t.header,
      foregroundColor: t.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: systemBarsFor(brightness),
      titleTextStyle: wellnessDisplay(color: t.text),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: t.surface,
      indicatorColor: t.accentSoft,
      elevation: 0,
      labelTextStyle: labels,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? t.accentStrong : t.text2),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: t.bg,
      indicatorColor: t.accentSoft,
      selectedIconTheme: IconThemeData(color: t.accentStrong),
      unselectedIconTheme: IconThemeData(color: t.text2),
      selectedLabelTextStyle: TextStyle(
        color: t.text,
        fontSize: WellnessTypeScale.label,
        fontWeight: FontWeight.w600,
      ),
      unselectedLabelTextStyle: TextStyle(color: t.text2, fontSize: WellnessTypeScale.label),
    ),
    cardTheme: CardThemeData(
      color: t.surface,
      elevation: 0,
      // Stacked cards keep a breath between them; a screen that lays cards
      // out itself sets its own margin.
      margin: const EdgeInsets.symmetric(vertical: WellnessSpace.xs),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(WellnessRadii.panel),
        side: BorderSide(color: t.border),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(WellnessRadii.sheet)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.surface,
      modalBackgroundColor: t.surface,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(WellnessRadii.sheet)),
      ),
      dragHandleColor: t.borderStrong,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: t.text,
      contentTextStyle: TextStyle(color: t.bg),
      actionTextColor: t.accentSoft,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(WellnessRadii.control)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.field,
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(borderSide: BorderSide(color: t.accent, width: 2)),
      errorBorder: field.copyWith(borderSide: BorderSide(color: t.clay)),
      focusedErrorBorder: field.copyWith(borderSide: BorderSide(color: t.clay, width: 2)),
      labelStyle: TextStyle(color: t.text2),
      hintStyle: TextStyle(color: t.text3),
      helperStyle: TextStyle(color: t.text3),
      errorStyle: TextStyle(color: t.clay, fontWeight: FontWeight.w500),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: t.accent,
        foregroundColor: t.accentFg,
        disabledBackgroundColor: t.surface2,
        disabledForegroundColor: t.text3,
        minimumSize: const Size(64, 48),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
        shape: pill,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: t.text,
        backgroundColor: t.surface,
        // A control's edge: 3:1 (the accessibility floor), so the strong rung.
        side: BorderSide(color: t.borderStrong),
        minimumSize: const Size(64, 48),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
        shape: pill,
      ).copyWith(foregroundColor: disabled),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: t.accentStrong,
        shape: pill,
      ).copyWith(foregroundColor: disabled),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: t.surface,
      selectedColor: t.accentSoft,
      checkmarkColor: t.accentStrong,
      side: BorderSide(color: t.borderStrong),
      shape: pill,
      labelStyle: TextStyle(color: t.text2, fontWeight: FontWeight.w500),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? t.accent : null,
      ),
    ),
    listTileTheme: ListTileThemeData(iconColor: t.text2, textColor: t.text),
    textTheme: base
        .copyWith(
          labelMedium: base.labelMedium?.copyWith(fontSize: WellnessTypeScale.label),
          bodySmall: base.bodySmall?.copyWith(fontSize: WellnessTypeScale.bodySmall),
          bodyMedium: base.bodyMedium?.copyWith(fontSize: WellnessTypeScale.body, height: 1.5),
          bodyLarge: base.bodyLarge?.copyWith(fontSize: WellnessTypeScale.bodyLarge, height: 1.6),
        )
        .apply(bodyColor: t.text, displayColor: t.text, fontFamily: WellnessFonts.text)
        .copyWith(
          titleLarge: wellnessDisplay(color: t.text),
          headlineMedium: wellnessDisplay(size: WellnessTypeScale.heading, color: t.text),
          headlineLarge: wellnessDisplay(size: WellnessTypeScale.page, color: t.text),
        ),
  );
}
