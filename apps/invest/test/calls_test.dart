import 'package:dutiva_invest/calls_screen.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show laptop, phone, pumpApp;
import 'fake_core.dart';

void main() {
  const nbsp = '\u00A0';

  test('placement account keys render bilingual labels, never machine keys', () {
    expect(investCallAccountType('tfsa')?.en, 'TFSA');
    expect(investCallAccountType('tfsa')?.fr, 'CELI');
    expect(investCallAccountType('rrsp')?.en, 'RRSP');
    expect(investCallAccountType('rrsp')?.fr, 'REER');
    expect(investCallAccountType('fhsa')?.en, 'FHSA');
    expect(investCallAccountType('fhsa')?.fr, 'CELIAPP');
    expect(investCallAccountType('nonreg')?.en, 'Non-registered');
    expect(investCallAccountType('nonreg')?.fr, 'Non enregistré');
    expect(investCallAccountType('unknown'), isNull);
  });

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
    expect(find.textContaining('Non-registered'), findsOneWidget);
    expect(find.textContaining('nonreg'), findsNothing);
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
    await tester.scrollUntilVisible(
      find.text(InvestCallCopy.totals.en),
      200,
      scrollable: find.byType(Scrollable).first,
    );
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
    expect(find.text(InvestCallCopy.editThemes.fr), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text(InvestCallCopy.trackRecord.fr),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(InvestCallCopy.trackRecord.fr), findsOneWidget);
    expect(find.textContaining('1 mesuré,'), findsWidgets);
    expect(find.textContaining('1 mesurés,'), findsNothing);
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

  testWidgets('the internal calibration report renders in inspectable words', (tester) async {
    await pumpApp(tester, size: phone, theme: ThemeMode.dark);
    await tester.scrollUntilVisible(
      find.text(InvestCallCopy.thisWeek.en),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(InvestCallCopy.thisWeek.en));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Expectation calibration'),
      200,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.text('Expectation calibration'), findsOneWidget);
    expect(
      find.text(
        'Research-only measurement of expectation models. It does not change calls, and low counts are not evidence of benefit.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('12${nbsp}snapshots · 8${nbsp}outcomes · 7${nbsp}matched · 1${nbsp}unmatched'),
      findsOneWidget,
    );
    expect(
      find.text(
        'First-pass expectations (shallow_expectation_v1): 8/12${nbsp}assessed${nbsp}(66.67%)',
      ),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text('Deep expectation gap (deep_gap_shadow_v2)'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Deep expectation gap (deep_gap_shadow_v2)'), findsOneWidget);
    expect(find.text('Fragile · low confidence · 3 months'), findsOneWidget);
    expect(
      find.text('2${nbsp}measurements · 2${nbsp}symbols · 2${nbsp}benchmarked'),
      findsOneWidget,
    );
    expect(find.text('Mean symbol return${nbsp}−1.5% · benchmark${nbsp}+1.7%'), findsOneWidget);
    expect(
      find.text(
        'Mean excess${nbsp}−3.2% · FX-adjusted mean excess${nbsp}−3.5% from${nbsp}2${nbsp}measurements',
      ),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text('Limitations'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('• Research only — never activation.'), findsOneWidget);
    expect(find.textContaining('expectationGap'), findsNothing);
    expect(find.textContaining('uniqueSymbolCount'), findsNothing);
    expect(find.textContaining('shape_models_have_no_gap_bucket'), findsNothing);
  });

  testWidgets('French renders the calibration report without machine keys', (tester) async {
    await pumpApp(tester, size: phone, language: 'fr', theme: ThemeMode.dark);
    await tester.scrollUntilVisible(
      find.text(InvestCallCopy.thisWeek.fr),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(InvestCallCopy.thisWeek.fr));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Calibrage des attentes'),
      200,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.text('Calibrage des attentes'), findsOneWidget);
    expect(
      find.text(
        'Attentes de premier niveau (shallow_expectation_v1) : 8/12${nbsp}évalués${nbsp}(${formatPct('66.67', french: true)})',
      ),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text('Écart approfondi des attentes (deep_gap_shadow_v2)'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Fragile · confiance faible · 3 mois'), findsOneWidget);
    expect(find.textContaining('mean excess'), findsNothing);
    expect(find.textContaining('snapshotCount'), findsNothing);
  });

  testWidgets('an absent calibration report says so without inventing one', (tester) async {
    final core = FakeCore()..withCalibrationReport = false;
    await pumpApp(tester, core: core, size: phone);
    await tester.scrollUntilVisible(
      find.text(InvestCallCopy.thisWeek.en),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(InvestCallCopy.thisWeek.en));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('No calibration report has been generated yet.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('No calibration report has been generated yet.'), findsOneWidget);
  });

  testWidgets('calibration read and malformed-report failures are explicit', (tester) async {
    final core = FakeCore()..calibrationReportJsonOverride = '{"error":"read_failed"}';
    await pumpApp(tester, core: core, size: phone);
    await tester.scrollUntilVisible(
      find.text(InvestCallCopy.thisWeek.en),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(InvestCallCopy.thisWeek.en));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('The calibration report could not be read.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('The calibration report could not be read.'), findsOneWidget);
    expect(find.text('No calibration report has been generated yet.'), findsNothing);
  });

  testWidgets('a malformed calibration report does not render as evidence', (tester) async {
    final core = FakeCore()..calibrationReportJsonOverride = '{"error":"invalid_report"}';
    await pumpApp(tester, core: core, size: phone);
    await tester.scrollUntilVisible(
      find.text(InvestCallCopy.thisWeek.en),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(InvestCallCopy.thisWeek.en));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('The calibration report was malformed, so it is hidden.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('The calibration report was malformed, so it is hidden.'), findsOneWidget);
    expect(find.text('Model coverage'), findsNothing);
  });
}
