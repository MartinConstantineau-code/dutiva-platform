import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_economie/app.dart';
import 'package:dutiva_economie/core_port.dart';
import 'package:dutiva_economie/workspace.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeCore implements EconomieCorePort {
  FakeCore({List<Account> accounts = const [], AccountSummary? summary})
    : heldAccounts = accounts,
      summary = summary ?? _emptySummary;

  final List<Account> heldAccounts;
  final AccountSummary summary;

  static const _emptySummary = AccountSummary(
    liquidCashMinor: 0,
    savingsMinor: 0,
    creditCardOwedMinor: 0,
    payoffReserveMinor: 0,
    shortfallMinor: 0,
    netSpendableCashMinor: 0,
    archivedNonzeroBalances: [],
  );

  @override
  Future<List<Account>> accounts() async => heldAccounts;

  @override
  Future<AccountSummary> accountSummary() async => summary;
}

Account account({int balance = 123456}) => Account(
  id: 'account-1',
  name: 'Everyday',
  accountType: AccountType.chequing,
  currency: 'CAD',
  balanceMinor: balance,
  creditLimitMinor: 0,
  createdAtMs: 1,
  updatedAtMs: 1,
);

Future<Workspace> boot(FakeCore core) => Workspace.open(core);

Future<void> pumpEconomie(
  WidgetTester tester,
  FakeCore core, {
  Locale? locale,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final workspace = boot(core);
  await tester.pumpWidget(
    EconomieApp(
      boot: workspace,
      prefs: Prefs(locale: locale, access: const AccessSettings({AccessSetting.lowStimulation})),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('narrow shell shows the four restored destinations and manual cash truth', (
    tester,
  ) async {
    final core = FakeCore(
      accounts: [account()],
      summary: const AccountSummary(
        liquidCashMinor: 123456,
        savingsMinor: 0,
        creditCardOwedMinor: 0,
        payoffReserveMinor: 0,
        shortfallMinor: 0,
        netSpendableCashMinor: 123456,
        archivedNonzeroBalances: [],
      ),
    );
    await pumpEconomie(tester, core);

    expect(find.text('Today'), findsWidgets);
    expect(find.text('Activity'), findsOneWidget);
    expect(find.text('Goals'), findsOneWidget);
    expect(find.text('Coach'), findsOneWidget);
    expect(find.text('Tracked cash'), findsOneWidget);
    expect(find.text('CA\$1,234.56'), findsOneWidget);
    expect(find.textContaining('not live bank truth'), findsOneWidget);
  });

  testWidgets('wide shell uses a rail and keeps honest previews non-functional', (tester) async {
    await pumpEconomie(tester, FakeCore(accounts: [account()]), size: const Size(1100, 800));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(find.text('Coach').first);
    await tester.pumpAndSettle();
    expect(find.text('Planned — not available yet'), findsOneWidget);
    expect(find.textContaining('does not use AI'), findsOneWidget);
  });

  testWidgets('French shell uses the catalogue', (tester) async {
    await pumpEconomie(tester, FakeCore(), locale: const Locale('fr', 'CA'));
    expect(find.text('Aujourd’hui'), findsWidgets);
    expect(find.text('Activité'), findsOneWidget);
    expect(find.text('Objectifs'), findsOneWidget);
    expect(find.text('Privé et local d’abord'), findsOneWidget);
  });

  testWidgets('quiet settings open from Today and expose real access controls', (tester) async {
    await pumpEconomie(tester, FakeCore());
    await tester.tap(find.byKey(const ValueKey('today-settings')));
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsWidgets);
    expect(find.text('Comfort and access'), findsOneWidget);
    expect(find.byKey(const ValueKey('access-low_stimulation')), findsOneWidget);
    expect(find.byKey(const ValueKey('access-reduce_motion')), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Data controls'), 240);
    await tester.pumpAndSettle();
    expect(find.textContaining('Backup, restore, export and erase controls'), findsOneWidget);
  });
}
