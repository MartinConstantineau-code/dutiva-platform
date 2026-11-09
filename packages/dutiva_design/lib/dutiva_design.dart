/// Dutiva design system: semantic tokens and the two designed themes.
///
/// Screens read colours through [DutivaTokens.of] by meaning (`panel`,
/// `text2`, `neg`), never as literals, and never branch on the theme.
/// Values are ported from Invest's `src/styles/tokens.css`; dark is the
/// signature, light a designed peer.
library;

import 'package:flutter/material.dart';

/// Semantic colours, one set per theme.
@immutable
class DutivaTokens extends ThemeExtension<DutivaTokens> {
  const DutivaTokens({
    required this.void_,
    required this.floor,
    required this.panel,
    required this.raised,
    required this.line,
    required this.lineStrong,
    required this.text1,
    required this.text2,
    required this.text3,
    required this.signal,
    required this.signalSoft,
    required this.pos,
    required this.neg,
    required this.warn,
    required this.info,
    required this.onFill,
  });

  // ignore: non_constant_identifier_names
  final Color void_;
  final Color floor;
  final Color panel;
  final Color raised;
  final Color line;
  final Color lineStrong;
  final Color text1;
  final Color text2;
  final Color text3;
  final Color signal;
  final Color signalSoft;
  final Color pos;
  final Color neg;
  final Color warn;
  final Color info;
  final Color onFill;

  static const dark = DutivaTokens(
    void_: Color(0xFF06080A),
    floor: Color(0xFF0A0D10),
    panel: Color(0xFF0F1419),
    raised: Color(0xFF151B22),
    line: Color(0xFF1D2530),
    lineStrong: Color(0xFF646E7C),
    text1: Color(0xFFE8EDF2),
    text2: Color(0xFF9AA7B4),
    text3: Color(0xFF7A8794),
    signal: Color(0xFF3DDC84),
    signalSoft: Color(0x1F3DDC84),
    pos: Color(0xFF3DDC84),
    neg: Color(0xFFF4556B),
    warn: Color(0xFFE0A63F),
    info: Color(0xFF53B3E0),
    onFill: Color(0xFF06080A),
  );

  static const light = DutivaTokens(
    void_: Color(0xFFF4F6F7),
    floor: Color(0xFFECEFF1),
    panel: Color(0xFFFFFFFF),
    raised: Color(0xFFFFFFFF),
    line: Color(0xFFD4DAE0),
    lineStrong: Color(0xFF76818E),
    text1: Color(0xFF141A20),
    text2: Color(0xFF4D5A68),
    text3: Color(0xFF5F6B77),
    signal: Color(0xFF0D7A4A),
    signalSoft: Color(0x1A0D7A4A),
    pos: Color(0xFF0D7A4A),
    neg: Color(0xFFC92F47),
    warn: Color(0xFF8A5F0C),
    info: Color(0xFF1A6F99),
    onFill: Color(0xFFFFFFFF),
  );

  static DutivaTokens of(BuildContext context) =>
      Theme.of(context).extension<DutivaTokens>() ?? dark;

  @override
  DutivaTokens copyWith() => this;

  @override
  DutivaTokens lerp(ThemeExtension<DutivaTokens>? other, double t) =>
      t < 0.5 || other is! DutivaTokens ? this : other;
}

/// Tabular figures, so columns of money line up.
const moneyFigures = [FontFeature.tabularFigures()];

/// Spacing scale (logical pixels).
abstract final class Space {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

/// Width at which layouts go two-pane (tablet, laptop window, desktop).
const wideBreakpoint = 840.0;

/// Builds a [ThemeData] from a token set.
ThemeData dutivaTheme(DutivaTokens t, Brightness brightness) {
  final scheme = ColorScheme(
    brightness: brightness,
    primary: t.signal,
    onPrimary: t.onFill,
    secondary: t.info,
    onSecondary: t.onFill,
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
  );
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(8),
    borderSide: BorderSide(color: t.lineStrong),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: t.floor,
    extensions: [t],
    dividerColor: t.line,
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
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: t.line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(borderSide: BorderSide(color: t.signal, width: 2)),
      errorBorder: border.copyWith(borderSide: BorderSide(color: t.neg)),
      labelStyle: TextStyle(color: t.text2),
      helperStyle: TextStyle(color: t.text3),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: t.signal,
        foregroundColor: t.onFill,
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    textTheme: Typography.material2021(platform: TargetPlatform.android).englishLike
        .apply(bodyColor: t.text1, displayColor: t.text1),
  );
}
