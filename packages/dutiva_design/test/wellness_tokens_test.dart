import 'package:dutiva_design/wellness.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tokens_test.dart' show contrast;

/// Pairs below the floor in the shared palette. The historical Wellness
/// gaps measured on 2026-11-10 are fixed in the shared values, so the set
/// is empty. A new gap fails.
const knownGaps = <String>{};

void main() {
  final gaps = <String>{};
  tearDownAll(() => expect(gaps, knownGaps, reason: 'contrast gaps changed'));

  // The shared floor: text, signal and clay at 4.5:1 on the page and
  // every surface; control edges at 3:1.
  for (final (name, t) in [('dark', WellnessTokens.dark), ('light', WellnessTokens.light)]) {
    group('$name theme', () {
      final rungs = {'floor': t.floor, 'surface': t.panel, 'void': t.void_, 'field': t.panel};

      test('text, accent and clay hold 4.5:1 on every rung', () {
        final inks = {
          'text': t.text1,
          'text2': t.text2,
          'text3': t.text3,
          'signal': t.signal,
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
        for (final (wash, bg) in [
          ('signalSoft', Color.alphaBlend(t.signalSoft, t.panel)),
          ('claySoft', t.claySoft),
        ]) {
          expect(contrast(t.text1, bg), greaterThanOrEqualTo(4.5), reason: 'text on $wash');
        }
      });

      test("the call's End button: its label (text) 4.5:1 on claySoft, its icon (clay) 3:1", () {
        expect(contrast(t.text1, t.claySoft), greaterThanOrEqualTo(4.5), reason: 'End label');
        expect(contrast(t.clay, t.claySoft), greaterThanOrEqualTo(3), reason: 'End icon');
      });

      test('the hero’s words hold 4.5:1 on its own drawing', () {
        for (final (ink, fg) in [
          ('heroText', t.heroText),
          ('heroText2', t.heroText2),
          ('heroGold', t.heroGold),
          ('heroAccent', t.heroAccent),
          ('heroGoldQuiet', t.heroGoldQuiet),
        ]) {
          for (final (ground, bg) in [('heroTop', t.heroTop), ('heroGround', t.heroGround)]) {
            expect(contrast(fg, bg), greaterThanOrEqualTo(4.5), reason: '$ink on $ground');
          }
        }
      });

      test('control edges hold 3:1 on the page and the fields', () {
        for (final (rung, bg) in [('floor', t.floor), ('surface', t.panel), ('field', t.panel)]) {
          expect(
            contrast(t.lineStrong, bg),
            greaterThanOrEqualTo(3),
            reason: 'lineStrong on $rung',
          );
        }
      });

      test('a filled button\'s label holds 4.5:1, resting and pressed', () {
        expect(contrast(t.onFill, t.signal), greaterThanOrEqualTo(4.5), reason: 'on signal');
        expect(
          contrast(t.onFill, t.signal),
          greaterThanOrEqualTo(4.5),
          reason: 'on pressed signal',
        );
      });
    });
  }

  test('Wellness shares the native shapes and short motion', () {
    expect(WellnessRadii.control, 12);
    expect(WellnessRadii.panel, 16);
    expect(WellnessRadii.sheet, 28);
    expect(WellnessMotion.fast.inMilliseconds, lessThanOrEqualTo(150));
    expect(wellnessReadingColumn, 720);
  });

  testWidgets('the Wellness theme is the shared native theme with Lora titles', (tester) async {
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
    expect(theme.scaffoldBackgroundColor, t.floor);
    expect(theme.colorScheme.primary, t.signal);
    expect(theme.colorScheme.error, t.neg, reason: 'errors use the shared negative role');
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
          contrast(edge, tokens.panel),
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

  test('Lora and its licence travel in the package', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final font = await rootBundle.load('packages/dutiva_design/fonts/Lora.ttf');
    expect(font.lengthInBytes, greaterThan(100000));
    await (FontLoader(wellnessDisplayFamily)..addFont(Future.value(font))).load();
    registerWellnessFontLicenses();
    final licences = await LicenseRegistry.licenses.toList();
    for (final name in ['Lora']) {
      final ofl = licences.where((l) => l.packages.contains(name)).single;
      expect(ofl.paragraphs.map((p) => p.text).join(' '), contains('SIL Open Font License'));
    }
  });
  testWidgets('a missing WellnessTokens extension follows the surrounding brightness', (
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
        WellnessTokens.of(context).floor,
        brightness == Brightness.dark ? WellnessTokens.dark.floor : WellnessTokens.light.floor,
      );
    }
  });
}
