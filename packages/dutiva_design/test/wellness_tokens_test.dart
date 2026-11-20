import 'package:dutiva_design/wellness.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tokens_test.dart' show contrast;

/// Pairs below the floor in the web's own palette, measured 2026-11-10. The
/// colours are the Wellness web's (src/index.css); fix them there first,
/// then here, and remove the pair. A new gap, or this one fixed, fails.
///
/// The November 18 palette (cream, near-black navy, metallic gold, fresh
/// green) fixed both gaps that were here: light accent on surface2 and
/// light clay on surface2 now hold 4.5:1, so the set is empty. The web's
/// src/index.css still carries the old values; that file lives in the
/// wellness repo and is out of scope for the Flutter rebuild.
const knownGaps = <String>{};

void main() {
  final gaps = <String>{};
  tearDownAll(() => expect(gaps, knownGaps, reason: 'contrast gaps changed'));

  // The floor the Wellness web states in src/index.css: text, accent and
  // clay at 4.5:1 on the page and every surface; control edges at 3:1.
  for (final (name, t) in [('dark', WellnessTokens.dark), ('light', WellnessTokens.light)]) {
    group('$name theme', () {
      final rungs = {'bg': t.bg, 'surface': t.surface, 'surface2': t.surface2, 'field': t.field};

      test('text, accent and clay hold 4.5:1 on every rung', () {
        final inks = {
          'text': t.text,
          'text2': t.text2,
          'text3': t.text3,
          'accent': t.accent,
          'accentStrong': t.accentStrong,
          'clay': t.clay,
        };
        for (final MapEntry(key: ink, value: fg) in inks.entries) {
          for (final MapEntry(key: rung, value: bg) in rungs.entries) {
            final pair = '$name: $ink on $rung';
            if (contrast(fg, bg) < 4.5) gaps.add(pair);
            if (!knownGaps.contains(pair)) {
              expect(contrast(fg, bg), greaterThanOrEqualTo(4.5), reason: pair);
            }
          }
        }
      });

      test('text holds 4.5:1 on the soft washes', () {
        for (final (wash, bg) in [('accentSoft', t.accentSoft), ('claySoft', t.claySoft)]) {
          expect(contrast(t.text, bg), greaterThanOrEqualTo(4.5), reason: 'text on $wash');
        }
      });

      test("the call's End button: its label (text) 4.5:1 on claySoft, its icon (clay) 3:1", () {
        expect(contrast(t.text, t.claySoft), greaterThanOrEqualTo(4.5), reason: 'End label');
        expect(contrast(t.clay, t.claySoft), greaterThanOrEqualTo(3), reason: 'End icon');
      });

      test('control edges hold 3:1 on the page and the fields', () {
        for (final (rung, bg) in [('bg', t.bg), ('surface', t.surface), ('field', t.field)]) {
          expect(
            contrast(t.borderStrong, bg),
            greaterThanOrEqualTo(3),
            reason: 'borderStrong on $rung',
          );
        }
      });

      test('a filled button\'s label holds 4.5:1, resting and pressed', () {
        expect(contrast(t.accentFg, t.accent), greaterThanOrEqualTo(4.5), reason: 'on accent');
        expect(
          contrast(t.accentFg, t.accentStrong),
          greaterThanOrEqualTo(4.5),
          reason: 'on accentStrong',
        );
      });
    });
  }

  test('Wellness is rounder than Invest, and arrives slowly', () {
    expect(WellnessRadii.control, 16);
    expect(WellnessRadii.panel, 24);
    expect(WellnessRadii.sheet, 32);
    expect(WellnessMotion.fast.inMilliseconds, lessThanOrEqualTo(150));
    expect(WellnessMotion.settle.inMilliseconds, 500);
    expect(wellnessReadingColumn, 720);
  });

  testWidgets('the Wellness theme is round, green-and-gold-led, and shows problems in clay', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: wellnessTheme(WellnessTokens.light, Brightness.light),
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    final theme = Theme.of(context);
    const t = WellnessTokens.light;
    expect(WellnessTokens.of(context), t);
    expect(theme.scaffoldBackgroundColor, t.bg);
    expect(theme.colorScheme.primary, t.accent);
    expect(theme.colorScheme.error, t.clay, reason: 'errors are clay, never red');
    final card = theme.cardTheme.shape! as RoundedRectangleBorder;
    expect(card.borderRadius, BorderRadius.circular(WellnessRadii.panel));
    final dialog = theme.dialogTheme.shape! as RoundedRectangleBorder;
    expect(dialog.borderRadius, BorderRadius.circular(WellnessRadii.sheet));
    expect(theme.filledButtonTheme.style!.shape!.resolve({}), const StadiumBorder());
    expect(theme.textTheme.headlineLarge!.fontFamily, wellnessDisplayFamily);
    // Control edges (outlined buttons, chips) are controls: 3:1 on the surface
    // they sit on, in both themes.
    for (final (tokens, brightness) in [
      (WellnessTokens.light, Brightness.light),
      (WellnessTokens.dark, Brightness.dark),
    ]) {
      final th = wellnessTheme(tokens, brightness);
      final outlined = th.outlinedButtonTheme.style!.side!.resolve({})!.color;
      final chip = th.chipTheme.side!.color;
      for (final (name, edge) in [('outlined button', outlined), ('chip', chip)]) {
        expect(edge.a, 1.0, reason: '$name edge is opaque ($brightness)');
        expect(
          contrast(edge, tokens.surface),
          greaterThanOrEqualTo(3),
          reason: '$name ($brightness)',
        );
      }
    }
    expect(wellnessDisplayFamily, endsWith(WellnessFonts.display));
    expect(theme.textTheme.headlineLarge!.fontFamilyFallback, contains('serif'));
    expect(theme.textTheme.bodyMedium!.fontSize, WellnessTypeScale.body);
  });

  testWidgets('the tokens ride the theme as an extension', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [WellnessTokens.light]),
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(WellnessTokens.of(context), WellnessTokens.light);
  });

  test('Lora, DM Sans and their licences travel in the package', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final font = await rootBundle.load('packages/dutiva_design/fonts/Lora.ttf');
    expect(font.lengthInBytes, greaterThan(100000));
    await (FontLoader(wellnessDisplayFamily)..addFont(Future.value(font))).load();
    final text = await rootBundle.load('packages/dutiva_design/fonts/DMSans-Regular.ttf');
    expect(text.lengthInBytes, greaterThan(40000));
    registerWellnessFontLicenses();
    final licences = await LicenseRegistry.licenses.toList();
    for (final name in ['Lora', 'DM Sans']) {
      final ofl = licences.where((l) => l.packages.contains(name)).single;
      expect(ofl.paragraphs.map((p) => p.text).join(' '), contains('SIL Open Font License'));
    }
  });
}
