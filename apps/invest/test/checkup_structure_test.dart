// A check-up's structure (the web's investment thesis principles), over
// the fake core: the kind of bet, the normal drop, the next review, what
// it isn't betting on and what must go right on its card, with what's
// left to finish and what's worth fixing; a check-up written with all of
// it (blank parts show as left to finish, and Today groups it "To
// finish"); a business check given how it's measured (loosening a
// reached one asks why); its history under the holder's days; goals and
// topics written, changed and removed. Phone and laptop, English and
// French, light and dark.

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_invest/checkup_forms.dart';
import 'package:dutiva_invest/checkups_screen.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show laptop, pumpApp;
import 'checkups_test.dart'
    show openCheckupDetail, openCheckups, seeKey, tapIn, tapKey, openSection;
import 'fake_core.dart';

/// Picks [option] in the dropdown under [key], in an open form.
Future<void> pick(WidgetTester tester, String key, String option) async {
  await tapIn(tester, key);
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a card says the kind of bet, the drop, the review and what must go right', (
    tester,
  ) async {
    await pumpApp(tester);
    await openCheckups(tester);
    await openCheckupDetail(tester, 't1');
    final card = find.byKey(const ValueKey('checkup-t1'));
    Finder inCard(String text) => find.descendant(of: card, matching: find.text(text));
    expect(inCard('Kind of bet: Priced for perfection'), findsOneWidget);
    expect(inCard('A normal drop: 40–60% from a high'), findsOneWidget);
    expect(
      inCard('Next review: Next results report · Feb 12, 2027 (expected, from market data)'),
      findsOneWidget,
    );
    expect(inCard('Not betting on: A takeover'), findsOneWidget);
    expect(inCard('• Sales grow over 20% a year'), findsOneWidget);
    expect(inCard('Quality · check by Jun 30, 2027'), findsOneWidget);
    // Only a suggestion: nothing to finish, so it's still checked.
    expect(find.byKey(const ValueKey('to-finish-t1')), findsNothing);
    expect(inCard('• Write “Why I own it” in 60 to 120 words (it has 4).'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('check-detail-c1')).evaluate().single.widget,
      isA<Text>().having(
        (t) => t.data,
        'detail',
        'Revenue growth below 15% · 2 quarters in a row · Results report',
      ),
    );
    // XEQT.TO is finished: no lines about what's left.
    await openCheckupDetail(tester, 't2');
    expect(find.byKey(const ValueKey('worth-fixing-t2')), findsNothing);
    expect(find.text('Kind of bet: Index or ETF'), findsOneWidget);
  });

  testWidgets('a check-up written with its structure; what’s left shows, in French', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
    await openCheckups(tester, french: true);
    await tapKey(tester, 'checkup-write');
    await tester.enterText(
      find.byKey(const ValueKey('checkup-thesis')),
      'Le marché américain entier, à faible coût.',
    );
    await tester.pump();
    expect(find.text('7 mots — visez 60 à 120.'), findsOneWidget);
    // A kind of bet brings its usual drop and role.
    await pick(tester, 'checkup-archetype', InvestThesis.archetype['index']!.fr);
    expect(find.text(InvestThesis.archetypeHint['index']!.fr), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('checkup-drop-from'))).controller!.text,
      '20',
    );
    // A normal drop the wrong way round is caught before anything goes.
    await tester.enterText(find.byKey(const ValueKey('checkup-drop-to')), '10');
    await tapIn(tester, 'checkup-save');
    expect(find.text(InvestThesis.drawdownInvalid.fr), findsOneWidget);
    expect(core.savedCheckups, isEmpty);
    await tester.enterText(find.byKey(const ValueKey('checkup-drop-to')), '35');
    await tapIn(tester, 'driver-add');
    await tester.enterText(
      find.byKey(const ValueKey('driver-text-0')),
      'Les entreprises américaines continuent de croître',
    );
    FilledButton save() => tester.widget<FilledButton>(find.byKey(const ValueKey('checkup-save')));
    // A visible impossible date is not silently saved as blank; the write
    // stays unavailable until it is corrected.
    await tester.enterText(find.byKey(const ValueKey('driver-date-0')), '2027-02-30');
    await tester.pump();
    expect(save().onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('driver-date-0')), '2027-06-30');
    await tester.pump();
    expect(save().onPressed, isNotNull);
    await pick(tester, 'checkup-review', InvestThesis.reviewKind['date']!.fr);
    await tester.enterText(find.byKey(const ValueKey('checkup-review-date')), '2027-02-30');
    await tester.pump();
    expect(save().onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('checkup-review-date')), '2027-03-01');
    await tester.pump();
    expect(save().onPressed, isNotNull);
    await tester.enterText(find.byKey(const ValueKey('checkup-not-betting')), 'Un seul secteur');
    await tapIn(tester, 'checkup-save');
    final saved = core.savedCheckups.single;
    expect(
      (
        saved.symbol,
        saved.archetype,
        saved.intent,
        saved.drawdownMin,
        saved.drawdownMax,
        saved.reviewKind,
        saved.reviewDate,
        saved.notBettingOn,
      ),
      ('VTI', 'index', 'core', '20', '35', 'date', '2027-03-01', 'Un seul secteur'),
    );
    expect(saved.drivers.single.text, 'Les entreprises américaines continuent de croître');
    expect(saved.drivers.single.checkpointDate, '2027-06-30');
    // One thing must go right where 2 are needed: not ready yet.
    await seeKey(tester, 'checkup-new-t0');
    expect(find.text(InvestThesis.notReadyLineOne.fr), findsWidgets);
    expect(find.byKey(const ValueKey('to-finish-new-t0')), findsOneWidget);
    expect(
      find.text('• Nommez 2 à 4 choses qui doivent bien aller (vous en avez 1).'),
      findsOneWidget,
    );
  });

  testWidgets('Today groups a check-up with something left to finish', (tester) async {
    final core = FakeCore();
    await core.saveCheckup(
      const CheckupInput(
        assetClass: 'etf',
        symbol: 'VTI',
        thesis: 'The whole US market, cheaply.',
        intent: 'core',
        drivers: [],
      ),
    );
    await pumpApp(tester, core: core);
    final card = find.byKey(const ValueKey('held-by-state'));
    await tester.scrollUntilVisible(card, 200, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const ValueKey('held-finish')), findsOneWidget);
    expect(find.text(InvestCommon.groupToFinish.en), findsOneWidget);
  });

  testWidgets('a check given how it’s measured; loosening a reached one asks why', (tester) async {
    final core = FakeCore()..reached = true;
    await pumpApp(tester, core: core, size: laptop);
    await openCheckups(tester);
    await openCheckupDetail(tester, 't1');
    await tapKey(tester, 'edit-check-c1');
    expect(find.byType(CheckForm), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('check-level')), '10');
    await pick(tester, 'check-persistence', InvestThesis.persistence['1_quarter']!.en);
    expect(
      find.text('Reads as: Revenue growth below 10% · for a quarter · Results report'),
      findsOneWidget,
    );
    await tapIn(tester, 'check-save');
    expect(find.text(InvestCheckups.reasonHint.en), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('rewrite-reason')),
      'Growth slowed by design.',
    );
    await tester.tap(find.byKey(const ValueKey('rewrite-reason-save')));
    await tester.pumpAndSettle();
    final (thesis, check, reason) = core.savedChecks.single;
    expect(
      (thesis, check.id, check.driverId, check.operator_, check.threshold, check.persistence),
      ('t1', 'c1', 'd1', '<', '10', '1_quarter'),
    );
    expect(reason, 'Growth slowed by design.');
    expect(find.text(InvestThesis.checkSaved.en), findsOneWidget);
    expect(find.text('Revenue growth below 10% · for a quarter · Results report'), findsOneWidget);
  });

  testWidgets('a new check without anything to test says to add what must go right', (
    tester,
  ) async {
    final core = FakeCore();
    await core.saveCheckup(
      const CheckupInput(
        assetClass: 'etf',
        symbol: 'VTI',
        thesis: 'The whole US market.',
        intent: 'core',
        drivers: [],
      ),
    );
    await pumpApp(tester, core: core);
    await openCheckups(tester);
    await openCheckupDetail(tester, 'new-t0');
    await tapKey(tester, 'add-check-new-t0');
    expect(find.byKey(const ValueKey('check-no-drivers')), findsOneWidget);
    expect(find.byKey(const ValueKey('check-driver')), findsNothing);
  });

  testWidgets('history: days, answers and status changes marked, saves merged', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    await openCheckups(tester);
    await openCheckupDetail(tester, 't1');
    await tapKey(tester, 'history-t1');
    expect(find.byType(CheckupHistory), findsOneWidget);
    expect(core.historyAsked, [('t1', 'en')]);
    expect(find.text('History of SHOP.TO'), findsOneWidget);
    expect(find.text('Nov 20, 2026'), findsOneWidget);
    expect(find.text('Nov 2, 2026'), findsOneWidget);
    expect(find.text('Answered “Yes”'), findsOneWidget);
    expect(find.text('Do its managers still expect growth?'), findsWidgets);
    expect(find.text('Edited check-up questions · 2 saves'), findsOneWidget);
    expect(find.text('Added “Revenue growth below 15%”'), findsOneWidget);
    expect(find.text('Not checked yet → On track'), findsOneWidget);
    expect(find.text('Added as Growth'), findsOneWidget);
    await tapIn(tester, 'history-close');
    expect(find.byType(CheckupHistory), findsNothing);

    // One with none says so.
    await openCheckupDetail(tester, 't2');
    await tapKey(tester, 'history-t2');
    expect(find.text(InvestThesis.histEmpty.en), findsOneWidget);
  });

  testWidgets('goals: one added, one changed, one removed', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    await openCheckups(tester);
    await openSection(tester, 'goal-add', 'goals-toggle');
    await tapKey(tester, 'goal-add');
    expect(find.byType(GoalForm), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('goal-title')), 'At most 20% in one holding');
    await pick(tester, 'goal-metric', InvestCheckups.metric['max_weight_pct']!.en);
    await tester.tap(find.text(InvestThesis.goalAtMost.en));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('goal-target')), 'twenty');
    await tapIn(tester, 'goal-save');
    expect(find.text(InvestThesis.goalTargetInvalid.en), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('goal-target')), '20%');
    await tester.enterText(find.byKey(const ValueKey('goal-deadline')), '2027-02-30');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('goal-save'))).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('goal-deadline')), '2027-06-30');
    await tester.pump();
    expect(
      tester.widget<FilledButton>(find.byKey(const ValueKey('goal-save'))).onPressed,
      isNotNull,
    );
    await tapIn(tester, 'goal-save');
    final made = core.savedGoals.single;
    expect(
      (made.id, made.title, made.metric, made.op, made.target, made.deadline),
      (null, 'At most 20% in one holding', 'max_weight_pct', 'lte', '20', '2027-06-30'),
    );
    expect(find.text(InvestThesis.goalSaved.en), findsOneWidget);
    expect(find.text('“At most 20% in one holding”'), findsOneWidget);

    await tapKey(tester, 'goal-g1');
    await tester.enterText(find.byKey(const ValueKey('goal-target')), '12');
    await tapIn(tester, 'goal-save');
    expect((core.savedGoals.last.id, core.savedGoals.last.target), ('g1', '12'));

    await tapKey(tester, 'goal-g1');
    await tapIn(tester, 'goal-delete');
    await tester.tap(find.text(InvestThesis.goalDelete.en).last);
    await tester.pumpAndSettle();
    expect(core.goals.map((g) => g.id), ['new-g1']);
    expect(find.text(InvestThesis.goalDeleted.en), findsOneWidget);
  });

  testWidgets('topics: one looked at, one added for a holding, one removed, in French', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, language: 'fr', size: laptop);
    await openCheckups(tester, french: true);
    await seeKey(tester, 'topics');
    expect(find.text('1 n’a pas été revu depuis plus de 45 jours.'), findsOneWidget);
    await tapKey(tester, 'topic-looked-s1');
    expect(core.reviewedTopics, ['s1']);
    expect(find.byKey(const ValueKey('topics-stale')), findsNothing);
    expect(find.byKey(const ValueKey('topic-looked-s1')), findsNothing);

    await tapKey(tester, 'topic-add');
    expect(find.byType(TopicForm), findsOneWidget);
    await tester.tap(find.text(InvestCheckups.direction['tailwind']!.fr));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('topic-note')), 'Les taux d’intérêt baissent');
    await tapIn(tester, 'topic-holding-XEQT.TO');
    await tapIn(tester, 'topic-save');
    final made = core.savedTopics.single;
    expect(
      (made.id, made.theme, made.direction, made.note),
      (null, 'economy', 'tailwind', 'Les taux d’intérêt baissent'),
    );
    expect(made.symbols, ['XEQT.TO']);
    expect(find.text('Les taux d’intérêt baissent'), findsOneWidget);

    await tapKey(tester, 'topic-s1');
    await tapIn(tester, 'topic-delete');
    await tester.tap(find.text(InvestThesis.topicDelete.fr).last);
    await tester.pumpAndSettle();
    expect(core.topics.map((t) => t.id), ['new-s1']);
  });
}
