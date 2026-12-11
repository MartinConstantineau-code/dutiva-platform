// Sheets and dialogs hold still when motion is reduced (motionStyle):
// Flutter's own don't check the setting.

import 'package:dutiva_design/wellness.dart';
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
          TextButton(
            key: const ValueKey('date'),
            onPressed: () => showAccessibleDatePicker(
              context: context,
              initialDate: DateTime(2026),
              firstDate: DateTime(2025),
              lastDate: DateTime(2027),
            ),
            child: const Text('date'),
          ),
          TextButton(
            key: const ValueKey('popup'),
            onPressed: () => showAccessibleCupertinoModalPopup<void>(
              context: context,
              builder: (_) => const SizedBox(height: 120, child: Text('popup')),
            ),
            child: const Text('popup'),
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

  testWidgets('platform pickers and popups finish arriving at once when motion is reduced', (
    tester,
  ) async {
    double opacityOf(Finder what) => tester
        .widgetList<FadeTransition>(find.ancestor(of: what, matching: find.byType(FadeTransition)))
        .fold(1.0, (v, f) => v * f.opacity.value);

    await tester.pumpWidget(_app(reduced: true));
    await tester.tap(find.byKey(const ValueKey('date')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(opacityOf(find.byType(DatePickerDialog)), 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(reduced: true));
    await tester.tap(find.byKey(const ValueKey('popup')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final arrived = tester.getTopLeft(find.text('popup').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getTopLeft(find.text('popup').last), arrived);
  });
}
