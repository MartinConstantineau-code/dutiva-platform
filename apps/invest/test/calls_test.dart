import 'package:dutiva_invest/calls_screen.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show laptop, phone, pumpApp;
import 'fake_core.dart';

void main() {
  testWidgets('Today opens the server calls surface', (tester) async {
    await pumpApp(tester, size: phone);
    await tester.scrollUntilVisible(
      find.text(InvestCallCopy.thisWeek.en),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(InvestCallCopy.thisWeek.en), findsOneWidget);
    await tester.tap(find.text(InvestCallCopy.thisWeek.en));
    await tester.pumpAndSettle();
    expect(find.byType(CallsScreen), findsOneWidget);
    expect(find.text('XEQT.TO'), findsWidgets);
    expect(find.text(InvestCallCopy.stanceHold.en), findsWidgets);
    expect(find.text(InvestCallCopy.askIdeas.en), findsOneWidget);
    expect(find.text(InvestCallCopy.editThemes.en), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('Estimated capital gain/loss:'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Estimated capital gain/loss:'), findsOneWidget);
    expect(find.textContaining('Superficial-loss window:'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text(InvestCallCopy.trackRecord.en),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(InvestCallCopy.trackRecord.en), findsOneWidget);
    expect(find.text(InvestCallCopy.totals.en), findsOneWidget);
    expect(find.text(InvestCallCopy.byStance.en), findsOneWidget);
    expect(find.text(InvestCallCopy.byRule.en), findsOneWidget);
  });

  testWidgets('the external tier sees no calls surface', (tester) async {
    final core = FakeCore()..withCalls = false;
    await pumpApp(tester, core: core, size: phone);
    expect(find.text(InvestCallCopy.thisWeek.en), findsNothing);
  });

  testWidgets('French on a laptop renders the record', (tester) async {
    await pumpApp(tester, size: laptop, language: 'fr', theme: ThemeMode.dark);
    await tester.scrollUntilVisible(
      find.text(InvestCallCopy.thisWeek.fr),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text(InvestCallCopy.thisWeek.fr));
    await tester.pumpAndSettle();
    await tester.tap(find.text(InvestCallCopy.thisWeek.fr));
    await tester.pumpAndSettle();
    expect(find.text(InvestCallCopy.title.fr), findsOneWidget);
    expect(find.text(InvestCallCopy.trackRecord.fr), findsOneWidget);
    expect(find.text(InvestCallCopy.editThemes.fr), findsOneWidget);
  });
  testWidgets('missing call inputs render in holder-facing words', (tester) async {
    final core = FakeCore()..callMissing = const ['estimates'];
    await pumpApp(tester, core: core, size: phone);
    await tester.scrollUntilVisible(
      find.text(InvestCallCopy.thisWeek.en),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(InvestCallCopy.thisWeek.en));
    await tester.pumpAndSettle();
    expect(find.text('Missing: Public estimates'), findsOneWidget);
    expect(find.text('Missing: estimates'), findsNothing);
  });
}
