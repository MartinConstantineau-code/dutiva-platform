// Sheets and dialogs hold still when motion is reduced (motionStyle):
// Flutter's own don't check the setting.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_wellness/adaptive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app({required bool reduced}) => MaterialApp(
  theme: wellnessTheme(WellnessTokens.light, Brightness.light),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
    child: child!,
  ),
  home: Builder(
    builder: (context) => Scaffold(
      body: Column(
        children: [
          TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              sheetAnimationStyle: motionStyle(context),
              builder: (_) => const SizedBox(height: 200, child: Text('sheet')),
            ),
            child: const Text('sheet'),
          ),
          TextButton(
            onPressed: () => showAdaptiveDialog<void>(
              context: context,
              animationStyle: motionStyle(context),
              builder: (_) => const AlertDialog(content: Text('dialog')),
            ),
            child: const Text('dialog'),
          ),
        ],
      ),
    ),
  ),
);

void main() {
  for (final what in ['sheet', 'dialog']) {
    testWidgets('a $what animates in, and is simply there when motion is reduced', (tester) async {
      // Where its words sit one frame after it was asked for, and once
      // everything has settled.
      // How visible its words are: every fade above them, multiplied.
      double shown() => tester
          .widgetList<FadeTransition>(
            find.ancestor(of: find.text(what).last, matching: find.byType(FadeTransition)),
          )
          .fold(1.0, (v, f) => v * f.opacity.value);
      Future<((Offset, double), (Offset, double))> opened({required bool reduced}) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(_app(reduced: reduced));
        await tester.tap(find.text(what));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        final early = (tester.getTopLeft(find.text(what).last), shown());
        await tester.pumpAndSettle();
        return (early, (tester.getTopLeft(find.text(what).last), shown()));
      }

      final (moving, moved) = await opened(reduced: false);
      expect(moving, isNot(moved), reason: 'the platform animation runs');
      final (still, settled) = await opened(reduced: true);
      expect(still, settled, reason: 'already where it settles');
    });
  }
}
