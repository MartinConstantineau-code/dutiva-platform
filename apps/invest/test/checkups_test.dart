// Check-ups (phase 2), over the fake core: each holding's reason with the
// server's status, a question answered (an unanswered one never reads as
// fine), one added, a reached one removed only with its reason, alerts
// triaged, and Today's holdings by check-up state. Phone and laptop,
// English and French, light and dark.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_invest/checkups_screen.dart';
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

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  final list = find.byKey(const ValueKey('checkups-list'));
  if (f.evaluate().isEmpty && list.evaluate().isNotEmpty) {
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

void main() {
  testWidgets('a waiting question never reads as fine; answering it goes to the server', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    await openCheckups(tester);
    expect(find.text(statusLabel('awaiting').en), findsOneWidget);
    expect(find.text(InvestCheckups.gapsOne.en), findsOneWidget);
    expect(find.text('Do its managers still expect growth?'), findsOneWidget);
    // On track has its own line, from the web's words.
    await tester.scrollUntilVisible(
      find.text(InvestCommon.verdictOk.en),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('checkups-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text(InvestCommon.verdictOk.en), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('answer-c1-unsure')),
      -200,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('checkups-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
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
    await tapKey(tester, 'answer-c1-yes');
    expect(core.answers, isEmpty);
    expect(find.text(InvestCheckups.offline.en), findsOneWidget);
    expect(find.byKey(const ValueKey('answer-c1-yes')), findsOneWidget);
  });

  testWidgets('a question added, in French, dark, on a laptop', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, size: laptop, theme: ThemeMode.dark, language: 'fr');
    await openCheckups(tester, french: true);
    expect(find.text('Ses dirigeants prévoient-ils encore de la croissance?'), findsOneWidget);
    await tapKey(tester, 'add-check-t1');
    await tester.tap(find.byKey(const ValueKey('check-save')));
    await tester.pumpAndSettle();
    expect(find.text(InvestCheckups.questionInvalid.fr), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('check-question')), 'Toujours rentable?');
    await tester.tap(find.text(InvestCheckups.kindBreak.fr));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('check-save')));
    await tester.pumpAndSettle();
    expect(core.added, [('t1', 'Toujours rentable?', 'break')]);
    expect(find.text('Toujours rentable?'), findsOneWidget);
  });

  testWidgets('removing a reached question asks why, and keeps the reason', (tester) async {
    final core = FakeCore()..reached = true;
    await pumpApp(tester, core: core);
    await openCheckups(tester);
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
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('alerts')),
      300,
      scrollable: list.first,
    );
    expect(find.text('“Keep cash at 10%”'), findsOneWidget);
    expect(find.text('Now 11.8%. Target: at least 10%.'), findsOneWidget);
    expect(find.text('The Canadian dollar'), findsOneWidget);
    expect(find.text('Weight limit'), findsOneWidget);
    await tapKey(tester, 'alert-seen-al1');
    expect(find.byKey(const ValueKey('alert-seen-al1')), findsNothing);
    await tapKey(tester, 'alert-dismiss-al1');
    expect(core.triaged, [('al1', 'acknowledged'), ('al1', 'dismissed')]);
    expect(find.text(InvestCheckups.alertsNone.en), findsOneWidget);
  });

  testWidgets('Today lists holdings by check-up state and leads to the question', (tester) async {
    await pumpApp(tester, language: 'fr', theme: ThemeMode.dark);
    final card = find.byKey(const ValueKey('held-by-state'));
    await tester.scrollUntilVisible(card, 200, scrollable: find.byType(Scrollable).first);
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
}
