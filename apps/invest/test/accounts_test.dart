// Accounts, over the fake core: one added (its kind and currency, no cash
// yet) and renamed; offline, the form stays open and says why; the
// preview book adds none. Phone and laptop, English and French.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_invest/account_form.dart';
import 'package:dutiva_invest/strings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show laptop, openPortfolio, pumpApp;
import 'fake_core.dart';

Future<void> openAddAccount(WidgetTester tester) async {
  final add = find.byKey(const ValueKey('account-add'));
  await tester.scrollUntilVisible(add, 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(add);
  await tester.pumpAndSettle();
  await tester.tap(add);
  await tester.pumpAndSettle();
  expect(find.byType(AccountForm), findsOneWidget);
}

/// Taps a control in an open form, scrolled into view first.
Future<void> tapIn(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an account added, practice in US dollars, then renamed', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    await openPortfolio(tester);
    await openAddAccount(tester);
    await tapIn(tester, 'account-save');
    expect(find.text(S.accountNameInvalid.en), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('account-name')), ' US practice ');
    await tester.tap(find.text(S.practice.en));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USD'));
    await tester.pumpAndSettle();
    await tapIn(tester, 'account-save');
    expect(core.addedAccounts, [('US practice', 'paper', 'USD')]);
    expect(find.byType(AccountForm), findsNothing);
    expect(find.text(S.accountAdded.en), findsOneWidget);
    final card = find.descendant(of: find.byType(InkWell), matching: find.text('US practice'));
    await tester.scrollUntilVisible(card, 200, scrollable: find.byType(Scrollable).first);
    expect(find.text(S.practice.en), findsOneWidget);

    // Its page: renamed there.
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('account-rename')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('account-name')), 'US cash');
    await tapIn(tester, 'account-save');
    expect(core.renamedAccounts, {'new-a1': 'US cash'});
    expect(find.text('US cash'), findsWidgets);
    expect(find.text(S.accountRenamed.en), findsOneWidget);
  });

  testWidgets('offline, in French on a laptop, the form stays open and says why', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, size: laptop, language: 'fr');
    await openPortfolio(tester, french: true);
    await openAddAccount(tester);
    await tester.enterText(find.byKey(const ValueKey('account-name')), 'CELI');
    core.onlineFailure = const Failure(kind: FailureKind.offline, code: '');
    await tapIn(tester, 'account-save');
    expect(find.text(S.accountOffline.fr), findsOneWidget);
    expect(find.byType(AccountForm), findsOneWidget);
    expect(core.addedAccounts, isEmpty);
  });

  testWidgets('the preview book adds no account', (tester) async {
    await pumpApp(tester, preview: true);
    await openPortfolio(tester);
    expect(find.byKey(const ValueKey('account-add')), findsNothing);
  });
}
