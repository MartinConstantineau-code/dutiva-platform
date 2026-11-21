// The Charter (phase 5): drop mode puts the holder's own words first on
// Today, the decision log asks how it went, and a draft is signed with a
// name and a reason. Phone and laptop, English and French, light and dark.

import 'package:dutiva_invest/charter_screen.dart';
import 'package:dutiva_invest/strings.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show laptop, openYou, pumpApp;
import 'fake_core.dart';

Future<void> tap(WidgetTester tester, Finder f) async {
  final list = find.byKey(const ValueKey('charter-list'));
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

Future<void> openCharterScreen(WidgetTester tester, {bool french = false}) async {
  await openYou(tester, french: french);
  await tap(tester, find.byKey(const ValueKey('charter-card')));
  expect(find.byType(CharterScreen), findsOneWidget);
}

void main() {
  testWidgets('in drop mode, Today shows the plan in the holder\'s words first', (tester) async {
    final core = FakeCore()..charterState = 'stress';
    await pumpApp(tester, core: core);
    final card = find.byKey(const ValueKey('drop-card'));
    expect(card, findsOneWidget);
    expect(find.text('“I read my check-ups before I sell anything.”'), findsOneWidget);
    // The plan comes before the money check-in and the value.
    expect(
      tester.getTopLeft(card).dy,
      lessThan(tester.getTopLeft(find.text(S.checkinKicker.en.toUpperCase())).dy),
    );
    await tap(tester, find.text(InvestCharter.openCharter.en));
    expect(find.text(InvestCharter.states['stress']!.en), findsOneWidget);
  });

  testWidgets('not in drop mode: no drop card', (tester) async {
    await pumpApp(tester, core: FakeCore());
    expect(find.byKey(const ValueKey('drop-card')), findsNothing);
  });

  testWidgets('a decision asks how it went, and the answer goes to the server (French, dark)', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
    await openCharterScreen(tester, french: true);
    expect(find.text(InvestCharter.states['in_policy']!.fr), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('outcome-dec1-partly')));
    expect(core.charterCalls.last.$1, 'answer');
    expect(find.text(InvestCharter.outcomes['partly']!.fr), findsOneWidget);
  });

  testWidgets('signing a draft takes a name and a reason of twenty words, on a laptop', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, size: laptop);
    await openCharterScreen(tester);
    final sign = find.byKey(const ValueKey('charter-sign-button'));
    await tester.enterText(find.byKey(const ValueKey('charter-name')), 'Sam');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(sign).onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('charter-reason')),
      'I moved my house goal two years later, so the portfolio can hold more equity '
      'for longer and I can ride out a deeper drop',
    );
    await tester.pumpAndSettle();
    await tap(tester, sign);
    expect(core.charterCalls.last.$1, 'sign');
    expect(find.text(InvestCharter.signed.en), findsOneWidget);
  });
}
