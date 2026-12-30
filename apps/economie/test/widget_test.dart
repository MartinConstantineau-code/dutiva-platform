import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_economie/app.dart';
import 'package:dutiva_economie/core_port.dart';
import 'package:dutiva_economie/operation.dart';
import 'package:dutiva_economie/workspace.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

int exactTestMinor(String text) {
  final negative = text.trim().startsWith('-');
  final normalized = text.trim().replaceFirst('-', '').replaceAll(',', '.');
  final parts = normalized.split('.');
  if (parts.length > 2 || parts.first.isEmpty) throw ArgumentError('bad test amount');
  final fraction = parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0'));
  if (parts.length == 2 && parts[1].length > 2) throw ArgumentError('bad test amount');
  final value = int.parse(parts.first) * 100 + fraction;
  return negative ? -value : value;
}

class FakeCore implements EconomieCorePort {
  FakeCore({List<Account> accounts = const [], AccountSummary? summary})
    : heldAccounts = accounts,
      summary = summary ?? _emptySummary;

  final List<Account> heldAccounts;
  final AccountSummary summary;
  final createdAccounts = <NewAccount>[];
  final createdCategories = <NewCategory>[];
  final createdRules = <NewRecurringRule>[];
  final createdAllocations = <SetBudgetAllocation>[];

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

  @override
  Future<String?> deviceTimezone() async => 'America/Toronto';

  @override
  Future<int> parseAmountMinor(String text, int minorUnitExponent) async => exactTestMinor(text);
  @override
  Future<String> civilDate(int nowMs, String timezone) async => '2026-12-30';

  @override
  Future<String> nextMonthlyDueOn(int nowMs, String timezone, int anchorDay) async =>
      '2026-12-${anchorDay.toString().padLeft(2, '0')}';

  @override
  Future<int> parseNonnegativeAmountMinor(String text, int minorUnitExponent) async =>
      exactTestMinor(text);

  @override
  Future<int> parseSignedAmountMinor(String text, int minorUnitExponent) async =>
      exactTestMinor(text);

  @override
  Future<String> createAccount(NewAccount input) async {
    createdAccounts.add(input);
    return 'created-account';
  }

  @override
  Future<String> createCategory(NewCategory input) async {
    createdCategories.add(input);
    return 'created-category-${createdCategories.length}';
  }

  @override
  Future<String> createRecurringRule(NewRecurringRule input) async {
    createdRules.add(input);
    return 'created-rule';
  }

  @override
  Future<String> setBudgetAllocation(SetBudgetAllocation input) async {
    createdAllocations.add(input);
    return 'created-allocation';
  }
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
  bool setupDone = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final workspace = boot(core);
  await tester.pumpWidget(
    EconomieApp(
      boot: workspace,
      prefs: Prefs(
        locale: locale,
        setupDone: setupDone,
        access: const AccessSettings({AccessSetting.lowStimulation}),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('stable setup operation identifiers change only with their payload', () {
    final first = stableOperationId('account|Everyday|123456');
    expect(stableOperationId('account|Everyday|123456'), first);
    expect(stableOperationId('account|Everyday|123457'), isNot(first));
    expect(first.length, lessThanOrEqualTo(128));
  });

  test('palette and setup completion stay in device-local preferences', () async {
    final writes = <String, String?>{};
    final prefs = Prefs.fromStored(
      palette: 'navy',
      write: (key, value) async => writes[key] = value,
    );

    expect(prefs.palette, EconomiePaletteChoice.navy);
    await prefs.setPalette(EconomiePaletteChoice.clay);
    expect(writes[paletteKey], 'clay');
    await prefs.setPalette(EconomiePaletteChoice.forest);
    expect(writes[paletteKey], isNull);
    expect(prefs.setupDone, isFalse);
    await prefs.markSetupDone();
    expect(writes[setupDoneKey], 'done');
  });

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
    expect(find.text('Accent colour'), findsOneWidget);
    expect(find.text('Sunset Clay'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Data controls'), 240);
    await tester.pumpAndSettle();
    expect(find.textContaining('Backup, restore, export and erase controls'), findsOneWidget);
  });

  testWidgets('first run offers calm setup without fake money state', (tester) async {
    await pumpEconomie(tester, FakeCore(), setupDone: false);

    expect(find.text('First setup'), findsOneWidget);
    expect(find.textContaining('stays with you'), findsOneWidget);
    expect(find.text('Soft Sage'), findsOneWidget);
    expect(find.text('Cool Mist'), findsOneWidget);
    expect(find.text('Low-stimulation mode'), findsOneWidget);
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Theme'), findsOneWidget);
    expect(find.text('Skip setup'), findsOneWidget);
  });

  testWidgets('skipping setup leaves a real way back into it', (tester) async {
    await pumpEconomie(tester, FakeCore(), setupDone: false);
    await tester.tap(find.text('Skip setup'));
    await tester.pumpAndSettle();

    expect(find.text('No accounts yet. Open setup when you are ready to add one.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('open-setup')));
    await tester.pumpAndSettle();
    expect(find.text('First setup'), findsOneWidget);
  });

  testWidgets('guided setup creates reviewed account buckets limits and income', (tester) async {
    final core = FakeCore();
    await pumpEconomie(tester, core, setupDone: false);

    await tester.tap(find.byKey(const ValueKey('setup-next')));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Account name'), 'Everyday');
    await tester.enterText(find.widgetWithText(TextField, 'Current balance'), '1234.56');
    await tester.tap(find.byKey(const ValueKey('setup-next')));
    await tester.pumpAndSettle();

    expect(find.text('Essentials & Bills'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Monthly income amount'), '2400.00');
    await tester.enterText(find.widgetWithText(TextField, 'Payday day of month'), '15');
    await tester.ensureVisible(find.byKey(const ValueKey('setup-next')));
    await tester.tap(find.byKey(const ValueKey('setup-next')));
    await tester.pumpAndSettle();

    expect(core.createdAccounts, hasLength(1));
    expect(core.createdAccounts.single.openingBalanceMinor, 123456);
    expect(core.createdCategories, hasLength(5));
    expect(core.createdCategories.map((c) => c.name), contains('Groceries & Food'));
    expect(core.createdAllocations, hasLength(5));
    expect(core.createdRules, hasLength(1));
    expect(core.createdRules.single.amountMinor, 240000);
    expect(core.createdRules.single.anchorDayOfMonth, 15);
  });
}
