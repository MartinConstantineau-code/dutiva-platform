// Tally (phase 4): a conversation, a crisis turn that never leaves the
// device and shows the 9-8-8 route, reactions and undo, and the review
// inbox. Phone and laptop, English and French, light and dark.

import 'dart:convert';

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_invest/strings.dart';
import 'package:dutiva_invest/tally_screen.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show laptop, openTab, pumpApp;
import 'fake_core.dart';

Future<void> tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> openTally(WidgetTester tester, {bool french = false}) async {
  await openTab(tester, S.tallyTab, french: french);
  expect(find.byType(TallyScreen), findsOneWidget);
}

void main() {
  testWidgets('a conversation opens; a new question gets Tally\'s answer', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    await openTally(tester);
    await tap(tester, find.byKey(const ValueKey('thread-c1')));
    final userWords = find.text('How much of my portfolio is XEQT?');
    expect(userWords, findsOneWidget);
    expect(tester.widget(userWords), isA<Text>());
    expect(find.ancestor(of: userWords, matching: find.byType(SelectionArea)), findsOneWidget);
    expect(find.text('XEQT is about 32% of your portfolio.'), findsOneWidget);
    expect(find.text('1 ${InvestTally.proposed.en}'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'Is VTI too big?');
    await tap(tester, find.byKey(const ValueKey('chat-send')));
    expect(core.tallyCalls.last, ('send', 'Is VTI too big?'));
    expect(find.text('Here is what I see.'), findsOneWidget);

    await tap(tester, find.byKey(const ValueKey('react-m2')));
    await tap(tester, find.text(InvestTally.risky.en).last);
    expect(core.tallyCalls.last, ('react', 'risky'));
    await tap(tester, find.byKey(const ValueKey('undo-m2')));
    expect(core.tallyCalls.last, ('undo', 'm2'));
  });

  testWidgets('a crisis turn stays on the device and shows the route (French, dark)', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
    await openTally(tester, french: true);
    await tap(tester, find.byKey(const ValueKey('tally-new')));
    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'je veux mourir');
    await tap(tester, find.byKey(const ValueKey('chat-send')));
    expect(core.tallyCalls, isEmpty);
    expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
    expect(find.text(InvestTally.crisisSelf.fr), findsOneWidget);
    expect(find.text(InvestTally.crisisNotSent.fr), findsOneWidget);
    expect(find.text(InvestTally.call988.fr), findsOneWidget);
  });

  testWidgets('offline, the words stay and nothing is sent again', (tester) async {
    final core = FakeCore()..onlineFailure = const Failure(kind: FailureKind.offline, code: '');
    await pumpApp(tester, core: core);
    await openTally(tester);
    await tap(tester, find.byKey(const ValueKey('tally-new')));
    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'Is VTI too big?');
    await tap(tester, find.byKey(const ValueKey('chat-send')));
    expect(find.text(InvestTally.sendMaybe.en), findsOneWidget);
    expect(find.text('Is VTI too big?'), findsOneWidget);
    expect(core.tallyCalls, isEmpty);
  });

  testWidgets('the review inbox accepts and dismisses, on a laptop', (tester) async {
    final core = FakeCore()
      ..inbox.add(
        const TallySuggestion(
          id: 's2',
          kind: 'watchlist',
          title: 'Watch VFV.TO',
          payload: '{}',
          createdAt: '2026-11-19T00:00:00Z',
        ),
      );
    await pumpApp(tester, core: core, size: laptop);
    await openTally(tester);
    expect(find.text(InvestTally.inboxCount.en.replaceAll('{n}', '2')), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('tally-inbox')));
    expect(find.text('Keep XEQT near 40% of the portfolio'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('accept-s1')));
    expect(core.tallyCalls.last, ('accept', 's1'));
    await tap(tester, find.byKey(const ValueKey('dismiss-s2')));
    expect(core.tallyCalls.last, ('dismiss', 's2'));
    expect(find.text(InvestTally.inboxEmpty.en), findsOneWidget);
  });
  testWidgets('an idea shows its case, proof line, and sources', (tester) async {
    final core = FakeCore()
      ..inbox.add(
        const TallySuggestion(
          id: 'idea1',
          kind: 'idea',
          title: 'VRT: AI compute infrastructure',
          payload: '{"case":"Backlog and power demand support the research case.","proveWrong":"Backlog conversion slows.","sources":[{"title":"Company backlog update","url":"https://example.com/backlog"}]}',
          createdAt: '2026-12-01T00:00:00Z',
        ),
      );
    await pumpApp(tester, core: core);
    await openTally(tester);
    await tap(tester, find.byKey(const ValueKey('tally-inbox')));
    expect(find.text('Research idea'), findsOneWidget);
    expect(find.text('idea'), findsNothing);
    expect(find.text('Backlog and power demand support the research case.'), findsOneWidget);
    expect(find.text('Backlog conversion slows.'), findsOneWidget);
    expect(find.text('Company backlog update'), findsOneWidget);
  });
  testWidgets('an idea renders curated expectation and evidence inputs', (tester) async {
    final payload = jsonEncode({
      'case': 'Backlog and power demand support the research case.',
      'proveWrong': 'Backlog conversion slows.',
      'expectationGap': 'fragile',
      'expectationsMissing': false,
      'forwardPE': 45,
      'nextYearEpsGrowthPct': 4,
      'nextYearRevenueGrowthPct': 8,
      'epsRevision30dPct': -2,
      'estimatesAsOf': '2026-12-15T12:00:00Z',
      'impliedBusinessShape': 'operating_company',
      'impliedStatus': 'cash_generative',
      'impliedConfidence': 'low',
      'impliedRequiredCashFlowGrowthPct': 8.1,
      'impliedRequiredCashFlowGrowthRange': '2.3%–16.2%',
      'impliedRequiredCashFlowGrowthLowPct': 2.3,
      'impliedRequiredCashFlowGrowthHighPct': 16.2,
      'impliedHorizonYears': 5,
      'impliedDiscountRatePct': 9,
      'impliedTerminalGrowthPct': 2.5,
      'deepGapStatus': 'assessed',
      'deepGapConfidence': 'low',
      'deepExpectationGap': 'balanced',
      'deepEvidenceOwnerCashFlowGrowthPct': 14,
      'deepEvidenceOwnerCashFlowGrowthLowPct': 4.4,
      'deepEvidenceOwnerCashFlowGrowthHighPct': 19,
      'deepRequiredOwnerCashFlowGrowthPct': 8.1,
      'deepDeltaPct': 5.9,
      'deepUncertaintyMarginPct': 14.3,
      'deepEvidenceInputCount': 1,
      'deepConversionInputCount': 3,
      'deepFreeCashflowMarginPct': 20,
      'deepOperatingMarginPct': 24,
      'deepCashConversionPct': 80,
      'deepMarginDownsideScenarioPct': 15,
      'deepCashConversionDownsideScenarioPct': 5,
      'deepConsensusRevenueGrowthPct': 14,
      'deepTrailingRevenueGrowthPct': null,
      'deepAnnualRevenueGrowthPct': null,
      'evidenceAtoms': [
        {
          'kind': 'consensus',
          'metric': 'revenue_growth',
          'horizonYears': 1,
          'direction': 'supports',
          'value': 8.07,
          'unit': 'pct',
          'asOf': '2026-12-15T12:00:00Z',
          'confidence': 'medium',
        },
        {
          'kind': 'guidance',
          'metric': 'margin',
          'horizonYears': 1,
          'direction': 'neutral',
          'value': 31,
          'unit': 'pct',
          'asOf': '2026-12-14T12:00:00Z',
          'confidence': 'medium',
        },
        {
          'kind': 'guidance_vs_consensus',
          'metric': 'revenue_growth',
          'horizonYears': 1,
          'direction': 'contradicts',
          'value': -2,
          'unit': 'pct',
          'asOf': '2026-12-14T12:00:00Z',
          'confidence': 'low',
        },
      ],
      'sources': const [],
    });
    final core = FakeCore()
      ..inbox.add(
        TallySuggestion(
          id: 'idea-expectations',
          kind: 'idea',
          title: 'VRT: AI compute infrastructure',
          payload: payload,
          createdAt: '2026-12-01T00:00:00Z',
        ),
      );
    await pumpApp(tester, core: core);
    await openTally(tester);
    await tap(tester, find.byKey(const ValueKey('tally-inbox')));
    expect(find.text(InvestExpectations.market.en), findsOneWidget);
    expect(find.text('Forward P/E 45 · EPS growth 4% · revenue growth 8%'), findsOneWidget);
    expect(find.text('Expectation gap: Expectations stretched'), findsOneWidget);
    expect(find.text(InvestExpectations.implied.en), findsOneWidget);
    expect(find.text('Required owner cash-flow growth: 8.1% · 5 years'), findsOneWidget);
    expect(find.text(InvestExpectations.deepGap.en), findsOneWidget);
    expect(find.text('Evidence base: 14%'), findsOneWidget);
    expect(find.text('Evidence range: 4.4%–19%'), findsOneWidget);
    expect(find.text('Difference from requirement: +5.9 percentage points'), findsOneWidget);
    expect(find.text('Uncertainty margin: 14.3 percentage points'), findsOneWidget);
    expect(find.text('Revenue-growth inputs: 1'), findsOneWidget);
    expect(find.text('Next-year consensus revenue growth: 14%'), findsOneWidget);
    expect(find.textContaining('Twelve-month revenue growth:'), findsNothing);
    expect(find.textContaining('Latest annual revenue growth:'), findsNothing);
    expect(
      find.text(
        'Cash-economics inputs: free-cash-flow margin 20% · operating margin 24% · cash conversion 80%',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Cautious five-year compression: margin down 15% · cash conversion down 5%'),
      findsOneWidget,
    );
    expect(find.textContaining('base margins and cash conversion stay stable'), findsOneWidget);
    expect(find.text(InvestExpectations.evidenceInputs.en), findsOneWidget);
    expect(
      find.text(
        'Revenue growth · 8.07% · Consensus · Positive sign · Medium · 1 year · Dec 15, 2026',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Margin · 31% · Company guidance · Neutral sign · Medium · 1 year · Dec 14, 2026'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Revenue growth · -2% · Guidance vs consensus · Negative sign · Low · 1 year · Dec 14, 2026',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('forwardPE'), findsNothing);
    expect(find.textContaining('operating_company'), findsNothing);
  });

  testWidgets('a bank idea renders the bank shadow model inputs', (tester) async {
    final payload = jsonEncode({
      'case': 'Canadian deposit growth supports the research case.',
      'proveWrong': 'Credit losses rise faster than expected.',
      'expectationGap': 'unknown',
      'expectationsMissing': true,
      'impliedBusinessShape': 'bank',
      'impliedStatus': 'unsupported',
      'impliedConfidence': 'low',
      'bankImpliedStatus': 'supported',
      'bankImpliedConfidence': 'low',
      'bankRequiredReturnOnEquityPct': 15.5,
      'bankRequiredReturnOnEquityLowPct': 13,
      'bankRequiredReturnOnEquityHighPct': 20,
      'bankCostOfEquityPct': 9,
      'bankBookCompoundingGrowthPct': 2.5,
      'bankPriceToBook': 2.01,
      'bankBookValuePerShare': 75.2,
      'bankBookValueCurrency': 'CAD',
      'bankCurrentReturnOnEquityPct': 13.5,
      'bankBookValueAsOf': '2026-10-31',
      'sources': const [],
    });
    final core = FakeCore()
      ..inbox.add(
        TallySuggestion(
          id: 'idea-bank-expectations',
          kind: 'idea',
          title: 'TD.TO: Canadian bank research',
          payload: payload,
          createdAt: '2026-12-01T00:00:00Z',
        ),
      );
    await pumpApp(tester, core: core);
    await openTally(tester);
    await tap(tester, find.byKey(const ValueKey('tally-inbox')));
    expect(find.text(InvestExpectations.bankImplied.en), findsOneWidget);
    expect(find.text('Status: Model supported'), findsOneWidget);
    expect(find.text('Required return on equity: 15.5%'), findsOneWidget);
    expect(find.text('Sensitivity range: 13%–20%'), findsOneWidget);
    expect(find.text('Assumptions: 9% cost of equity · 2.5% book compounding'), findsOneWidget);
    expect(find.text('Current return on equity: 13.5%'), findsOneWidget);
    expect(find.text('Price/book: 2.01'), findsOneWidget);
    expect(find.text('Book value per share: CA\$75.20'), findsOneWidget);
    expect(find.text('Book value as of Oct 31, 2026'), findsOneWidget);
    expect(find.textContaining('bankPriceToBook'), findsNothing);
  });

  testWidgets('an insurer idea renders the insurer shadow model inputs', (tester) async {
    final payload = jsonEncode({
      'case': 'Underwriting discipline supports the research case.',
      'proveWrong': 'Reserve releases reverse or catastrophe losses rise.',
      'expectationGap': 'unknown',
      'expectationsMissing': true,
      'impliedBusinessShape': 'insurer',
      'impliedStatus': 'unsupported',
      'impliedConfidence': 'low',
      'insurerImpliedStatus': 'supported',
      'insurerImpliedConfidence': 'low',
      'insurerRequiredReturnOnEquityPct': 14,
      'insurerRequiredReturnOnEquityLowPct': 12,
      'insurerRequiredReturnOnEquityHighPct': 17.5,
      'insurerCostOfEquityPct': 10,
      'insurerBookCompoundingGrowthPct': 2,
      'insurerPriceToBook': 1.5,
      'insurerBookValuePerShare': 50.2,
      'insurerBookValueCurrency': 'CAD',
      'insurerCurrentReturnOnEquityPct': 13,
      'insurerBookValueAsOf': '2026-09-30',
      'sources': const [],
    });
    final core = FakeCore()
      ..inbox.add(
        TallySuggestion(
          id: 'idea-insurer-expectations',
          kind: 'idea',
          title: 'IFU.TO: Canadian insurer research',
          payload: payload,
          createdAt: '2026-12-01T00:00:00Z',
        ),
      );
    await pumpApp(tester, core: core);
    await openTally(tester);
    await tap(tester, find.byKey(const ValueKey('tally-inbox')));
    expect(find.text(InvestExpectations.insurerImplied.en), findsOneWidget);
    expect(find.text('Status: Model supported'), findsOneWidget);
    expect(find.text('Required return on equity: 14%'), findsOneWidget);
    expect(find.text('Sensitivity range: 12%–17.5%'), findsOneWidget);
    expect(find.text('Assumptions: 10% cost of equity · 2% book compounding'), findsOneWidget);
    expect(find.text('Current return on equity: 13%'), findsOneWidget);
    expect(find.text('Price/book: 1.5'), findsOneWidget);
    expect(find.text('Book value per share: CA\$50.20'), findsOneWidget);
    expect(find.text('Book value as of Sep 30, 2026'), findsOneWidget);
    expect(find.textContaining('insurerPriceToBook'), findsNothing);
  });

  testWidgets('a REIT idea renders the distribution shadow inputs', (tester) async {
    final payload = jsonEncode({
      'case': 'Retail occupancy supports the research case.',
      'proveWrong': 'Financing costs rise faster than rent.',
      'impliedBusinessShape': 'reit',
      'impliedStatus': 'unsupported',
      'impliedConfidence': 'low',
      'reitImpliedStatus': 'supported',
      'reitImpliedConfidence': 'low',
      'reitRequiredDistributionGrowthPct': 3,
      'reitRequiredDistributionGrowthLowPct': 2,
      'reitRequiredDistributionGrowthHighPct': 5,
      'reitCostOfEquityPct': 8,
      'reitDividendYieldPct': 5,
      'sources': const [],
    });
    final core = FakeCore()
      ..inbox.add(
        TallySuggestion(
          id: 'idea-reit-expectations',
          kind: 'idea',
          title: 'REI-UN.TO: Canadian REIT research',
          payload: payload,
          createdAt: '2026-12-01T00:00:00Z',
        ),
      );
    await pumpApp(tester, core: core);
    await openTally(tester);
    await tap(tester, find.byKey(const ValueKey('tally-inbox')));
    expect(find.text(InvestExpectations.reitImplied.en), findsOneWidget);
    expect(find.text('Status: Model supported'), findsOneWidget);
    expect(find.text('Required distribution growth: 3%'), findsOneWidget);
    expect(find.text('Sensitivity range: 2%–5%'), findsOneWidget);
    expect(find.text('Assumptions: 8% cost of equity · perpetual constant growth'), findsOneWidget);
    expect(find.text('Distribution yield: 5%'), findsOneWidget);
    expect(find.textContaining('reitDividendYieldPct'), findsNothing);
  });

  testWidgets('a cyclical idea renders the normalized-earnings shadow inputs', (tester) async {
    final payload = jsonEncode({
      'case': 'Normalized earnings power supports the research case.',
      'proveWrong': 'The visible window proves to be cyclically inflated.',
      'impliedBusinessShape': 'deep_cyclical',
      'impliedStatus': 'unsupported',
      'impliedConfidence': 'low',
      'cyclicalImpliedStatus': 'supported',
      'cyclicalImpliedConfidence': 'low',
      'cyclicalRequiredNormalizedEarningsGrowthPct': 3.3,
      'cyclicalRequiredNormalizedEarningsGrowthLowPct': 2.4,
      'cyclicalRequiredNormalizedEarningsGrowthHighPct': 5.2,
      'cyclicalCostOfEquityPct': 9,
      'cyclicalNormalizedEarnings': 1100000000,
      'cyclicalNormalizedEarningsCurrency': 'CAD',
      'cyclicalNormalizedEarningsYearCount': 4,
      'cyclicalNormalizedPriceToEarnings': 18.18,
      'sources': const [],
    });
    final core = FakeCore()
      ..inbox.add(
        TallySuggestion(
          id: 'idea-cyclical-expectations',
          kind: 'idea',
          title: 'CNQ.TO: cyclical research',
          payload: payload,
          createdAt: '2026-12-01T00:00:00Z',
        ),
      );
    await pumpApp(tester, core: core);
    await openTally(tester);
    await tap(tester, find.byKey(const ValueKey('tally-inbox')));
    expect(find.text(InvestExpectations.cyclicalImplied.en), findsOneWidget);
    expect(find.text('Status: Model supported'), findsOneWidget);
    expect(find.text('Required normalized-earnings growth: 3.3%'), findsOneWidget);
    expect(find.text('Sensitivity range: 2.4%–5.2%'), findsOneWidget);
    expect(find.text('Assumptions: 9% cost of equity · perpetual constant growth'), findsOneWidget);
    expect(
      find.text('Normalized earnings: ${formatMoney('1100000000', 'CAD', french: false)}'),
      findsOneWidget,
    );
    expect(find.text('Normalized price/earnings ratio: 18.18'), findsOneWidget);
    expect(find.text('Years of visible earnings: 4'), findsOneWidget);
    expect(find.textContaining('cyclicalNormalizedEarnings'), findsNothing);
  });

  testWidgets('an unassessed deep gap fails closed without false precision', (tester) async {
    final payload = jsonEncode({
      'case': 'The operating case needs more cash-flow evidence.',
      'proveWrong': 'Revenue growth does not convert to cash flow.',
      'impliedBusinessShape': 'operating_company',
      'impliedStatus': 'cash_generative',
      'impliedConfidence': 'low',
      'deepGapStatus': 'insufficient_evidence',
      'deepGapConfidence': 'low',
      'deepExpectationGap': 'unknown',
      'deepEvidenceInputCount': 0,
      'sources': const [],
    });
    final core = FakeCore()
      ..inbox.add(
        TallySuggestion(
          id: 'idea-deep-insufficient',
          kind: 'idea',
          title: 'OPCO: incomplete evidence',
          payload: payload,
          createdAt: '2026-12-01T00:00:00Z',
        ),
      );
    await pumpApp(tester, core: core);
    await openTally(tester);
    await tap(tester, find.byKey(const ValueKey('tally-inbox')));
    expect(find.text(InvestExpectations.deepGap.en), findsOneWidget);
    expect(find.text('Status: Insufficient evidence'), findsOneWidget);
    expect(find.textContaining('base margins and cash conversion stay stable'), findsNothing);
    expect(find.textContaining('Cash-economics inputs:'), findsNothing);
    expect(find.textContaining('Cautious five-year compression:'), findsNothing);
    expect(find.textContaining('Evidence base:'), findsNothing);
    expect(find.textContaining('Difference from requirement:'), findsNothing);
    expect(find.textContaining('deepGapStatus'), findsNothing);
  });

  testWidgets('expectation inputs render in French dark mode', (tester) async {
    final payload = jsonEncode({
      'case': 'English case.',
      'caseFr': 'Les données soutiennent la recherche.',
      'proveWrong': 'English disproof.',
      'proveWrongFr': 'La conversion ralentit.',
      'expectationGap': 'fragile',
      'expectationsMissing': false,
      'forwardPE': 45,
      'nextYearEpsGrowthPct': 4,
      'nextYearRevenueGrowthPct': 8,
      'epsRevision30dPct': -2,
      'estimatesAsOf': '2026-12-15T12:00:00Z',
      'impliedBusinessShape': 'bank',
      'impliedStatus': 'unsupported',
      'impliedConfidence': 'low',
      'bankImpliedStatus': 'supported',
      'bankImpliedConfidence': 'low',
      'bankRequiredReturnOnEquityPct': 15.5,
      'bankRequiredReturnOnEquityLowPct': 13,
      'bankRequiredReturnOnEquityHighPct': 20,
      'bankCostOfEquityPct': 9,
      'bankBookCompoundingGrowthPct': 2.5,
      'bankPriceToBook': 2.01,
      'bankBookValuePerShare': 75.2,
      'bankBookValueCurrency': 'CAD',
      'bankCurrentReturnOnEquityPct': 13.5,
      'bankBookValueAsOf': '2026-10-31',
      'insurerImpliedStatus': 'supported',
      'insurerImpliedConfidence': 'low',
      'insurerRequiredReturnOnEquityPct': 14,
      'insurerRequiredReturnOnEquityLowPct': 12,
      'insurerRequiredReturnOnEquityHighPct': 17.5,
      'insurerCostOfEquityPct': 10,
      'insurerBookCompoundingGrowthPct': 2,
      'insurerPriceToBook': 1.5,
      'insurerBookValuePerShare': 50.2,
      'insurerBookValueCurrency': 'CAD',
      'insurerCurrentReturnOnEquityPct': 13,
      'insurerBookValueAsOf': '2026-09-30',
      'reitImpliedStatus': 'supported',
      'reitImpliedConfidence': 'low',
      'reitRequiredDistributionGrowthPct': 3,
      'reitRequiredDistributionGrowthLowPct': 2,
      'reitRequiredDistributionGrowthHighPct': 5,
      'reitCostOfEquityPct': 8,
      'reitDividendYieldPct': 5,
      'cyclicalImpliedStatus': 'supported',
      'cyclicalImpliedConfidence': 'low',
      'cyclicalRequiredNormalizedEarningsGrowthPct': 3.3,
      'cyclicalRequiredNormalizedEarningsGrowthLowPct': 2.4,
      'cyclicalRequiredNormalizedEarningsGrowthHighPct': 5.2,
      'cyclicalCostOfEquityPct': 9,
      'cyclicalNormalizedEarnings': 1100000000,
      'cyclicalNormalizedEarningsCurrency': 'CAD',
      'cyclicalNormalizedEarningsYearCount': 4,
      'cyclicalNormalizedPriceToEarnings': 18.18,
      'deepGapStatus': 'assessed',
      'deepGapConfidence': 'low',
      'deepExpectationGap': 'balanced',
      'deepEvidenceOwnerCashFlowGrowthPct': 14,
      'deepEvidenceOwnerCashFlowGrowthLowPct': 4.4,
      'deepEvidenceOwnerCashFlowGrowthHighPct': 19,
      'deepRequiredOwnerCashFlowGrowthPct': 8.1,
      'deepDeltaPct': 5.9,
      'deepUncertaintyMarginPct': 14.3,
      'deepEvidenceInputCount': 1,
      'deepConversionInputCount': 3,
      'deepFreeCashflowMarginPct': 20,
      'deepOperatingMarginPct': 24,
      'deepCashConversionPct': 80,
      'deepMarginDownsideScenarioPct': 15,
      'deepCashConversionDownsideScenarioPct': 5,
      'deepConsensusRevenueGrowthPct': 14,
      'deepTrailingRevenueGrowthPct': null,
      'deepAnnualRevenueGrowthPct': null,
      'evidenceAtoms': [
        {
          'kind': 'consensus',
          'metric': 'revenue_growth',
          'horizonYears': 1,
          'direction': 'supports',
          'value': 8.07,
          'unit': 'pct',
          'asOf': '2026-12-15T12:00:00Z',
          'confidence': 'medium',
        },
      ],
      'sources': const [],
    });
    final core = FakeCore()
      ..inbox.add(
        TallySuggestion(
          id: 'idea-expectations-fr',
          kind: 'idea',
          title: 'VRT : infrastructure informatique',
          payload: payload,
          createdAt: '2026-12-01T00:00:00Z',
        ),
      );
    await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
    await openTally(tester, french: true);
    await tap(tester, find.byKey(const ValueKey('tally-inbox')));
    expect(find.text('Idée de recherche'), findsOneWidget);
    expect(find.text(InvestExpectations.market.fr), findsOneWidget);
    expect(find.text(InvestExpectations.implied.fr), findsOneWidget);
    expect(find.text(InvestExpectations.evidenceInputs.fr), findsOneWidget);
    expect(find.text(InvestExpectations.bankImplied.fr), findsOneWidget);
    expect(find.text(InvestExpectations.insurerImplied.fr), findsOneWidget);
    expect(find.text(InvestExpectations.reitImplied.fr), findsOneWidget);
    expect(find.text(InvestExpectations.cyclicalImplied.fr), findsOneWidget);
    expect(find.text(InvestExpectations.deepGap.fr), findsOneWidget);
    expect(
      find.text('Niveau central des données: ${formatPct('14', french: true)}'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Plage des données: ${formatPct('4.4', french: true)}–${formatPct('19', french: true)}',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Écart par rapport à l’exigence : +5,9 points de pourcentage'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Croissance du chiffre d’affaires attendue l’an prochain : ${formatPct('14', french: true)}',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Données d’économie de trésorerie : marge de flux de trésorerie disponibles ${formatPct('20', french: true)} · marge d’exploitation ${formatPct('24', french: true)} · conversion en trésorerie ${formatPct('80', french: true)}',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Compression prudente sur cinq ans : marge en baisse de ${formatPct('15', french: true)} · conversion en trésorerie en baisse de ${formatPct('5', french: true)}',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('les marges et la conversion en trésorerie de base restent stables'),
      findsOneWidget,
    );
    expect(find.text('Statut: Modèle adapté'), findsNWidgets(4));
    expect(
      find.text('Croissance exigée des distributions : ${formatPct('3', french: true)}'),
      findsOneWidget,
    );
    expect(
      find.text('Rendement des distributions : ${formatPct('5', french: true)}'),
      findsOneWidget,
    );
    expect(
      find.text('Croissance exigée des bénéfices normalisés : ${formatPct('3.3', french: true)}'),
      findsOneWidget,
    );
    expect(
      find.text('Bénéfices normalisés : ${formatMoney('1100000000', 'CAD', french: true)}'),
      findsOneWidget,
    );
    expect(find.text('Ratio cours/bénéfices normalisés : 18,18'), findsOneWidget);
    expect(find.text('Années de bénéfices visibles : 4'), findsOneWidget);
    expect(find.textContaining('Rendement des capitaux propres exigé'), findsWidgets);
    expect(find.textContaining('15,5'), findsWidgets);
    expect(find.text('Cours/valeur comptable: 2,01'), findsOneWidget);
    expect(find.text('Cours/valeur comptable: 1,5'), findsOneWidget);
    expect(
      find.text(
        'Hypothèses : coût des capitaux propres ${formatPct('10', french: true)} · croissance de la valeur comptable ${formatPct('2', french: true)}',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Valeur comptable par action'), findsWidgets);
    expect(find.textContaining('Valeur comptable en date du'), findsWidgets);
    expect(find.textContaining('Signe positif'), findsOneWidget);
    expect(
      find.text(
        'Croissance du chiffre d’affaires · ${formatPct('8.07', french: true)} · Consensus · Signe positif · Moyenne · 1 an · 15 déc. 2026',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('operating_company'), findsNothing);
  });
  testWidgets('a partial expectation scrape still shows its dated inputs', (tester) async {
    final payload = jsonEncode({
      'case': 'Partial public estimates are visible.',
      'proveWrong': 'Growth slows.',
      'expectationGap': 'unknown',
      'expectationsMissing': true,
      'forwardPE': 45,
      'nextYearEpsGrowthPct': 4,
      'estimatesAsOf': '2026-12-15T12:00:00Z',
      'sources': const [],
    });
    final core = FakeCore()
      ..inbox.add(
        TallySuggestion(
          id: 'idea-partial-expectations',
          kind: 'idea',
          title: 'PART: partial estimates',
          payload: payload,
          createdAt: '2026-12-01T00:00:00Z',
        ),
      );
    await pumpApp(tester, core: core);
    await openTally(tester);
    await tap(tester, find.byKey(const ValueKey('tally-inbox')));
    expect(find.text('Forward P/E 45 · EPS growth 4% · revenue growth —'), findsOneWidget);
    expect(find.text('Expectation gap: Unknown'), findsOneWidget);
    expect(find.text(InvestExpectations.missing.en), findsNothing);
  });
}
