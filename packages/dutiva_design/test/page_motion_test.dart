// Pages arrive with the platform's transition, and simply appear when
// motion is reduced (the system's setting or the app's own), which
// Flutter's own transitions don't check.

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
    builder: (context) => Center(
      child: TextButton(
        onPressed: () =>
            Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('next')))),
        child: const Text('go'),
      ),
    ),
  ),
);

void main() {
  testWidgets('a page moves in, and appears at once when motion is reduced', (tester) async {
    await tester.pumpWidget(_app(reduced: false));
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.hasRunningAnimations, isTrue, reason: 'the platform transition runs');
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(reduced: true));
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // The page is fully there: nothing slides, fades or scales it.
    expect(find.text('next'), findsOneWidget);
    final opacities = tester.widgetList<FadeTransition>(
      find.ancestor(of: find.text('next'), matching: find.byType(FadeTransition)),
    );
    expect(opacities.every((f) => f.opacity.value == 1), isTrue);
    final slides = tester.widgetList<SlideTransition>(
      find.ancestor(of: find.text('next'), matching: find.byType(SlideTransition)),
    );
    expect(slides.every((s) => s.position.value == Offset.zero), isTrue);
  }, variant: TargetPlatformVariant.all());
}
