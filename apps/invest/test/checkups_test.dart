// Check-ups (phase 2), over the fake core: each holding's reason with the
// server's status, a question answered (an unanswered one never reads as
// fine), one added, a reached one removed only with its reason, alerts
// triaged, and Today's holdings by check-up state. A check-up written
// for a holding without one, changed (off track: with its reason) and
// deleted; alert rules made, changed, switched off and deleted, and one
// that drafts orders kept as it is. Phone and laptop, English and French,
// light and dark.

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_invest/checkup_forms.dart';
import 'package:dutiva_invest/checkups_screen.dart';
import 'package:dutiva_invest/settings.dart';
import 'package:dutiva_invest/strings.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show laptop, openTab, pumpApp;
import 'fake_core.dart';

Future<void> openCheckups(WidgetTester tester, {bool french = false}) async {
  await openTab(tester, S.checkupsTab, french: french);
  expect(find.byType(CheckupsScreen), findsOneWidget);
}

/// Scrolls Check-ups (down, then up) until [key] is built.
Future<Finder> seeKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  final list = find.byKey(const ValueKey('checkups-list'));
  if (f.evaluate().isEmpty && list.evaluate().isNotEmpty) {
    final scrollable = find.descendant(of: list, matching: find.byType(Scrollable)).first;
    try {
      await tester.scrollUntilVisible(f, 200, scrollable: scrollable, maxScrolls: 30);
    } on StateError {
      await tester.scrollUntilVisible(f, -200, scrollable: scrollable, maxScrolls: 60);
    }
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  return f;
}

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.tap(await seeKey(tester, key));
  await tester.pumpAndSettle();
}

/// Opens a collapsed section (goals, topics, the alert rules) when closed:
/// a closed section's content is not in the tree, so an absent content key
/// says the toggle needs one tap.
Future<void> openSection(WidgetTester tester, String contentKey, String toggleKey) async {
  if (find.byKey(ValueKey(contentKey)).evaluate().isEmpty) {
    await tapKey(tester, toggleKey);
  }
}

/// Opens one check-up's detailed card from its triage row, opening its
/// fixed group first when the row is collapsed away.
Future<void> openCheckupDetail(WidgetTester tester, String id) async {
  if (find.byKey(ValueKey('checkup-$id')).evaluate().isNotEmpty) return;
  if (find.byKey(ValueKey('checkup-row-$id')).evaluate().isEmpty) {
    final symbol = id == 't1'
        ? 'SHOP'
        : id == 't2'
        ? 'XEQT'
        : 'VTI';
    final field = find.byKey(const ValueKey('checkups-search'));
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, symbol);
    await tester.pumpAndSettle();
  }
  await tapKey(tester, 'checkup-row-$id');
  expect(find.byKey(ValueKey('checkup-$id')), findsOneWidget);
}

/// Taps a control in an open form, scrolled into view first. The field
/// being typed in lets go first: a focused field keeps its caret in view,
/// and would scroll a long form back to it.
Future<void> tapIn(WidgetTester tester, String key) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('triage leads with the next step; filters, search and fixed groups work', (
    tester,
  ) async {
    await pumpApp(tester, size: laptop);
    await openCheckups(tester);
    expect(find.byKey(const ValueKey('checkups-triage-summary')), findsOneWidget);
    expect(find.text('Start with SHOP.TO.'), findsOneWidget);
    expect(find.text('1 position needs you.'), findsOneWidget);
    expect(find.byKey(const ValueKey('checkup-row-t1')), findsOneWidget);
    expect(find.byKey(const ValueKey('checkup-row-t2')), findsNothing);

    await tapKey(tester, 'checkups-group-toggle-ontrack');
    expect(find.byKey(const ValueKey('checkup-row-t2')), findsOneWidget);
    expect(find.text(InvestCheckups.positionCol.en.toUpperCase()), findsWidgets);
    expect(find.text(InvestCheckups.nextStepCol.en.toUpperCase()), findsWidgets);

    await tester.enterText(find.byKey(const ValueKey('checkups-search')), 'XEQT');
    await tester.pumpAndSettle();
    expect(find.text('1 of 2 positions match'), findsOneWidget);
    expect(find.byKey(const ValueKey('checkup-row-t2')), findsOneWidget);
    expect(find.byKey(const ValueKey('checkup-row-t1')), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('checkups-search')), '');
    await tester.pumpAndSettle();
    await tapKey(tester, 'checkups-filter-waiting');
    expect(find.text('0 of 2 positions match'), findsOneWidget);
    expect(find.byKey(const ValueKey('checkups-group-waiting')), findsOneWidget);
    await tapKey(tester, 'checkups-filter-needs');
    expect(find.text('1 of 2 positions match'), findsOneWidget);
    expect(find.byKey(const ValueKey('checkup-row-t1')), findsOneWidget);
    expect(find.byKey(const ValueKey('checkup-row-t2')), findsNothing);
  });

  testWidgets('compact rows keep the scan dense and the choice persists', (tester) async {
    final (_, prefs, written) = await pumpApp(tester);
    await openCheckups(tester);
    expect(prefs.checkupsCompact, isFalse);
    expect(find.text(InvestCheckups.gapsOne.en), findsOneWidget);

    await tapKey(tester, 'checkups-compact-toggle');
    expect(prefs.checkupsCompact, isTrue);
    expect(written[checkupsCompactKey], 'on');
    expect(find.text(InvestCheckups.gapsOne.en), findsNothing);

    await tapKey(tester, 'checkups-compact-toggle');
    expect(prefs.checkupsCompact, isFalse);
    expect(written[checkupsCompactKey], isNull);
    expect(find.text(InvestCheckups.gapsOne.en), findsOneWidget);
  });

  testWidgets('the needs-you group shows three rows first, then more or fewer', (tester) async {
    final core = FakeCore();
    for (final symbol in ['ABC', 'DEF', 'GHI', 'JKL']) {
      await core.saveCheckup(
        CheckupInput(
          assetClass: 'equity',
          symbol: symbol,
          thesis: 'A reason.',
          intent: 'core',
          drivers: const [],
        ),
      );
    }
    await pumpApp(tester, core: core);
    await openCheckups(tester);
    int rowCount() => tester.widgetList<InkWell>(find.byType(InkWell)).where((w) {
      final key = w.key;
      return key is ValueKey<String> && key.value.startsWith('checkup-row-');
    }).length;
    expect(rowCount(), 3);
    await tapKey(tester, 'checkups-show-more-needs');
    expect(rowCount(), 5);
    await tapKey(tester, 'checkups-show-fewer-needs');
    expect(rowCount(), 3);
  });

  testWidgets('a waiting question never reads as fine; answering it goes to the server', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    await openCheckups(tester);
    await openCheckupDetail(tester, 't1');
    expect(find.text(statusLabel('awaiting').en), findsWidgets);
    expect(find.text(InvestCheckups.gapsOne.en), findsWidgets);
    expect(find.text('Do its managers still expect growth?'), findsOneWidget);
    // On track has its own line, from the web's words.
    await openCheckupDetail(tester, 't2');
    expect(find.text(InvestCommon.verdictOk.en), findsOneWidget);
    await openCheckupDetail(tester, 't1');
    await tester.ensureVisible(find.byKey(const ValueKey('answer-c1-unsure')));
    await tester.pumpAndSettle();
    await tapKey(tester, 'answer-c1-unsure');
    expect(core.answers, [('t1', 'c1', 'unsure')]);
    expect(find.text(InvestCheckups.answerSaved.en), findsOneWidget);
    // Answered: the buttons go, and the line says what was said.
    expect(find.byKey(const ValueKey('answer-c1-yes')), findsNothing);
  });

  testWidgets('offline, an answer says it needs a connection and nothing is kept', (tester) async {
    final core = FakeCore()..onlineFailure = const Failure(kind: FailureKind.offline, code: '');
    await pumpApp(tester, core: core);
    await openCheckups(tester);
    await openCheckupDetail(tester, 't1');
    await tapKey(tester, 'answer-c1-yes');
    expect(core.answers, isEmpty);
    expect(find.text(InvestCheckups.offline.en), findsOneWidget);
    expect(find.byKey(const ValueKey('answer-c1-yes')), findsOneWidget);
  });

  testWidgets('a question added, in French, dark, on a laptop', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, size: laptop, theme: ThemeMode.dark, language: 'fr');
    await openCheckups(tester, french: true);
    await openCheckupDetail(tester, 't1');
    expect(find.text('Ses dirigeants prévoient-ils encore de la croissance?'), findsOneWidget);
    await tapKey(tester, 'add-check-t1');
    await tapIn(tester, 'check-save');
    expect(find.text(InvestCheckups.questionInvalid.fr), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('check-question')), 'Toujours rentable?');
    await tester.tap(find.text(InvestCheckups.kindBreak.fr));
    await tester.pumpAndSettle();
    await tapIn(tester, 'check-save');
    final (thesis, check, reason) = core.savedChecks.single;
    expect(
      (thesis, check.id, check.question, check.bucket, reason),
      ('t1', null, 'Toujours rentable?', 'break', null),
    );
    expect(find.text('Toujours rentable?'), findsOneWidget);
  });

  testWidgets('removing a reached question asks why, and keeps the reason', (tester) async {
    final core = FakeCore()..reached = true;
    await pumpApp(tester, core: core);
    await openCheckups(tester);
    await openCheckupDetail(tester, 't1');
    await tapKey(tester, 'remove-c1');
    await tester.tap(find.text(InvestCheckups.remove.en).last);
    await tester.pumpAndSettle();
    expect(find.text(InvestCheckups.reasonHint.en), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('rewrite-reason')), 'The business changed.');
    await tester.tap(find.byKey(const ValueKey('rewrite-reason-save')));
    await tester.pumpAndSettle();
    expect(core.removed, [('t1', 'c1', 'The business changed.')]);
    expect(find.text('Do its managers still expect growth?'), findsNothing);
  });

  testWidgets('goals, topics and rules read the server; alerts are triaged', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    await openCheckups(tester);
    final list = find.descendant(
      of: find.byKey(const ValueKey('checkups-list')),
      matching: find.byType(Scrollable),
    );
    await openSection(tester, 'goals', 'goals-toggle');
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('goals')),
      300,
      scrollable: list.first,
    );
    expect(find.text('“Keep cash at 10%”'), findsOneWidget);
    expect(find.text('Now 11.8%. Target: at least 10%.'), findsOneWidget);
    await openSection(tester, 'topics', 'topics-toggle');
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('topics')),
      300,
      scrollable: list.first,
    );
    expect(find.text('The Canadian dollar'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('alerts')),
      300,
      scrollable: list.first,
    );
    await openSection(tester, 'rule-add', 'rules-toggle');
    await tester.scrollUntilVisible(find.text('Weight limit'), 300, scrollable: list.first);
    expect(find.text('Weight limit'), findsOneWidget);
    await tapKey(tester, 'alert-seen-al1');
    expect(find.byKey(const ValueKey('alert-seen-al1')), findsNothing);
    await tapKey(tester, 'alert-dismiss-al1');
    expect(core.triaged, [('al1', 'acknowledged'), ('al1', 'dismissed')]);
    expect(find.text(InvestCheckups.alertsNone.en), findsOneWidget);
  });

  testWidgets('alerts sharing one condition roll up: the sentence once, positions under it', (
    tester,
  ) async {
    final core = FakeCore()..twinAlerts = true;
    await pumpApp(tester, core: core);
    await openCheckups(tester);
    final list = find.descendant(
      of: find.byKey(const ValueKey('checkups-list')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('alerts')),
      300,
      scrollable: list.first,
    );
    await tester.pumpAndSettle();
    // The repeated condition reads once, as the group's header.
    expect(find.text('My gain or loss since I bought is below -20.0%.'), findsOneWidget);
    // Each position keeps its own observed line, without the repetition.
    expect(find.text("ETH — Today it's -26.8%."), findsOneWidget);
    expect(find.text("SOL — Today it's -30.2%."), findsOneWidget);
    // A lone alert keeps its whole text.
    expect(find.text('VTI is above your weight limit'), findsOneWidget);
  });

  testWidgets('Today lists holdings by check-up state and leads to the question', (tester) async {
    await pumpApp(tester, language: 'fr', theme: ThemeMode.dark);
    final card = find.byKey(const ValueKey('held-by-state'));
    await tester.scrollUntilVisible(card, 200, scrollable: find.byType(Scrollable).first);
    // Reference starts closed; one tap opens it.
    expect(find.text(InvestCommon.groupAwaiting.fr), findsNothing);
    await tester.tap(find.byKey(const ValueKey('held-by-state-toggle')));
    await tester.pumpAndSettle();
    expect(find.text(InvestCommon.groupAwaiting.fr), findsOneWidget);
    expect(find.text(InvestCommon.groupNotChecked.fr), findsOneWidget);
    expect(find.text('VTI (${InvestCheckups.noCheckup.fr})'), findsOneWidget);
    expect(find.text(InvestCheckups.attnOne.fr), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('open-checkups')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-checkups')));
    await tester.pumpAndSettle();
    expect(find.byType(CheckupsScreen), findsOneWidget);
  });

  testWidgets('a check-up written for a holding without one, in French, on a laptop', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, size: laptop, language: 'fr');
    await openCheckups(tester, french: true);
    await tapKey(tester, 'checkup-write');
    expect(find.byType(CheckupForm), findsOneWidget);
    // The holding without one is offered first.
    expect(
      tester.widget<ChoiceChip>(find.byKey(const ValueKey('checkup-pick-VTI'))).selected,
      isTrue,
    );
    await tapIn(tester, 'checkup-save');
    expect(find.text(InvestCheckups.thesisInvalid.fr), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('checkup-thesis')),
      'Le marché américain entier, à faible coût.',
    );
    await tester.tap(find.byKey(const ValueKey('checkup-role')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(InvestCheckups.intent['income']!.fr).last);
    await tester.pumpAndSettle();
    await tapIn(tester, 'checkup-save');
    final saved = core.savedCheckups.single;
    expect(
      (saved.id, saved.symbol, saved.assetClass, saved.intent),
      (null, 'VTI', 'etf', 'income'),
    );
    expect(find.byType(CheckupForm), findsNothing);
    expect(find.text(InvestCheckups.saved.fr), findsOneWidget);
    expect(await seeKey(tester, 'checkup-new-t0'), findsOneWidget);
    expect(find.text('“Le marché américain entier, à faible coût.”'), findsOneWidget);
  });

  testWidgets('one already written says so', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    await openCheckups(tester);
    await tapKey(tester, 'checkup-write');
    await tester.enterText(find.byKey(const ValueKey('checkup-symbol')), 'shop.to');
    await tester.enterText(find.byKey(const ValueKey('checkup-thesis')), 'Merchants.');
    await tapIn(tester, 'checkup-save');
    expect(find.text(InvestCheckups.exists.en), findsOneWidget);
    expect(core.savedCheckups, isEmpty);
  });

  testWidgets('changing an off-track check-up asks why; deleting one asks first', (tester) async {
    final core = FakeCore();
    await core.answerCheck('t1', 'c1', 'no');
    await pumpApp(tester, core: core, theme: ThemeMode.dark);
    await openCheckups(tester);
    await openCheckupDetail(tester, 't1');
    await tapKey(tester, 'edit-checkup-t1');
    await tester.enterText(
      find.byKey(const ValueKey('checkup-thesis')),
      'Merchants keep moving online, and margins grow.',
    );
    await tapIn(tester, 'checkup-save');
    expect(find.text(InvestCheckups.reasonHint.en), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('rewrite-reason')),
      'Margins matter more now.',
    );
    await tester.tap(find.byKey(const ValueKey('rewrite-reason-save')));
    await tester.pumpAndSettle();
    expect(core.savedCheckups.single.reason, 'Margins matter more now.');
    expect(find.text('“Merchants keep moving online, and margins grow.”'), findsOneWidget);

    await tapKey(tester, 'checkup-row-t1');
    await openCheckupDetail(tester, 't2');
    await tapKey(tester, 'edit-checkup-t2');
    await tapIn(tester, 'checkup-delete');
    expect(find.text(InvestCheckups.deleteBody.en), findsOneWidget);
    await tester.tap(find.text(InvestCheckups.deleteCheckup.en).last);
    await tester.pumpAndSettle();
    expect(core.deletedCheckups, {'t2'});
    expect(find.byKey(const ValueKey('checkup-t2')), findsNothing);
    expect(find.text(InvestCheckups.deleted.en), findsOneWidget);
  });

  testWidgets('alert rules: one made, one changed, one off; one that drafts orders stays', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    await openCheckups(tester);
    await openSection(tester, 'rule-add', 'rules-toggle');
    await tapKey(tester, 'rule-add');
    expect(find.byType(RuleForm), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('rule-name')), 'Big drop');
    await tester.enterText(find.byKey(const ValueKey('rule-value-0')), '-5');
    await tapIn(tester, 'rule-save');
    final made = core.savedRules.single;
    expect(
      (made.id, made.name, made.cadence, made.enabled, made.watchlist),
      (null, 'Big drop', 'daily', true, true),
    );
    final c = made.conditions.single;
    expect(
      (c.metric, c.op, c.value, c.title),
      ('day_change_pct', 'lt', '-5', 'Today’s move below -5%'),
    );
    expect(find.text(InvestCheckups.ruleSaved.en), findsOneWidget);
    expect(find.text('Today’s move below -5%'), findsOneWidget);

    // A change keeps the condition's id; new thresholds get new words.
    await tapKey(tester, 'rule-r1');
    await tester.enterText(find.byKey(const ValueKey('rule-value-0')), '35');
    await tapIn(tester, 'rule-save');
    final changed = core.savedRules.last;
    expect(changed.id, 'r1');
    expect(
      (changed.conditions.single.id, changed.conditions.single.title),
      ('r1c1', 'Share of the portfolio above 35%'),
    );

    await tapKey(tester, 'rule-switch-r1');
    expect(core.rules.firstWhere((r) => r.id == 'r1').enabled, isFalse);

    // The one that drafts orders: on, off or deleted, nothing else.
    await tapKey(tester, 'rule-r2');
    expect(find.byKey(const ValueKey('rule-locked')), findsOneWidget);
    expect(find.byKey(const ValueKey('rule-save')), findsNothing);
    await tapIn(tester, 'rule-delete');
    await tester.tap(find.text(InvestCheckups.ruleDelete.en).last);
    await tester.pumpAndSettle();
    expect(core.rules.map((r) => r.id), ['r1', 'new-r1']);
    expect(find.byKey(const ValueKey('rule-r2')), findsNothing);
  });

  testWidgets('a rule saved offline says it needs a connection and stays open', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, language: 'fr');
    await openCheckups(tester, french: true);
    await openSection(tester, 'rule-add', 'rules-toggle');
    await tapKey(tester, 'rule-add');
    await tester.enterText(find.byKey(const ValueKey('rule-name')), 'Forte baisse');
    await tester.enterText(find.byKey(const ValueKey('rule-value-0')), '-5');
    core.onlineFailure = const Failure(kind: FailureKind.offline, code: '');
    await tapIn(tester, 'rule-save');
    expect(find.text(InvestCheckups.writeOffline.fr), findsOneWidget);
    expect(find.byType(RuleForm), findsOneWidget);
    expect(core.savedRules, isEmpty);
  });
}
