/// Dutiva Wellness's design tokens and theme: colour, shape, type, spacing
/// and motion for every Wellness client, generated from
/// `tokens/wellness.json`, and [wellnessTheme] over them.
///
/// A separate library from Invest's ([DutivaTokens] in
/// `dutiva_design.dart`): the products have different palettes and colour
/// roles, and a Wellness app imports only its own.
library;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'dutiva_design.dart' show DutivaTokens, systemBarsFor;

export 'dutiva_design.dart' show systemBarsFor;

part 'src/wellness_tokens.g.dart';
part 'src/mira_tokens.g.dart';

/// Lora (OFL), bundled in this package as its two variable files: page and
/// card titles, as the prototype sets them. Its weight is an axis, set
/// from the style.
const wellnessDisplayFamily = 'packages/dutiva_design/${WellnessFonts.display}';

/// Where the bundled face cannot draw a character, the platform's serif.
const wellnessDisplayFallback = ['serif', 'Georgia', 'Noto Serif'];

/// DM Sans (OFL), bundled in four weights: every line that is not a title.
const wellnessTextFamily = 'packages/dutiva_design/${WellnessFonts.text}';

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
  for (final (name, file) in [('Lora', 'Lora-OFL.txt'), ('DM Sans', 'DMSans-OFL.txt')]) {
    final text = await rootBundle.loadString('packages/dutiva_design/fonts/$file');
    yield LicenseEntryWithLineBreaks([name], text);
  }
});

/// Builds Wellness's [ThemeData] from a token set: calm, warm and round.
///
/// - Sage owns interaction; clay is the warm second accent and the colour
///   of a problem, as on the web (errors are clay, never red).
/// - The header (and hero surfaces) is the page colour: the original
///   palette, which the founder kept over the November 18 one.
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
    fontFamily: wellnessTextFamily,
    scaffoldBackgroundColor: t.bg,
    extensions: [t, brightness == Brightness.dark ? MiraPalette.evening : MiraPalette.day],
    dividerColor: t.border,
    pageTransitionsTheme: wellnessPageTransitions,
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
      // In a browser, the page's colour: the strip the browser paints
      // under the page then reads as part of the bar (frame.dart's
      // `bottomBarColor`).
      backgroundColor: kIsWeb ? t.bg : t.surface,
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
      // The prototype's soft lift under a hairline edge.
      elevation: 3,
      shadowColor: t.shadow.withValues(alpha: 0.22),
      surfaceTintColor: Colors.transparent,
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
        minimumSize: const Size(64, 46),
        textStyle: const TextStyle(
          fontFamily: wellnessTextFamily,
          fontSize: WellnessTypeScale.body,
          fontWeight: FontWeight.w700,
        ),
        shape: pill,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: t.text,
        backgroundColor: t.surface,
        // A control's edge: 3:1 (the accessibility floor), so the strong rung.
        side: BorderSide(color: t.borderStrong),
        minimumSize: const Size(64, 46),
        textStyle: const TextStyle(
          fontFamily: wellnessTextFamily,
          fontSize: WellnessTypeScale.body,
          fontWeight: FontWeight.w700,
        ),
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
      labelStyle: TextStyle(
        color: t.text2,
        fontFamily: wellnessTextFamily,
        fontWeight: FontWeight.w600,
      ),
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
        .apply(bodyColor: t.text, displayColor: t.text, fontFamily: wellnessTextFamily)
        .copyWith(
          titleLarge: wellnessDisplay(color: t.text),
          headlineMedium: wellnessDisplay(size: WellnessTypeScale.heading, color: t.text),
          headlineLarge: wellnessDisplay(size: WellnessTypeScale.page, color: t.text),
        ),
  );
}

/// The prototype's gold button: a pill with the gold running light to
/// deep, for the one action a card is about (posting, talking with Mira).
/// The gold four are the same in both themes.
class GoldButton extends StatelessWidget {
  const GoldButton({super.key, required this.label, this.icon, this.onPressed});
  final String label;
  final IconData? icon;

  /// Null draws the button without making it one (inside a larger target).
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final face = Ink(
      decoration: ShapeDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [t.goldTop, t.goldMid, t.goldLow],
          stops: const [0, 0.55, 1],
        ),
        shape: StadiumBorder(side: BorderSide(color: t.goldLow)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon case final i?) ...[
                Icon(i, size: 16, color: t.goldInk),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: t.goldInk,
                    fontSize: WellnessTypeScale.body,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Material(
      type: MaterialType.transparency,
      child: onPressed == null
          ? face
          : InkWell(customBorder: const StadiumBorder(), onTap: onPressed, child: face),
    );
  }
}

/// How a page arrives and leaves, everywhere in Wellness: the
/// platform's own (predictive back on Android, the slide on iOS and
/// macOS, a fade forwards on Windows and Linux; the browser follows the
/// device it runs on). With reduced motion (the system's, or the app's
/// own setting) a page simply appears: Flutter's transitions don't ask.
///
/// Measured in a phone's browser (2026-11-19): the slide was no cheaper
/// than the fade forwards. A page's cost is building and first drawing
/// it, not the transition.
const PageTransitionsTheme wellnessPageTransitions = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: _StillWhenReduced(PredictiveBackPageTransitionsBuilder()),
    TargetPlatform.iOS: _StillWhenReduced(CupertinoPageTransitionsBuilder()),
    TargetPlatform.macOS: _StillWhenReduced(CupertinoPageTransitionsBuilder()),
    TargetPlatform.windows: _StillWhenReduced(FadeForwardsPageTransitionsBuilder()),
    TargetPlatform.linux: _StillWhenReduced(FadeForwardsPageTransitionsBuilder()),
    TargetPlatform.fuchsia: _StillWhenReduced(FadeForwardsPageTransitionsBuilder()),
  },
);

/// [base], unless motion is reduced: then the page is just there (the
/// back gesture still works where [base] gives one).
class _StillWhenReduced extends PageTransitionsBuilder {
  const _StillWhenReduced(this.base);
  final PageTransitionsBuilder base;

  @override
  Duration get transitionDuration => base.transitionDuration;

  /// The page beneath moves as [base] moves it (the fade forwards slides
  /// it out), and stays put with reduced motion.
  @override
  DelegatedTransitionBuilder? get delegatedTransition {
    final inner = base.delegatedTransition;
    if (inner == null) return null;
    return (context, animation, secondaryAnimation, allowSnapshotting, child) =>
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
        ? child
        : inner(context, animation, secondaryAnimation, allowSnapshotting, child);
  }

  @override
  Duration get reverseTransitionDuration => base.reverseTransitionDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    return base.buildTransitions(route, context, animation, secondaryAnimation, child);
  }
}
