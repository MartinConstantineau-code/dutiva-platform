import 'package:dutiva_design/hr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens_test.dart' show contrast;

void main() {
  // HR's accents (ADR-0019, decision 7) hold the floor on the shared base's
  // surfaces, in both themes: text 4.5:1, a care card's edge 3:1.
  for (final (name, t, a) in [
    ('dark', DutivaTokens.dark, HrAccents.dark),
    ('light', DutivaTokens.light, HrAccents.light),
  ]) {
    group('$name theme', () {
      final rungs = {'void': t.void_, 'floor': t.floor, 'panel': t.panel, 'raised': t.raised};

      test('navy and care gold read as text on every rung', () {
        for (final MapEntry(key: rung, value: bg) in rungs.entries) {
          expect(contrast(a.navy, bg), greaterThanOrEqualTo(4.5), reason: 'navy on $rung');
          expect(contrast(a.care, bg), greaterThanOrEqualTo(4.5), reason: 'care on $rung');
        }
      });

      test('the chrome carries its text and the gold of the name', () {
        expect(contrast(a.onChrome, a.chrome), greaterThanOrEqualTo(4.5));
        expect(contrast(a.chromeGold, a.chrome), greaterThanOrEqualTo(4.5));
      });

      test('a care card holds its text and its edge', () {
        for (final (ink, fg) in [('text1', t.text1), ('text2', t.text2), ('care', a.care)]) {
          expect(contrast(fg, a.careSoft), greaterThanOrEqualTo(4.5), reason: '$ink on careSoft');
        }
        for (final MapEntry(key: rung, value: bg) in rungs.entries) {
          expect(contrast(a.care, bg), greaterThanOrEqualTo(3), reason: 'care edge on $rung');
        }
      });
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('the ${brightness.name} HR theme is the shared theme with HR\'s accents', (
      tester,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          theme: hrTheme(brightness),
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      final dark = brightness == Brightness.dark;
      expect(DutivaTokens.of(context), dark ? DutivaTokens.dark : DutivaTokens.light);
      expect(HrAccents.of(context), dark ? HrAccents.dark : HrAccents.light);
      // Titles in Lora; body text in the platform's own font.
      final textTheme = Theme.of(context).textTheme;
      expect(textTheme.titleLarge!.fontFamily, hrDisplayFamily);
      expect(textTheme.headlineSmall!.fontFamily, hrDisplayFamily);
      expect(textTheme.bodyMedium!.fontFamily, isNot(hrDisplayFamily));
      // The one shared green drives primary actions, not HR's navy.
      expect(
        Theme.of(context).colorScheme.primary,
        (dark ? DutivaTokens.dark : DutivaTokens.light).signal,
      );
    });
  }
}
