// The guided annual review (A10.5): due from thirty days before its day,
// it starts a draft from the Charter in force and walks the web's order:
// the tests first, the goals, the drop rehearsed again, what changes and
// why, then signing again with every test answered. Phone and laptop,
// English and French, light and dark.

import 'package:dutiva_invest/charter_review.dart';
import 'package:dutiva_invest/charter_screen.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show laptop, openYou, pumpApp;
import 'fake_core.dart';

Future<void> tap(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) {
    final list = find.byType(ListView).last;
    await tester.scrollUntilVisible(
      f,
      200,
      scrollable: find.descendant(of: list, matching: find.byType(Scrollable)).first,
    );
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// A Charter in force, its review due, with one test written.
FakeCore dueCore() {
  final core = FakeCore()..reviewDue = true;
  core.draftBody = null;
  return core;
}

Future<void> openReview(WidgetTester tester, FakeCore core, {bool french = false}) async {
  await openYou(tester, french: french);
  await tap(tester, find.byKey(const ValueKey('charter-card')));
  expect(find.byType(CharterScreen), findsOneWidget);
  // The draft the review signs starts from the Charter in force; give it a
  // test, as a signed Charter would have.
  core.startDraftWith = (body) {
    (body['governance'] as Map)['falsification'] = [
      {'id': 'f1', 'text': 'If the house fund falls behind two years running.'},
      {'id': 'f2', 'text': ' '},
    ];
  };
  await tap(tester, find.byKey(const ValueKey('charter-review')));
  expect(find.byType(CharterReviewScreen), findsOneWidget);
}

void main() {
  testWidgets('a review that is due walks the tests first, then signs with each answered', (
    tester,
  ) async {
    final core = dueCore();
    await pumpApp(tester, core: core);
    await openReview(tester, core);
    expect(core.draftCalls.first.$1, 'start');
    expect(find.byKey(const ValueKey('review-step-0')), findsOneWidget);
    // A blank test isn't asked.
    expect(find.byKey(const ValueKey('test-f2-held')), findsNothing);
    final next = find.byKey(const ValueKey('review-next'));
    expect(tester.widget<FilledButton>(next).onPressed, isNull);
    await tap(tester, find.byKey(const ValueKey('test-f1-held')));
    await tap(tester, next);
    // The goals as the server last read them.
    expect(find.byKey(const ValueKey('review-goal-g1')), findsOneWidget);
    await tap(tester, next);
    // The drop, rehearsed again in the builder's own article.
    expect(find.byKey(const ValueKey('article-body-a3')), findsOneWidget);
    await tap(tester, next);
    expect(find.text(InvestCharterBuilder.reviewDiffNone.en), findsOneWidget);
    expect(tester.widget<FilledButton>(next).onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('review-reason')),
      'My goals moved and my tests held, so I keep the plan and sign it again for another year '
      'of the same rules.',
    );
    await tester.pumpAndSettle();
    await tap(tester, next);
    await tester.enterText(find.byKey(const ValueKey('review-name')), 'Sam');
    await tester.pumpAndSettle();
    await tap(tester, next);
    final call = core.charterCalls.last;
    expect(call.$1, 'review');
    final (draftId, name, answers) = call.$2! as (String, String, List<(String, String)>);
    expect((draftId, name), ('draft-1', 'Sam'));
    expect(answers, [('f1', 'held')]);
    expect(find.byType(CharterReviewScreen), findsNothing);
  });

  testWidgets('the review names what changed (French, dark, laptop)', (tester) async {
    final core = dueCore()..draftChanged = ['a5', 'a8'];
    await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark, size: laptop);
    await openReview(tester, core, french: true);
    await tap(tester, find.byKey(const ValueKey('test-f1-unclear')));
    for (var i = 0; i < 3; i++) {
      await tap(tester, find.byKey(const ValueKey('review-next')));
    }
    expect(
      find.text(
        InvestCharterBuilder.reviewDiffParts.fr.replaceAll(
          '{parts}',
          '${InvestCharterArticles.a5.fr}, ${InvestCharterArticles.a8.fr}',
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('no review offered when none is due', (tester) async {
    await pumpApp(tester, core: FakeCore());
    await openYou(tester);
    await tap(tester, find.byKey(const ValueKey('charter-card')));
    expect(find.byKey(const ValueKey('charter-review')), findsNothing);
  });
}
