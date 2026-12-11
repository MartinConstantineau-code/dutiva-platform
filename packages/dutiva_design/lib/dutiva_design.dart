/// Dutiva design system: Invest's semantic tokens and its two designed
/// themes. Wellness's tokens are in `wellness.dart`.
///
/// The tokens are generated from `tokens/invest.json` (the one source every
/// Invest client shares) into `src/tokens.g.dart`: run `dart run tool/gen_tokens.dart`
/// after changing them. Screens read colours through [DutivaTokens.of] by
/// meaning (`panel`, `text2`, `neg`), never as literals, and never branch on
/// the theme. Dark is the signature; light is a designed peer.
library;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

export 'motion.dart';

part 'src/tokens.g.dart';

/// Tabular figures, so columns of money line up.
const moneyFigures = [FontFeature.tabularFigures()];

/// [base], unless motion is reduced: then the page is just there (the back
/// gesture still works where [base] gives one). Shared so every product's
/// page changes follow the member's or the device's reduced-motion choice.
class StilledPageTransitionsBuilder extends PageTransitionsBuilder {
  const StilledPageTransitionsBuilder(this.base);
  final PageTransitionsBuilder base;

  @override
  Duration get transitionDuration => base.transitionDuration;

  /// The page beneath moves as [base] moves it, and stays put with reduced
  /// motion.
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

/// The style for a data value (an amount, a balance): tabular figures, so
/// columns of money line up. It uses the platform's own font, as native
/// finance apps do. [Fonts.data] (JetBrains Mono) is not bundled, and the
/// system monospace that would stand in for it reads as typewriter text,
/// not native (seen on the Android emulator, 2026-11-10).
TextStyle dataStyle({double size = TypeScale.data, Color? color, FontWeight? weight}) =>
    TextStyle(fontFeatures: moneyFigures, fontSize: size, color: color, fontWeight: weight);

/// System bars drawn over the app (edge to edge), with icons that read on
/// the theme: light icons on dark, dark on light.
SystemUiOverlayStyle systemBarsFor(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
    statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    statusBarBrightness: brightness,
    systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
  );
}

/// Builds a [ThemeData] from a token set.
///
/// Shapes are native: rounded the way Android and iOS round (founder's
/// decision, 2026-11-10). Page transitions and back gestures are the
/// platform's own: predictive back on Android, swipe back on iOS.
ThemeData dutivaTheme(DutivaTokens t, Brightness brightness) {
  final scheme = ColorScheme(
    brightness: brightness,
    primary: t.signal,
    onPrimary: t.onFill,
    secondary: t.info,
    onSecondary: t.onFill,
    // Selections (chips, segmented buttons, the navigation indicator) ride
    // the accent wash: signal owns interaction, info only informs.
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
  const pill = StadiumBorder();
  final field = OutlineInputBorder(
    borderRadius: BorderRadius.circular(Radii.control),
    borderSide: BorderSide(color: t.lineStrong),
  );
  // Disabled controls dim to text3 on their surface, never to a faded accent.
  final disabled = WidgetStateProperty.resolveWith<Color?>(
    (s) => s.contains(WidgetState.disabled) ? t.text3 : null,
  );
  final base = Typography.material2021(platform: TargetPlatform.android).englishLike;
  final labels = WidgetStateProperty.resolveWith<TextStyle?>(
    (s) => TextStyle(
      fontSize: TypeScale.label,
      fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
      color: s.contains(WidgetState.selected) ? t.text1 : t.text2,
    ),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: Fonts.text,
    scaffoldBackgroundColor: t.floor,
    extensions: [t],
    dividerColor: t.line,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: StilledPageTransitionsBuilder(
          PredictiveBackPageTransitionsBuilder(),
        ),
        TargetPlatform.iOS: StilledPageTransitionsBuilder(CupertinoPageTransitionsBuilder()),
        TargetPlatform.macOS: StilledPageTransitionsBuilder(CupertinoPageTransitionsBuilder()),
        TargetPlatform.windows: StilledPageTransitionsBuilder(FadeForwardsPageTransitionsBuilder()),
        TargetPlatform.linux: StilledPageTransitionsBuilder(FadeForwardsPageTransitionsBuilder()),
        TargetPlatform.fuchsia: StilledPageTransitionsBuilder(FadeForwardsPageTransitionsBuilder()),
      },
    ),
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
      systemOverlayStyle: systemBarsFor(brightness),
    ),
    navigationBarTheme: NavigationBarThemeData(
      // In a browser, the page's colour: the strip the browser paints
      // under the page then reads as part of the bar (frame.dart's
      // `bottomBarColor`).
      backgroundColor: kIsWeb ? t.floor : t.panel,
      indicatorColor: t.signalSoft,
      elevation: 0,
      labelTextStyle: labels,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? t.signal : t.text2),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: t.floor,
      indicatorColor: t.signalSoft,
      selectedIconTheme: IconThemeData(color: t.signal),
      unselectedIconTheme: IconThemeData(color: t.text2),
      selectedLabelTextStyle: TextStyle(
        color: t.text1,
        fontSize: TypeScale.label,
        fontWeight: FontWeight.w600,
      ),
      unselectedLabelTextStyle: TextStyle(color: t.text2, fontSize: TypeScale.label),
    ),
    cardTheme: CardThemeData(
      color: t.panel,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.panel),
        side: BorderSide(color: t.line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.raised,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sheet)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.raised,
      modalBackgroundColor: t.raised,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.sheet)),
      ),
      dragHandleColor: t.lineStrong,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.control)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(borderSide: BorderSide(color: t.signal, width: 2)),
      errorBorder: field.copyWith(borderSide: BorderSide(color: t.neg)),
      focusedErrorBorder: field.copyWith(borderSide: BorderSide(color: t.neg, width: 2)),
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
        shape: pill,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: t.text1,
        side: BorderSide(color: t.lineStrong),
        minimumSize: const Size(64, 48),
        shape: pill,
      ).copyWith(foregroundColor: disabled),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: t.signal,
        shape: pill,
      ).copyWith(foregroundColor: disabled),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: t.signal,
      foregroundColor: t.onFill,
      elevation: 2,
      highlightElevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.panel)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: t.panel,
      selectedColor: t.signalSoft,
      checkmarkColor: t.signal,
      side: BorderSide(color: t.lineStrong),
      shape: pill,
      labelStyle: TextStyle(color: t.text1),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? t.signal : null,
      ),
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
