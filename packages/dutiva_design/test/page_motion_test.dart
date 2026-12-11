// Pages arrive with the platform's transition, and simply appear when
// motion is reduced (the system's setting or the app's own), which
// Flutter's own transitions don't check.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_design/motion.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app({required bool reduced, required ThemeData theme}) => MaterialApp(
  theme: theme,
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
  test('the app-level reduced-motion setting stills route durations and helpers', () {
    final before = MotionPreference.reducedMotion;
    MotionPreference.reducedMotion = () => true;
    addTearDown(() => MotionPreference.reducedMotion = before);
    const builder = StilledPageTransitionsBuilder(PredictiveBackPageTransitionsBuilder());
    expect(builder.transitionDuration, Duration.zero);
    expect(builder.reverseTransitionDuration, Duration.zero);
  });

  testWidgets('the app-level reduced-motion setting stills implicit durations', (tester) async {
    final before = MotionPreference.reducedMotion;
    MotionPreference.reducedMotion = () => true;
    addTearDown(() => MotionPreference.reducedMotion = before);
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(motionDuration(context, Motion.fast), Duration.zero);
    expect(motionStyle(context), isNotNull);
  });
  for (final (name, theme) in [
    ('shared', dutivaTheme(DutivaTokens.light, Brightness.light)),
    ('wellness', wellnessTheme(WellnessTokens.light, Brightness.light)),
  ]) {
    testWidgets('a $name page moves in, and appears at once when motion is reduced', (
      tester,
    ) async {
      await tester.pumpWidget(_app(reduced: false, theme: theme));
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.hasRunningAnimations, isTrue, reason: 'the platform transition runs');
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(reduced: true, theme: theme));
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
}
