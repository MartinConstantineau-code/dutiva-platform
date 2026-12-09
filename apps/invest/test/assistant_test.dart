// Tally's suggestions (ADR-0034): asked once on Today, a draft sale only
// ever drafted (never a trade), a reminder opening what it is about, and
// the settings on the You tab with no switch to act alone.

import 'package:dutiva_bridge/invest.dart' show NewTrade;
import 'package:dutiva_invest/strings.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show laptop, openYou, pumpApp;
import 'fake_core.dart';
import 'trades_test.dart' show tapKey;

FakeCore seeded() => FakeCore()
  ..agentSeed.addAll([
    ('invest.rebalance_draft', 'money', ['SHOP.TO', '10', '14.1', '10', 'TFSA', 'live']),
    ('invest.answer_checks', 'remind', ['XEQT.TO', '2']),
  ]);

void main() {
  testWidgets('asked once on Today, then a draft sale is drafted, never traded', (tester) async {
    final core = seeded()..agentChosen = false;
    await pumpApp(tester, core: core);
    expect(find.text('How much should Tally do for you?'), findsOneWidget);
    await tapKey(tester, 'agent-choose-prepare');
    expect(
      find.text(
        'SHOP.TO is 14.1% of your portfolio, above your Charter’s 10%. Prepare a draft to sell '
        '10 from TFSA? Nothing is sold: you review the draft and make any trade at your broker.',
      ),
      findsOneWidget,
    );
    expect(core.tradeCalls, isEmpty);
    await tapKey(tester, 'approve-p-1');
    expect(core.tradeCalls.single.$1, 'draft');
    expect((core.tradeCalls.single.$2! as NewTrade).side, 'sell');
    // It opened Trades, where the draft waits for the holder's OK.
    expect(find.text(InvestTrades.waiting.en), findsWidgets);
  });

  testWidgets('the question folds after its first showing, and opens again on a tap', (
    tester,
  ) async {
    final core = seeded()..agentChosen = false;
    await pumpApp(tester, core: core, agentQuestionSeen: true);
    // Folded: one quiet line, none of the three choices crowding Today.
    expect(find.text('How much should Tally do for you?'), findsOneWidget);
    expect(find.byKey(const ValueKey('agent-choose-prepare')), findsNothing);
    await tapKey(tester, 'agent-question-open');
    expect(find.byKey(const ValueKey('agent-choose-prepare')), findsOneWidget);
    // Choosing still works from the opened fold, and the question is done.
    await tapKey(tester, 'agent-choose-prepare');
    expect(find.text('How much should Tally do for you?'), findsNothing);
  });

  testWidgets('the first showing is full, and remembers itself', (tester) async {
    final core = seeded()..agentChosen = false;
    final (_, _, written) = await pumpApp(tester, core: core);
    expect(find.byKey(const ValueKey('agent-choose-prepare')), findsOneWidget);
    expect(written['invest.agent-question-seen'], 'on');
  });

  testWidgets('a reminder opens Check-ups, in French', (tester) async {
    final core = seeded()..agentLevel = 'prepare';
    await pumpApp(tester, core: core, language: 'fr');
    await tester.scrollUntilVisible(
      find.text('2 questions du suivi de XEQT.TO attendent vos réponses. Y répondre maintenant?'),
      200,
    );
    expect(
      find.text('2 questions du suivi de XEQT.TO attendent vos réponses. Y répondre maintenant?'),
      findsOneWidget,
    );
    await tapKey(tester, 'approve-p-2');
    expect(find.text(S.checkupsTab.fr), findsWidgets);
  });

  testWidgets('You holds the level and Look now, with no switch to act alone', (tester) async {
    final core = seeded();
    await pumpApp(tester, core: core, size: laptop, theme: ThemeMode.dark);
    expect(find.byKey(const ValueKey('agent-suggestions')), findsNothing);
    await openYou(tester);
    await tapKey(tester, 'agent-look');
    expect(find.byKey(const ValueKey('agent-act')), findsNothing);
    expect(find.text(InvestAgent.what.en), findsOneWidget);
    expect(find.text(AgentText.lookedMany.en.replaceAll('{n}', '2')), findsOneWidget);
  });

  test('no suggestion uses a word Invest keeps off the screen', () {
    for (final m in [
      InvestAgent.answerChecksOne,
      InvestAgent.answerChecksMany,
      InvestAgent.answerChecksDone,
      InvestAgent.lookBack,
      InvestAgent.lookBackDone,
      InvestAgent.cancelDraftBuy,
      InvestAgent.cancelDraftSell,
      InvestAgent.cancelDraftDone,
      InvestAgent.rebalance,
      InvestAgent.rebalanceDone,
      InvestAgent.what,
    ]) {
      expect(bannedIn(m.en, french: false), isEmpty, reason: m.en);
      expect(bannedIn(m.fr, french: true), isEmpty, reason: m.fr);
    }
  });
}
