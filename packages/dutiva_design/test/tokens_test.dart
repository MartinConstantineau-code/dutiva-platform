import 'dart:math';

import 'package:dutiva_design/dutiva_design.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// WCAG 2 relative luminance of an opaque colour.
double luminance(Color c) {
  double channel(double v) => v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

double contrast(Color a, Color b) {
  final (hi, lo) = (max(luminance(a), luminance(b)), min(luminance(a), luminance(b)));
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  // The contrast floor (Invest BRAND.md, QUALITY.md): measured on every rung.
  for (final (name, t) in [('dark', DutivaTokens.dark), ('light', DutivaTokens.light)]) {
    group('$name theme', () {
      final rungs = {'void': t.void_, 'floor': t.floor, 'panel': t.panel, 'raised': t.raised};

      test('text and status colours hold 4.5:1 on every rung', () {
        final inks = {
          'text1': t.text1,
          'text2': t.text2,
          'text3': t.text3,
          'signal': t.signal,
          'pos': t.pos,
          'neg': t.neg,
          'warn': t.warn,
          'info': t.info,
        };
        for (final MapEntry(key: ink, value: fg) in inks.entries) {
          for (final MapEntry(key: rung, value: bg) in rungs.entries) {
            expect(contrast(fg, bg), greaterThanOrEqualTo(4.5), reason: '$ink on $rung');
          }
        }
      });

      test('the shared accents read as text on every rung and on their fills', () {
        // One palette for every app (ADR-0017, Amended): navy, care gold, clay.
        for (final (ink, fg) in [('navy', t.navy), ('gold', t.gold), ('clay', t.clay)]) {
          for (final MapEntry(key: rung, value: bg) in rungs.entries) {
            expect(contrast(fg, bg), greaterThanOrEqualTo(4.5), reason: '$ink on $rung');
          }
        }
        for (final (fill, bg, own) in [
          ('goldSoft', t.goldSoft, t.gold),
          ('claySoft', t.claySoft, t.clay),
        ]) {
          for (final (ink, fg) in [('text1', t.text1), ('text2', t.text2), ('its accent', own)]) {
            expect(contrast(fg, bg), greaterThanOrEqualTo(4.5), reason: '$ink on $fill');
          }
        }
      });

      test('control borders hold 3:1 on every rung', () {
        for (final MapEntry(key: rung, value: bg) in rungs.entries) {
          expect(
            contrast(t.lineStrong, bg),
            greaterThanOrEqualTo(3),
            reason: 'lineStrong on $rung',
          );
        }
      });

      test('labels on filled controls hold 4.5:1 on every fill', () {
        final fills = {
          'signal': t.signal,
          'pos': t.pos,
          'neg': t.neg,
          'warn': t.warn,
          'info': t.info,
        };
        for (final MapEntry(key: fill, value: bg) in fills.entries) {
          expect(contrast(t.onFill, bg), greaterThanOrEqualTo(4.5), reason: 'onFill on $fill');
        }
      });
    });
  }

  test("the contrast maths matches the calm palette's tightest pairs", () {
    // The calm palette (ADR-0013): text3 on void is the tightest text pair
    // in light, text3 on raised in dark; lineStrong on raised in dark.
    expect(contrast(DutivaTokens.light.text3, DutivaTokens.light.void_), closeTo(5.0, 0.01));
    expect(contrast(DutivaTokens.dark.text3, DutivaTokens.dark.raised), closeTo(6.69, 0.01));
    expect(contrast(DutivaTokens.dark.lineStrong, DutivaTokens.dark.raised), closeTo(3.76, 0.01));
  });

  test('each status has one fixed colour', () {
    final t = DutivaTokens.dark;
    expect(t.status('pending'), t.signal);
    expect(t.status('executed'), t.pos);
    expect(t.status('stale'), t.warn);
    expect(t.status('rejected'), t.neg);
    expect(t.status('queued'), t.info);
    expect(t.status('cancelled'), t.text3);
    expect(t.status('active'), t.text2);
    expect(t.status('anything else'), t.text2);
  });

  test('corners round the way the platforms do, and motion stays short', () {
    // Native shapes (founder's decision, 2026-11-10).
    expect(Radii.control, inInclusiveRange(8, 16));
    expect(Radii.panel, inInclusiveRange(12, 20));
    expect(Radii.sheet, inInclusiveRange(24, 32));
    expect(Motion.fast.inMilliseconds, lessThanOrEqualTo(150));
    expect(TypeScale.hero, inInclusiveRange(28, 32));
    expect(TypeScale.heroSmall, inInclusiveRange(28, 32));
  });

  testWidgets('the theme carries the tokens and the native shapes', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: dutivaTheme(DutivaTokens.light, Brightness.light),
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    final theme = Theme.of(context);
    expect(DutivaTokens.of(context), DutivaTokens.light);
    expect(theme.scaffoldBackgroundColor, DutivaTokens.light.floor);
    final shape = theme.cardTheme.shape! as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(Radii.panel));
    final fab = theme.floatingActionButtonTheme.shape! as RoundedRectangleBorder;
    expect(fab.borderRadius, BorderRadius.circular(Radii.panel));
    expect(
      theme.filledButtonTheme.style!.shape!.resolve({}),
      const StadiumBorder(),
      reason: 'buttons are pills',
    );
    final dialog = theme.dialogTheme.shape! as RoundedRectangleBorder;
    expect(dialog.borderRadius, BorderRadius.circular(Radii.sheet));
    final android =
        theme.pageTransitionsTheme.builders[TargetPlatform.android]!
            as StilledPageTransitionsBuilder;
    final ios =
        theme.pageTransitionsTheme.builders[TargetPlatform.iOS]! as StilledPageTransitionsBuilder;
    expect(android.base, isA<PredictiveBackPageTransitionsBuilder>());
    expect(ios.base, isA<CupertinoPageTransitionsBuilder>());
    // Selections take the accent wash, not the information colour.
    expect(theme.colorScheme.secondaryContainer, DutivaTokens.light.signalSoft);
    expect(theme.chipTheme.selectedColor, DutivaTokens.light.signalSoft);
  });
  testWidgets('a missing DutivaTokens extension follows the surrounding brightness', (
    tester,
  ) async {
    late BuildContext context;
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(brightness),
          theme: brightness == Brightness.dark ? ThemeData.dark() : ThemeData.light(),
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(
        DutivaTokens.of(context).floor,
        brightness == Brightness.dark ? DutivaTokens.dark.floor : DutivaTokens.light.floor,
      );
    }
  });
}
