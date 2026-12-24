import 'dart:async';

import 'package:dutiva_vault/dutiva_vault.dart';

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_carry/dutiva_carry.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_invest/book.dart';
import 'package:dutiva_invest/carry_screens.dart';
import 'package:dutiva_invest/ledger_screen.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:dutiva_invest/main.dart';
import 'package:dutiva_invest/memories_screen.dart';
import 'package:dutiva_invest/settings.dart';
import 'package:dutiva_invest/plan_screen.dart';
import 'package:dutiva_invest/today_screen.dart';
import 'package:dutiva_invest/strings.dart';
import 'package:dutiva_web/web_vault.dart' show WebVaultOpenFailure, WebVaultUnsupportedFailure;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';

const phone = Size(400, 860);
const laptop = Size(1280, 800);

/// Pumps the whole app over [core], signed in, at [size].
Future<(Book, Prefs, Map<String, String?>)> pumpApp(
  WidgetTester tester, {
  FakeCore? core,
  Size size = phone,
  ThemeMode theme = ThemeMode.light,
  String? language = 'en',
  bool preview = false,
  AccessSettings access = const AccessSettings(),
  HoldingDensity holdingsDensity = HoldingDensity.comfortable,
  bool holdingPerformance = true,
  bool holdingAllocation = true,
  bool holdingGuidance = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final written = <String, String?>{};
  final prefs = Prefs(
    themeMode: theme,
    language: language,
    holdingsDensity: holdingsDensity,
    holdingPerformance: holdingPerformance,
    holdingAllocation: holdingAllocation,
    holdingGuidance: holdingGuidance,
    access: access,
    write: (k, v) async => written[k] = v,
  );
  final book = Book(core ?? FakeCore(), preview: preview);
  await book.load();
  await tester.pumpWidget(InvestApp(boot: Future.value(book), prefs: prefs));
  await tester.pumpAndSettle();
  return (book, prefs, written);
}

/// A tab, from the bottom bar (or the rail).
Future<void> openTab(WidgetTester tester, Msg tab, {bool french = false}) async {
  await tester.tap(find.text(french ? tab.fr : tab.en).last);
  await tester.pumpAndSettle();
}

/// Your plan (the old You), from the bottom bar (or the rail).
Future<void> openYou(WidgetTester tester, {bool french = false}) =>
    openTab(tester, S.youTab, french: french);

Future<void> openPortfolio(WidgetTester tester, {bool french = false}) =>
    openTab(tester, S.portfolioTab, french: french);

/// The TFSA ledger, from Portfolio.
Future<void> openTfsa(WidgetTester tester, {bool french = false}) async {
  if (find.byType(LedgerScreen).evaluate().isEmpty) await openPortfolio(tester, french: french);
  // The account card, below the portfolio and its holdings.
  final tfsa = find.descendant(of: find.byType(InkWell), matching: find.text('TFSA'));
  await tester.scrollUntilVisible(tfsa, 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(tfsa);
  await tester.pumpAndSettle();
  await tester.tap(tfsa);
  await tester.pumpAndSettle();
}

void main() {
  group('today and steadying', () {
    testWidgets('opens on Today, asking how money feels before the numbers', (tester) async {
      await pumpApp(tester);
      expect(find.byType(TodayScreen), findsOneWidget);
      expect(find.text(S.checkinQuestion.en), findsOneWidget);
      await tester.scrollUntilVisible(find.text(r'CA$11,628.00'), 200);
      expect(find.text(r'CA$11,628.00'), findsOneWidget);
    });

    testWidgets('anxious hides amounts on Today and in Portfolio until shown anyway', (
      tester,
    ) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await tester.tap(find.byKey(const ValueKey('feel-anxious')));
      await tester.pumpAndSettle();
      expect(core.feelings.values, ['anxious']);
      expect(find.text(S.checkinQuestion.en), findsNothing);
      expect(find.text(S.replyAnxious.en), findsOneWidget);
      expect(find.text(r'CA$11,628.00'), findsNothing);
      await tester.scrollUntilVisible(find.text(S.amountHidden.en), 200);
      expect(find.text(S.amountHidden.en), findsOneWidget);

      await openPortfolio(tester);
      expect(find.text(r'CA$11,628.00'), findsNothing);
      expect(find.text(S.amountHidden.en), findsWidgets);

      await openTab(tester, S.todayTab);
      // Back at the top: the pull down the list above leaves it scrolled.
      await tester.fling(find.byType(ListView).first, const Offset(0, 600), 4000);
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.showAmountsAnyway.en));
      await tester.pumpAndSettle();
      expect(find.text(r'CA$11,628.00'), findsOneWidget);
      expect(find.text(S.showAmountsAnyway.en), findsNothing);
    });

    testWidgets('skipping in French, dark, on a laptop; the answer can be changed', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core, size: laptop, theme: ThemeMode.dark, language: 'fr');
      final context = tester.element(find.byType(TodayScreen));
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(find.byType(NavigationRail), findsOneWidget);
      await tester.tap(find.text(S.feelSkip.fr));
      await tester.pumpAndSettle();
      expect(core.feelings.values, ['skipped']);
      expect(find.text(S.replySkipped.fr), findsOneWidget);
      // Skipping never hides anything.
      expect(find.text(formatMoney('11628.00', 'CAD', french: true)), findsOneWidget);
      await tester.tap(find.text(S.changeAnswer.fr));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.feelSettled.fr));
      await tester.pumpAndSettle();
      expect(core.feelings.values, ['settled']);
      expect(find.text(S.replySettled.fr), findsOneWidget);
    });

    testWidgets('the one next step opens Tally, where the drafts wait', (tester) async {
      // With no trade waiting for an OK (a waiting trade comes first).
      final core = FakeCore()..orders.removeWhere((o) => o.stage == 'waiting');
      await pumpApp(tester, core: core);
      final waiting = find.text(S.nextStepWaiting.en.replaceAll('{n}', '2'));
      await tester.scrollUntilVisible(waiting, 200);
      expect(waiting, findsOneWidget);
      await tester.ensureVisible(find.text(S.openTally.en));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.openTally.en));
      await tester.pumpAndSettle();
      expect(find.text(S.tallyIntro.en), findsOneWidget);
      expect(find.text('2 waiting'), findsOneWidget);
    });

    testWidgets('Your plan turns the check-in off and hides amounts every day', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openYou(tester);
      expect(find.text(S.steadyPrivacy.en), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('steady-checkin')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('steady-hide')));
      await tester.pumpAndSettle();
      expect((core.checkinOn, core.hideAmounts), (false, true));
      await openTab(tester, S.todayTab);
      expect(find.text(S.checkinQuestion.en), findsNothing);
      expect(find.text(S.amountHidden.en), findsOneWidget);
    });

    testWidgets('deleting the check-ins confirms first', (tester) async {
      final core = FakeCore()..feelings['2026-01-01'] = 'uneasy';
      await pumpApp(tester, core: core, language: 'fr');
      await openYou(tester, french: true);
      await tester.scrollUntilVisible(find.text(S.forgetFeelings.fr), 200);
      await tester.ensureVisible(find.text(S.forgetFeelings.fr));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.forgetFeelings.fr));
      await tester.pumpAndSettle();
      expect(find.text(S.forgetFeelingsBody.fr), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, S.delete.fr));
      await tester.pumpAndSettle();
      expect(core.feelings, isEmpty);
      expect(find.text(S.forgetFeelingsDone.fr), findsOneWidget);
    });

    testWidgets('today’s questions: one at a time inside a hard three-a-day budget', (
      tester,
    ) async {
      final core = FakeCore()
        ..memoryList.clear()
        ..orders.clear();
      for (final q in ['Still profitable?', 'Still growing?', 'Still the leader?']) {
        core.savedChecks.add(('t1', CheckInput(id: null, bucket: 'drift', question: q), null));
      }
      await pumpApp(tester, core: core);
      final card = find.byKey(const ValueKey('today-questions'));
      await tester.scrollUntilVisible(card, 200);
      expect(card, findsOneWidget);
      // Four are due; Today's budget is three, and only the oldest shows.
      expect(find.byKey(const ValueKey('today-question-text-c1')), findsOneWidget);
      expect(find.byKey(const ValueKey('today-question-text-new-k0')), findsNothing);
      expect(find.descendant(of: card, matching: find.byType(OutlinedButton)), findsNWidgets(3));
      expect(find.text('Question 1 of 3 today'), findsOneWidget);
      expect(find.text('1 more can wait until tomorrow.'), findsOneWidget);
      expect(
        find.text('3 check-up questions are ready today. Start with the first one below.'),
        findsOneWidget,
      );

      Future<void> answer(String key) async {
        final button = find.byKey(ValueKey('today-answer-$key-yes'));
        await tester.ensureVisible(card);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await answer('c1');
      expect(find.byKey(const ValueKey('today-question-text-c1')), findsNothing);
      expect(find.byKey(const ValueKey('today-question-text-new-k0')), findsOneWidget);
      expect(find.text('Question 2 of 3 today'), findsOneWidget);

      await answer('new-k0');
      expect(find.byKey(const ValueKey('today-question-text-new-k1')), findsOneWidget);
      expect(find.text('Question 3 of 3 today'), findsOneWidget);

      await answer('new-k1');
      expect(core.answers, [('t1', 'c1', 'yes'), ('t1', 'new-k0', 'yes'), ('t1', 'new-k1', 'yes')]);
      expect(find.byKey(const ValueKey('today-question-text-new-k2')), findsNothing);
      for (var i = 0; i < 3; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, 300));
        await tester.pumpAndSettle();
      }
      expect(find.text(S.questionsDoneToday.en), findsOneWidget);
      expect(find.text(S.nextStepDoneToday.en), findsOneWidget);
      expect(find.text(S.nextStepNone.en), findsNothing);
      expect(card, findsOneWidget);
    });

    testWidgets('today’s questions in French, dark, on a laptop', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core, size: laptop, theme: ThemeMode.dark, language: 'fr');
      final card = find.byKey(const ValueKey('today-questions'));
      await tester.scrollUntilVisible(card, 200);
      expect(card, findsOneWidget);
      expect(find.text(S.questionsKicker.fr.toUpperCase()), findsOneWidget);
      expect(find.text('Ses dirigeants prévoient-ils encore de la croissance?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('today-answer-c1-no')));
      await tester.pumpAndSettle();
      expect(core.answers, [('t1', 'c1', 'no')]);
      expect(card, findsNothing);
    });

    testWidgets('Tally’s first-use question points to Your plan, not Settings', (tester) async {
      final core = FakeCore()..agentChosen = false;
      await pumpApp(tester, core: core);
      await tester.tap(find.byKey(const ValueKey('agent-question-open')));
      await tester.pumpAndSettle();
      expect(find.text(S.agentQuestionBodyInvest.en), findsOneWidget);
      expect(find.text('You can change this at any time in Settings.'), findsNothing);
    });

    testWidgets('hide-counts mode turns Today’s question counts into words', (tester) async {
      final core = FakeCore()
        ..memoryList.clear()
        ..orders.clear();
      for (final q in ['Still profitable?', 'Still growing?', 'Still the leader?']) {
        core.savedChecks.add(('t1', CheckInput(id: null, bucket: 'drift', question: q), null));
      }
      await pumpApp(tester, core: core, access: const AccessSettings({AccessSetting.hideCounts}));
      await tester.scrollUntilVisible(find.byKey(const ValueKey('today-questions')), 200);
      expect(find.text(S.nextStepChecksSome.en), findsOneWidget);
      expect(find.text(S.questionsProgressWords.en), findsOneWidget);
      expect(find.text(S.questionsLaterWords.en), findsOneWidget);
      expect(find.textContaining('Question 1 of'), findsNothing);
    });

    testWidgets('focus mode keeps Today to what needs an answer', (tester) async {
      await pumpApp(tester, access: const AccessSettings({AccessSetting.focusMode}));
      await tester.scrollUntilVisible(find.byKey(const ValueKey('today-questions')), 200);
      expect(find.byKey(const ValueKey('today-questions')), findsOneWidget);
      expect(find.text(InvestPortfolio.value.en), findsNothing);
      expect(find.text(InvestPortfolio.changed.en), findsNothing);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('today-reference-toggle')), 200);
      await tester.tap(find.byKey(const ValueKey('today-reference-toggle')));
      await tester.pumpAndSettle();
      expect(find.text(InvestPortfolio.value.en), findsOneWidget);
    });
  });

  group('portfolio', () {
    testWidgets('Today says the value, its change since the last check, and what changed', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.scrollUntilVisible(find.text(InvestPortfolio.value.en), 200);
      expect(find.text(InvestPortfolio.value.en), findsOneWidget);
      expect(find.text(r'CA$11,628.00'), findsOneWidget);
      expect(find.text('Up 0.2% since the last check'), findsOneWidget);
      // The trend in words, with the market index over the same days.
      expect(
        find.text('Since Oct 22, 2026: up 1.1%. The market index, over the same days: down 0.8%.'),
        findsOneWidget,
      );
      expect(find.text(r'Low CA$11,500.00 · high CA$11,628.00'), findsOneWidget);
      await tester.scrollUntilVisible(find.text(InvestPortfolio.changed.en), 200);
      expect(find.text('XEQT.TO did most of the lifting this week.'), findsOneWidget);
    });

    testWidgets('an anxious day keeps the percentages and hides every amount', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await tester.tap(find.byKey(const ValueKey('feel-anxious')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Up 0.2% since the last check'), 200);
      expect(find.text('Up 0.2% since the last check'), findsOneWidget);
      expect(find.textContaining(r'CA$'), findsNothing);

      await openPortfolio(tester);
      expect(find.textContaining(r'CA$'), findsNothing);
      // Gains and shares stay as percentages.
      expect(find.text('+9.5%'), findsOneWidget);
      expect(find.text('32.2%'), findsOneWidget);
    });

    testWidgets('Portfolio: the value against what was paid, cash apart, in a fixed order', (
      tester,
    ) async {
      await pumpApp(tester, holdingsDensity: HoldingDensity.detailed);
      await openPortfolio(tester);
      expect(find.text(r'CA$11,628.00'), findsOneWidget);
      expect(
        find.text(r'Your holdings are up 5.9% from what you paid (CA$9,800.00)'),
        findsOneWidget,
      );
      expect(find.text(r'Plus CA$1,250.00 in cash'), findsOneWidget);
      final first = tester.getTopLeft(find.text('VTI').first);
      final second = tester.getTopLeft(find.text('iShares Core Equity ETF Portfolio'));
      expect(first.dy, lessThan(second.dy));
      expect(find.text(r'+9.5% · CA$324.00'), findsOneWidget);
      expect(find.text(InvestPortfolio.costBasis.en), findsNWidgets(2));
      expect(find.text(r'CA$3,420.00'), findsOneWidget);
      expect(find.text('Target 40%'), findsOneWidget);
      // Priced at what was paid: said, with why on hover or long-press.
      expect(find.text(InvestPortfolio.fromPaid.en), findsOneWidget);
    });

    testWidgets(
      'a holding card keeps identity, calm performance, allocation and guidance together',
      (tester) async {
        await pumpApp(tester);
        await openPortfolio(tester);
        final card = find.byKey(const ValueKey('holding-XEQT.TO'));
        await tester.scrollUntilVisible(card, 200);
        expect(card, findsOneWidget);
        expect(find.descendant(of: card, matching: find.text('XEQT.TO')), findsOneWidget);
        expect(
          find.descendant(of: card, matching: find.text('iShares Core Equity ETF Portfolio')),
          findsOneWidget,
        );
        expect(find.descendant(of: card, matching: find.text(r'CA$3,744.00')), findsOneWidget);
        expect(
          find.descendant(of: card, matching: find.text(r'+9.5% · CA$324.00')),
          findsOneWidget,
        );
        final performance = tester.widget<Text>(
          find.descendant(of: card, matching: find.text(r'+9.5% · CA$324.00')),
        );
        expect(performance.style?.color, DutivaTokens.light.text2);
        expect(
          find.descendant(of: card, matching: find.text(InvestPortfolio.portfolioShare.en)),
          findsOneWidget,
        );
        expect(find.descendant(of: card, matching: find.text('32.2%')), findsOneWidget);
        expect(find.descendant(of: card, matching: find.text('Hold')), findsOneWidget);
        expect(
          find.descendant(of: card, matching: find.text(InvestPortfolio.viewReasoning.en)),
          findsOneWidget,
        );
        // Comfortable is the default: detail fields wait inside the holding's details.
        expect(find.descendant(of: card, matching: find.text('Target 40%')), findsNothing);

        await tester.ensureVisible(card);
        await tester.pumpAndSettle();
        await tester.tap(card);
        await tester.pumpAndSettle();
        expect(find.text(InvestPortfolio.costBasis.en), findsOneWidget);
        expect(find.text(r'CA$3,420.00'), findsOneWidget);
        expect(find.text(InvestPortfolio.quantity.en), findsOneWidget);
        expect(find.text(InvestPortfolio.target.en), findsOneWidget);
        expect(find.text('40%'), findsOneWidget);
        expect(find.text(InvestPortfolio.livePrice.en), findsOneWidget);
      },
    );

    testWidgets('focus density reduces a holding card without losing guidance', (tester) async {
      await pumpApp(tester, holdingsDensity: HoldingDensity.focus);
      await openPortfolio(tester);
      final card = find.byKey(const ValueKey('holding-XEQT.TO'));
      await tester.scrollUntilVisible(card, 200);
      expect(find.descendant(of: card, matching: find.text('XEQT.TO')), findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('iShares Core Equity ETF Portfolio')),
        findsNothing,
      );
      expect(find.descendant(of: card, matching: find.text('+9.5%')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text(r'+9.5% · CA$324.00')), findsNothing);
      expect(
        find.descendant(of: card, matching: find.text(InvestPortfolio.portfolioShare.en)),
        findsNothing,
      );
      expect(find.descendant(of: card, matching: find.text('Hold')), findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text(InvestPortfolio.viewReasoning.en)),
        findsOneWidget,
      );
    });

    testWidgets('hidden holding groups stay available in the holding details', (tester) async {
      await pumpApp(
        tester,
        holdingPerformance: false,
        holdingAllocation: false,
        holdingGuidance: false,
      );
      await openPortfolio(tester);
      final card = find.byKey(const ValueKey('holding-XEQT.TO'));
      await tester.scrollUntilVisible(card, 200);
      expect(find.descendant(of: card, matching: find.textContaining('+9.5%')), findsNothing);
      expect(
        find.descendant(of: card, matching: find.text(InvestPortfolio.portfolioShare.en)),
        findsNothing,
      );
      expect(find.descendant(of: card, matching: find.text('Hold')), findsNothing);

      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.text(InvestPortfolio.performance.en), findsOneWidget);
      expect(find.textContaining(r'+9.5% · CA$324.00'), findsOneWidget);
      expect(find.text(InvestPortfolio.portfolioShare.en), findsOneWidget);
      expect(find.text('Hold'), findsOneWidget);
    });

    testWidgets('holding display preferences open from holdings with a live preview', (
      tester,
    ) async {
      await pumpApp(tester, language: 'fr');
      await openPortfolio(tester, french: true);
      final button = find.byKey(const ValueKey('holding-display-button'));
      await tester.scrollUntilVisible(button, 200);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(find.text(S.displayPreferences.fr), findsOneWidget);
      expect(find.text(S.livePreview.fr), findsOneWidget);
      expect(find.byKey(const ValueKey('holding-performance-toggle')), findsOneWidget);
      expect(find.text('iShares Core Equity ETF Portfolio'), findsWidgets);

      await tester.tap(find.text(S.densityFocus.fr));
      await tester.pumpAndSettle();
      expect(find.text('iShares Core Equity ETF Portfolio'), findsNothing);
    });

    testWidgets('holdings stay bounded behind a counted show-all line', (tester) async {
      Holding extra(String id, String symbol, String name) => Holding(
        id: id,
        accountId: 'a2',
        accountName: 'TFSA',
        symbol: symbol,
        name: name,
        assetClass: 'etf',
        quantity: '1',
        value: '100.00',
        cost: '99.00',
        gain: '1.00',
        gainChange: const ValueChange(direction: 'up', pct: '1.0'),
        sharePct: '0.8',
        priceSource: 'snapshot',
      );
      final core = FakeCore()
        ..extraHoldings = [
          extra('h3', 'XTA', 'Extra Holding A'),
          extra('h4', 'XTB', 'Extra Holding B'),
        ];
      await pumpApp(tester, core: core);
      await openPortfolio(tester);
      expect(find.text('Extra Holding A'), findsOneWidget);
      expect(find.text('Extra Holding B'), findsNothing);
      await tester.scrollUntilVisible(find.text('Show all 4'), 200);
      await tester.ensureVisible(find.text('Show all 4'));
      await tester.pumpAndSettle();
      expect(find.text('Show all 4'), findsOneWidget);
      await tester.tap(find.text('Show all 4'));
      await tester.pumpAndSettle();
      expect(find.text('Extra Holding B'), findsOneWidget);
      expect(find.text(InvestCommon.showFewer.en), findsOneWidget);
    });

    testWidgets('in French and dark, on a laptop', (tester) async {
      await pumpApp(tester, size: laptop, theme: ThemeMode.dark, language: 'fr');
      String fr(String a) => formatMoney(a, 'CAD', french: true);
      expect(find.text(fr('11628.00')), findsOneWidget);
      expect(find.text('En hausse de 0,2 % depuis la dernière vérification'), findsOneWidget);
      await openPortfolio(tester, french: true);
      final context = tester.element(find.byType(LedgerScreen));
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(find.text(fr('11628.00')), findsOneWidget);
      expect(find.text('Plus ${fr('1250.00')} en liquidités'), findsOneWidget);
      expect(find.text(InvestPortfolio.holdings.fr), findsOneWidget);
    });

    testWidgets('a missing exchange rate means no total, and says which currency', (tester) async {
      await pumpApp(tester, core: FakeCore()..noRate = true);
      await openPortfolio(tester);
      expect(find.text(InvestPortfolio.noTotal.en), findsOneWidget);
      await tester.scrollUntilVisible(find.textContaining('USD'), 200);
      expect(find.textContaining(investErrorMessage('fx_missing').en), findsOneWidget);
    });

    testWidgets('before the first daily check, Today says so and nothing is made up', (
      tester,
    ) async {
      await pumpApp(tester, core: FakeCore()..noDailyValues = true);
      await tester.scrollUntilVisible(find.text(InvestPortfolio.noValue.en), 200);
      expect(find.text(InvestPortfolio.noValue.en), findsOneWidget);
      expect(find.text(r'CA$11,628.00'), findsNothing);
      await openPortfolio(tester);
      expect(find.text(InvestPortfolio.trackEmpty.en), findsOneWidget);
    });

    testWidgets('nothing new overnight is one quiet line, not a card', (tester) async {
      await pumpApp(tester, core: FakeCore()..overnightItems = const []);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('overnight-none')), 200);
      expect(
        find.text('What changed overnight: nothing new from the last daily check.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('overnight')), findsNothing);
    });
  });

  group('preview book', () {
    testWidgets('says so, never syncs, and has no sign-out', (tester) async {
      final core = FakeCore()..email = null;
      await pumpApp(tester, core: core, preview: true, language: 'fr');
      expect(find.text(S.previewBanner.fr), findsOneWidget);
      await tester.scrollUntilVisible(find.text(InvestPortfolio.value.fr), 200);
      expect(find.text(InvestPortfolio.value.fr), findsOneWidget);
      expect(find.byTooltip(S.syncNow.fr), findsNothing);
      expect(core.syncs, 0);
      // The account page on a phone has its own app bar; no sync there either.
      await openTfsa(tester, french: true);
      expect(find.byTooltip(S.syncNow.fr), findsNothing);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await openYou(tester, french: true);
      expect(find.text(S.signOut.fr), findsNothing);
    });
  });

  group('account list', () {
    testWidgets('totals cash per currency, in English', (tester) async {
      await pumpApp(tester);
      await openPortfolio(tester);
      await tester.scrollUntilVisible(find.text(S.totalCash.en), 200);
      expect(find.text(S.totalCash.en), findsOneWidget);
      // Never a bare dollar sign: CAD reads CA$.
      expect(find.text(r'CA$1,250.00'), findsOneWidget);
      expect(find.text(r'2 accounts · CA$1,300.00 after 1 pending'), findsOneWidget);
    });

    testWidgets('the standing disclaimer shows on the ledger and at sign-in', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openPortfolio(tester);
      await tester.scrollUntilVisible(find.text(S.disclaimer.en), 200);
      expect(find.text(S.disclaimer.en), findsOneWidget);

      core.email = null;
      await pumpApp(tester, core: core, language: 'fr');
      expect(find.text(S.signInTitle.fr), findsWidgets);
      expect(find.text(S.disclaimer.fr), findsOneWidget);
    });

    testWidgets('and in French, dark', (tester) async {
      await pumpApp(tester, theme: ThemeMode.dark, language: 'fr');
      await openPortfolio(tester, french: true);
      final context = tester.element(find.byType(LedgerScreen));
      expect(Theme.of(context).brightness, Brightness.dark);
      await tester.scrollUntilVisible(find.text(S.totalCash.fr), 200);
      expect(find.text(S.totalCash.fr), findsOneWidget);
      // French amounts use a narrow no-break space; build them the same way.
      String fr(String a) => formatMoney(a, 'CAD', french: true);
      expect(find.text(fr('1250.00')), findsOneWidget);
      expect(find.text('2 comptes · ${fr('1300.00')} après 1 en attente'), findsOneWidget);
    });
  });

  group('sync status', () {
    for (final kind in [FailureKind.offline, FailureKind.server]) {
      testWidgets('a failed sync ($kind) is a chip, not a full-width banner', (tester) async {
        final core = FakeCore()..syncFailure = Failure(kind: kind, code: '');
        final (book, _, _) = await pumpApp(tester, core: core);
        await openPortfolio(tester);
        await book.sync();
        await tester.pumpAndSettle();
        final chip = find.byKey(const ValueKey('sync-chip'));
        expect(chip, findsOneWidget);
        final box = (tester.widget<Container>(chip).decoration! as BoxDecoration);
        expect(box.borderRadius, BorderRadius.circular(Radii.pill));

        core.syncFailure = null;
        await book.sync();
        await tester.pumpAndSettle();
        expect(chip, findsNothing);
      });
    }
  });

  group('ledger', () {
    testWidgets('groups entries under month headers', (tester) async {
      await pumpApp(tester);
      await openTfsa(tester);
      expect(find.text('November 2026'), findsOneWidget);
      expect(find.text('October 2026'), findsOneWidget);
    });

    testWidgets('French month headers', (tester) async {
      await pumpApp(tester, language: 'fr');
      await openTfsa(tester, french: true);
      expect(find.text('novembre 2026'), findsOneWidget);
      expect(find.text('octobre 2026'), findsOneWidget);
    });

    testWidgets('a pending entry can be cancelled after confirming', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openTfsa(tester);
      expect(find.text(S.pending.en), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, S.cancelEntry.en));
      await tester.pumpAndSettle();
      expect(find.text(S.cancelEntryBody.en), findsOneWidget);
      // Keeping it changes nothing.
      await tester.tap(find.text(S.keepEntry.en));
      await tester.pumpAndSettle();
      expect(core.cancelled, isEmpty);

      await tester.tap(find.widgetWithText(TextButton, S.cancelEntry.en));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, S.cancelEntry.en));
      await tester.pumpAndSettle();
      expect(core.cancelled, ['op-1']);
      expect(find.text(S.entryCancelled.en), findsOneWidget);
      expect(find.text(S.pending.en), findsNothing);
      expect(find.text('November 2026'), findsNothing);
    });

    testWidgets('a cancel the sync beat says why, in French', (tester) async {
      final core = FakeCore()
        ..cancelFailure = const Failure(kind: FailureKind.alreadySent, code: '');
      await pumpApp(tester, core: core, language: 'fr');
      await openTfsa(tester, french: true);
      await tester.tap(find.widgetWithText(TextButton, S.cancelEntry.fr));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, S.cancelEntry.fr));
      await tester.pumpAndSettle();
      expect(find.text(S.errAlreadySent.fr), findsOneWidget);
      expect(find.text(S.pending.fr), findsOneWidget);
    });

    testWidgets('the record sheet stays above the keyboard', (tester) async {
      await pumpApp(tester);
      await openTfsa(tester);
      await tester.tap(find.text(S.record.en));
      await tester.pumpAndSettle();
      // Open a 400 px keyboard, as a phone does when the amount field takes focus.
      tester.view.viewInsets = const FakeViewPadding(bottom: 400);
      await tester.pumpAndSettle();
      final save = tester.getRect(find.widgetWithText(FilledButton, S.save.en));
      expect(save.bottom, lessThanOrEqualTo(phone.height - 400));
    });

    testWidgets('a laptop window shows list and ledger side by side', (tester) async {
      await pumpApp(tester, size: laptop);
      await openPortfolio(tester);
      // The first account is selected; picking TFSA shows its ledger
      // without leaving the list.
      await tester.scrollUntilVisible(
        find.text('RRSP'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('RRSP'), findsOneWidget);
      await openTfsa(tester);
      expect(find.text('RRSP'), findsOneWidget);
      expect(find.text('November 2026'), findsOneWidget);
    });
  });

  group('native feel', () {
    testWidgets('a phone gets a bottom bar; a laptop window gets a rail', (tester) async {
      await pumpApp(tester);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      await pumpApp(tester, size: laptop);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
    });

    testWidgets('tapping the current tab returns it to its first screen', (tester) async {
      await pumpApp(tester);
      await openTfsa(tester);
      expect(find.text('November 2026'), findsOneWidget);
      await tester.tap(find.text(S.portfolioTab.en).last);
      await tester.pumpAndSettle();
      expect(find.text('November 2026'), findsNothing);
      await tester.scrollUntilVisible(find.text(S.totalCash.en), 200);
      expect(find.text(S.totalCash.en), findsOneWidget);
    });

    testWidgets('each tab keeps its place', (tester) async {
      await pumpApp(tester);
      await openTfsa(tester);
      await openYou(tester);
      await tester.tap(find.text(S.portfolioTab.en).last);
      await tester.pumpAndSettle();
      // Back on Portfolio, still in the TFSA ledger.
      expect(find.text('November 2026'), findsOneWidget);
    });

    testWidgets('iOS gets its own tab bar, controls and dialogs', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await pumpApp(tester);
        expect(find.byType(CupertinoTabBar), findsOneWidget);
        await openYou(tester);
        final themes = find.byType(CupertinoSlidingSegmentedControl<ThemeMode>);
        await tester.scrollUntilVisible(themes, 200);
        expect(themes, findsOneWidget);
        await tester.scrollUntilVisible(find.text(S.signOut.en), 200);
        await tester.ensureVisible(find.text(S.signOut.en));
        await tester.pumpAndSettle();
        await tester.tap(find.text(S.signOut.en));
        await tester.pumpAndSettle();
        expect(find.byType(CupertinoAlertDialog), findsOneWidget);
        await tester.tap(find.text(S.cancel.en));
        await tester.pumpAndSettle();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('Tally review', () {
    testWidgets('an extraction proposal lists its rows before acceptance', (tester) async {
      final core = FakeCore();
      core.inbox.add(
        const TallySuggestion(
          id: 'x1',
          kind: 'extraction',
          title: 'Statement positions',
          payload: '{"positions":[{"symbol":"VFV","quantity":"4","avgCost":"110","currency":"CAD"},{"symbol":"XEQT","quantity":"2"}]}',
          createdAt: '2026-11-20T15:01:00Z',
        ),
      );
      await pumpApp(tester, core: core);
      await openTab(tester, S.tallyTab);
      await tester.tap(find.byKey(const ValueKey('tally-inbox')));
      await tester.pumpAndSettle();
      expect(find.text('VFV — 4 units · cost CA\$110.00'), findsOneWidget);
      expect(find.text('XEQT — 2 units · cost not read — priced when accepted'), findsOneWidget);
    });
  });

  group('memories', () {
    Future<void> openMemories(WidgetTester tester, {bool french = false}) async {
      await openTab(tester, S.tallyTab, french: french);
      await tester.tap(find.text(french ? S.memories.fr : S.memories.en));
      await tester.pumpAndSettle();
    }

    Memory memory(FakeCore core, String id) => core.memoryList.firstWhere((m) => m.id == id);

    testWidgets('Tally opens Memories, with what is waiting on the tab', (tester) async {
      await pumpApp(tester);
      // One draft and one review wait for the holder: the tab says so.
      expect(find.descendant(of: find.byType(Badge), matching: find.text('2')), findsOneWidget);
      await openTab(tester, S.tallyTab);
      expect(find.text('2 waiting'), findsOneWidget);
      await tester.tap(find.text(S.memories.en));
      await tester.pumpAndSettle();
      expect(find.text(S.memoriesHint.en), findsOneWidget);
      expect(find.text(S.stillTrueTitle.en), findsOneWidget);
      expect(find.text(S.memoriesWaiting.en), findsOneWidget);
      expect(find.text('Keeps three months of expenses in cash'), findsOneWidget);
      expect(find.text(S.sourceTally.en), findsWidgets);
      expect(find.text('VDY'), findsOneWidget);
    });

    testWidgets('a carried memory is shown in full, filed by the holder, kept only on Keep', (
      tester,
    ) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      final before = core.memoryList.length;
      CarryInbox.instance.arrive('  Retire at 60\r\n');
      await tester.pumpAndSettle();
      expect(find.text(CarryText.receiveTitle.en), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byKey(const ValueKey('carry-text'))).controller!.text,
        'Retire at 60',
      );
      expect(find.text('Tally won’t read it until you allow it.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('carry-let-go')));
      await tester.pumpAndSettle();
      expect(core.memoryList.length, before);
      CarryInbox.instance.arrive('Retire at 60');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('carry-kind-plan')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('carry-keep')));
      await tester.pumpAndSettle();
      final kept = core.memoryList.first;
      expect(
        (kept.text, kept.kind, kept.source, kept.assistantMayRead),
        ('Retire at 60', 'plan', 'imported', false),
      );
    });

    testWidgets('a kept memory is sent as its words alone, naming Dutiva Wellness', (tester) async {
      final core = FakeCore();
      final here = await core.remember(
        const NewMemory(
          text: 'Only on this phone',
          kind: 'fact',
          deviceOnly: true,
          assistantMayRead: false,
          imported: false,
        ),
      );
      final sent = <String>[];
      final previous = carryOut;
      carryOut = (text, _) async => sent.add(text);
      addTearDown(() => carryOut = previous);
      await pumpApp(tester, core: core);
      await openMemories(tester);
      // Kept on this device only: no way out.
      await tester.tap(find.text('Only on this phone'));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('memory-send-$here')), findsNothing);
      await tester.tap(find.text(S.cancel.en));
      await tester.pumpAndSettle();
      // Scrolled clear of the floating button, as a member would.
      final kept = find.text('Keeps three months of expenses in cash');
      await tester.ensureVisible(kept);
      await tester.drag(find.byType(ListView).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(kept);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('memory-send-m1')));
      await tester.pumpAndSettle();
      final carryText = find.byKey(const ValueKey('carry-out-text'));
      expect(carryText, findsOneWidget);
      expect(tester.widget(carryText), isA<Text>());
      expect(find.ancestor(of: carryText, matching: find.byType(SelectionArea)), findsOneWidget);
      expect(find.textContaining('choose Dutiva Wellness next'), findsOneWidget);
      await tester.tap(find.text(CarryText.sendGo.en));
      await tester.pumpAndSettle();
      expect(sent, ['Keeps three months of expenses in cash']);
    });

    test('a carried copy reads like a memory the member kept (ADR-0002)', () {
      expect(sourceLabel('imported'), S.sourceManual);
      expect(sourceLabel('member_entered'), S.sourceManual);
      expect(sourceLabel('model_proposed'), S.sourceTally);
    });

    testWidgets('accepting a draft keeps it, and Tally may read it', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMemories(tester);
      await tester.tap(find.widgetWithText(FilledButton, S.accept.en));
      await tester.pumpAndSettle();
      final d = memory(core, 'd1');
      expect((d.confirmed, d.assistantMayRead), (true, true));
      expect(find.text(S.memoriesWaiting.en), findsNothing);
    });

    testWidgets('dismissing a draft and answering "still true?"', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMemories(tester);
      await tester.tap(find.widgetWithText(TextButton, S.decline.en));
      await tester.pumpAndSettle();
      expect(core.memoryList.any((m) => m.id == 'd1'), isFalse);
      await tester.tap(find.widgetWithText(OutlinedButton, S.stillTrue.en));
      await tester.pumpAndSettle();
      expect(memory(core, 'r1').reviewAt, isNull);
      expect(find.text(S.stillTrueTitle.en), findsNothing);
    });

    testWidgets('a new memory kept on this device only', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMemories(tester);
      await tester.tap(find.text(S.addMemory.en));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Never more than 10% in one company');
      await tester.tap(find.widgetWithText(ChoiceChip, S.kindPreferenceLabel.en));
      await tester.tap(find.text(S.deviceOnly.en));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, S.saveMemory.en));
      await tester.pumpAndSettle();
      final m = core.memoryList.first;
      expect(
        (m.text, m.kind, m.deviceOnly, m.assistantMayRead),
        ('Never more than 10% in one company', 'preference', true, false),
      );
      expect(find.text(S.onThisDevice.en), findsOneWidget);
      expect(find.byTooltip(S.notReadable.en), findsWidgets);
    });

    testWidgets('a held memory shows its review state and syncs again by choice', (tester) async {
      final core = FakeCore();
      final first = core.memoryList.first;
      core.memoryList[0] = Memory(
        id: first.id,
        kind: first.kind,
        subjectKind: first.subjectKind,
        subjectRef: first.subjectRef,
        text: first.text,
        source: first.source,
        deviceOnly: first.deviceOnly,
        assistantMayRead: first.assistantMayRead,
        confirmed: first.confirmed,
        reviewAt: first.reviewAt,
        createdAt: first.createdAt,
        pendingSync: first.pendingSync,
        syncState: 'held',
      );
      await pumpApp(tester, core: core);
      await openMemories(tester);
      expect(find.text(S.syncHeld.en), findsOneWidget);
      await tester.tap(find.text(first.text));
      await tester.pumpAndSettle();
      expect(find.text(S.syncRetry.en), findsOneWidget);
      await tester.tap(find.text(S.syncRetry.en));
      await tester.pumpAndSettle();
      expect(memory(core, first.id).pendingSync, isTrue);
    });

    testWidgets('editing the words and withdrawing Tally’s access', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMemories(tester);
      await tester.tap(find.text('Keeps three months of expenses in cash'));
      await tester.pumpAndSettle();
      expect(find.text(S.editMemory.en), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Keeps six months of expenses in cash');
      await tester.tap(find.text(S.tallyMayRead.en));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, S.saveMemory.en));
      await tester.pumpAndSettle();
      final m = memory(core, 'm1');
      expect((m.text, m.assistantMayRead), ('Keeps six months of expenses in cash', false));
    });

    testWidgets('removing is undoable, and goes through when not undone', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMemories(tester);
      Future<void> remove() async {
        await tester.tap(find.text('Prefers dividend payers'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(S.removeMemory.en));
        await tester.pumpAndSettle();
      }

      await remove();
      expect(find.text('Removed: Prefers dividend payers'), findsOneWidget);
      expect(find.text('Prefers dividend payers'), findsNothing);
      await tester.tap(find.text(S.undo.en));
      await tester.pumpAndSettle();
      expect(core.memoryList.any((m) => m.id == 'm2'), isTrue);
      expect(find.text('Prefers dividend payers'), findsOneWidget);

      await remove();
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(core.memoryList.any((m) => m.id == 'm2'), isFalse);
    });

    testWidgets('swipe a memory away, and it goes when not undone', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMemories(tester);
      await tester.drag(find.text('Prefers dividend payers'), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(find.text('Removed: Prefers dividend payers'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(core.memoryList.any((m) => m.id == 'm2'), isFalse);
    });

    testWidgets('stop Tally reading all memories, after confirming', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMemories(tester);
      await tester.scrollUntilVisible(find.text(S.revokeAll.en), 200);
      // Clear of the floating Add button, as the list's end padding allows.
      await tester.drag(find.byType(ListView).last, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.revokeAll.en));
      await tester.pumpAndSettle();
      expect(find.text(S.revokeAllBody.en), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, S.revokeAll.en));
      await tester.pumpAndSettle();
      expect(core.consentRevoked, isTrue);
      expect(find.text(S.revokeAllDone.en), findsOneWidget);
    });

    testWidgets('a memory the core refuses says why', (tester) async {
      final core = FakeCore()
        ..memoryFailure = const Failure(kind: FailureKind.invalidMemory, code: '');
      await pumpApp(tester, core: core);
      await openMemories(tester);
      await tester.tap(find.text(S.addMemory.en));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, S.saveMemory.en));
      await tester.pumpAndSettle();
      expect(find.text(S.errMemory.en), findsOneWidget);
    });

    testWidgets('in French and dark, on a laptop, the form is a dialog', (tester) async {
      await pumpApp(tester, size: laptop, language: 'fr', theme: ThemeMode.dark);
      await openMemories(tester, french: true);
      expect(find.text(S.memoriesHint.fr), findsOneWidget);
      expect(find.text(S.stillTrueTitle.fr), findsOneWidget);
      expect(find.text(S.sourceTally.fr), findsWidgets);
      await tester.tap(find.text(S.addMemory.fr));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text(S.deviceOnly.fr), findsOneWidget);
    });

    testWidgets('the memory form stays clear of the navigation bar', (tester) async {
      // A three-button navigation bar, as Android phones and Googlebook OS show.
      tester.view.padding = const FakeViewPadding(bottom: 64);
      await pumpApp(tester);
      await openMemories(tester);
      await tester.tap(find.text(S.addMemory.en));
      await tester.pumpAndSettle();
      final save = tester.getRect(find.widgetWithText(FilledButton, S.saveMemory.en));
      expect(save.bottom, lessThanOrEqualTo(phone.height - 64));
    });

    testWidgets('the memory form stays above the keyboard', (tester) async {
      await pumpApp(tester);
      await openMemories(tester);
      await tester.tap(find.text(S.addMemory.en));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 400);
      await tester.pumpAndSettle();
      final save = tester.getRect(find.widgetWithText(FilledButton, S.saveMemory.en));
      expect(save.bottom, lessThanOrEqualTo(phone.height - 400));
    });
  });

  group('You', () {
    testWidgets('Your plan holds the access choices and remembers them', (tester) async {
      final (_, prefs, written) = await pumpApp(tester);
      await openYou(tester);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('access-hide_counts')), 200);
      await tester.ensureVisible(find.byKey(const ValueKey('access-hide_counts')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('access-hide_counts')));
      await tester.pumpAndSettle();
      expect(prefs.access.hideCounts, isTrue);
      expect(written['invest.hide_counts'], 'on');
    });

    testWidgets('switch the language and theme, and remember them', (tester) async {
      final (_, prefs, written) = await pumpApp(tester, theme: ThemeMode.system, language: null);
      await openYou(tester);
      await tester.scrollUntilVisible(find.text(S.french.en), 200);
      await tester.ensureVisible(find.text(S.french.en));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.french.en));
      await tester.pumpAndSettle();
      expect(prefs.language, 'fr');
      expect(written[languageKey], 'fr');
      // The screen and the tab bar are now French.
      expect(find.text(S.youTab.fr), findsWidgets);
      expect(find.text(S.portfolioTab.fr), findsWidgets);

      await tester.tap(find.text(S.dark.fr));
      await tester.pumpAndSettle();
      expect(written[themeKey], 'dark');
      final context = tester.element(find.byType(PlanScreen));
      expect(Theme.of(context).brightness, Brightness.dark);

      await tester.tap(find.text(S.followSystem.fr).first);
      await tester.pumpAndSettle();
      expect(written[themeKey], isNull);
    });

    testWidgets('French phone bottom navigation uses the compact Today label', (tester) async {
      await pumpApp(tester, size: const Size(390, 860), language: 'fr');
      final nav = find.byType(NavigationBar);
      expect(find.descendant(of: nav, matching: find.text('Auj.')), findsOneWidget);
      expect(find.descendant(of: nav, matching: find.text('Aujourd’hui')), findsNothing);
      expect(find.text(S.todayTab.fr), findsWidgets);
    });

    testWidgets('display density and holding groups are chosen in Your plan', (tester) async {
      final (_, prefs, written) = await pumpApp(tester);
      await openYou(tester);
      await tester.scrollUntilVisible(find.text(S.displayPreferences.en), 200);
      expect(prefs.holdingsDensity, HoldingDensity.comfortable);
      await tester.scrollUntilVisible(find.text(S.densityDetailed.en), 200);
      await tester.ensureVisible(find.text(S.densityDetailed.en));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.densityDetailed.en));
      await tester.pumpAndSettle();
      expect(prefs.holdingsDensity, HoldingDensity.detailed);
      expect(written[holdingsDensityKey], 'detailed');

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('holding-performance-toggle')),
        200,
      );
      await tester.tap(find.byKey(const ValueKey('holding-performance-toggle')));
      await tester.pumpAndSettle();
      expect(prefs.holdingPerformance, isFalse);
      expect(written[holdingPerformanceKey], 'off');
      await tester.tap(find.byKey(const ValueKey('holding-performance-toggle')));
      await tester.pumpAndSettle();
      expect(prefs.holdingPerformance, isTrue);
      expect(written[holdingPerformanceKey], isNull);
    });

    testWidgets('sign-out lives on You and confirms first', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openYou(tester);
      await tester.scrollUntilVisible(find.text('Signed in as m@example.ca'), 200);
      await tester.ensureVisible(find.text('Signed in as m@example.ca'));
      await tester.pumpAndSettle();
      expect(find.text('Signed in as m@example.ca'), findsOneWidget);
      await tester.ensureVisible(find.text(S.signOut.en));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, S.signOut.en));
      await tester.pumpAndSettle();
      expect(find.text(S.signOutPendingOne.en), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, S.signOut.en));
      await tester.pumpAndSettle();
      expect(core.email, isNull);
      expect(find.text(S.sendLink.en), findsOneWidget);
    });

    testWidgets('before sign-in, the settings sheet still offers language and access choices', (
      tester,
    ) async {
      final core = FakeCore()..email = null;
      final (_, _, written) = await pumpApp(tester, core: core);
      await tester.tap(find.byTooltip(S.settings.en));
      await tester.pumpAndSettle();
      expect(find.text(S.appearance.en), findsOneWidget);
      expect(find.text(S.french.en), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('access-focus_mode')));
      await tester.pumpAndSettle();
      expect(find.text(AccessText.focusMode.en), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('access-focus_mode')));
      await tester.pumpAndSettle();
      expect(written['invest.focus_mode'], 'on');
    });

    test('stored values that are not understood fall back to the system', () {
      final p = Prefs.fromStored(theme: 'sepia', language: 'de', write: (_, _) async {});
      expect((p.themeMode, p.language, p.locale), (ThemeMode.system, null, null));
      final q = Prefs.fromStored(theme: 'dark', language: 'fr', write: (_, _) async {});
      expect((q.themeMode, q.locale?.languageCode), (ThemeMode.dark, 'fr'));
      final density = Prefs.fromStored(
        holdingsDensity: 'detailed',
        holdingPerformance: false,
        write: (_, _) async {},
      );
      expect(density.holdingsDensity, HoldingDensity.detailed);
      expect(density.holdingPerformance, isFalse);
      final unknownDensity = Prefs.fromStored(holdingsDensity: 'sparse', write: (_, _) async {});
      expect(unknownDensity.holdingsDensity, HoldingDensity.comfortable);
      final access = AccessSettings.fromStored(
        (key) => key == 'invest.hide_counts' ? 'on' : null,
        'invest',
      );
      expect(access.hideCounts, isTrue);
      expect(access.focusMode, isFalse);
    });
  });

  testWidgets('the app lock covers the portfolio until the device unlocks it', (tester) async {
    tester.view.physicalSize = phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prefs = Prefs(
      themeMode: ThemeMode.light,
      language: 'en',
      lock: true,
      write: (_, _) async {},
    );
    final book = Book(FakeCore());
    await book.load();
    var answer = false;
    await tester.pumpWidget(
      InvestApp(boot: Future.value(book), prefs: prefs, unlock: (_) async => answer),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-locked')), findsOneWidget);
    answer = true;
    await tester.tap(find.text(S.unlock.en));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-locked')), findsNothing);
  });

  testWidgets('an unopened browser copy offers a confirmed fresh start', (tester) async {
    tester.view.physicalSize = phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prefs = Prefs(themeMode: ThemeMode.light, language: 'en', write: (_, _) async {});
    var resets = 0;
    final boot = Completer<Book>();
    await tester.pumpWidget(
      InvestApp(boot: boot.future, prefs: prefs, resetDeviceCopy: () async => resets++),
    );
    await tester.pump();
    boot.completeError(WebVaultOpenFailure(vaultName: 'invest', cause: 'store did not open'));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyNotOpened.en), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('start-fresh')));
    await tester.pumpAndSettle();
    expect(find.textContaining('erases only this browser’s encrypted copy'), findsOneWidget);
    expect(resets, 0);
    await tester.tap(find.text('Start fresh on this browser').last);
    await tester.pumpAndSettle();
    expect(resets, 1);
  });

  testWidgets('an unopened browser copy offers a confirmed fresh start in French', (tester) async {
    final boot = Future<Book>.error(
      WebVaultOpenFailure(vaultName: 'invest', cause: 'store did not open'),
    )..ignore();
    await tester.pumpWidget(
      InvestApp(
        boot: boot,
        prefs: Prefs(themeMode: ThemeMode.light, language: 'fr', write: (_, _) async {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyNotOpened.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsOneWidget);
  });

  testWidgets('an unreadable device copy offers a confirmed fresh start', (tester) async {
    var resets = 0;
    final boot = Future<Book>.error(const Failure(kind: FailureKind.storeLocked, code: 'wrong_key'))
      ..ignore();
    await tester.pumpWidget(
      InvestApp(
        boot: boot,
        prefs: Prefs(themeMode: ThemeMode.light, language: 'en', write: (_, _) async {}),
        resetNativeDeviceCopy: () async => resets++,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.deviceCopyNotOpened.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('start-fresh-device')));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.startFreshDeviceBody.en), findsOneWidget);
    await tester.tap(find.text(FrameText.cancel.en));
    await tester.pumpAndSettle();
    expect(resets, 0);

    await tester.tap(find.byKey(const ValueKey('start-fresh-device')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(FrameText.startFreshDevice.en).last);
    await tester.pumpAndSettle();
    expect(resets, 1);
  });

  testWidgets('an unreadable device copy offers a fresh start in French', (tester) async {
    final boot = Future<Book>.error(const Failure(kind: FailureKind.storeLocked, code: 'wrong_key'))
      ..ignore();
    await tester.pumpWidget(
      InvestApp(
        boot: boot,
        prefs: Prefs(themeMode: ThemeMode.light, language: 'fr', write: (_, _) async {}),
        resetNativeDeviceCopy: () async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.deviceCopyNotOpened.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsOneWidget);
  });

  testWidgets('a key-store failure never offers a fresh start', (tester) async {
    final boot = Future<Book>.error(
      const NativeKeyStoreFailure('read', 'secret_service_unavailable'),
    )..ignore();
    await tester.pumpWidget(
      InvestApp(
        boot: boot,
        prefs: Prefs(themeMode: ThemeMode.light, language: 'en', write: (_, _) async {}),
        resetNativeDeviceCopy: () async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.keyStoreNotUsed.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsNothing);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('a key-store failure never offers a fresh start in French', (tester) async {
    final boot = Future<Book>.error(
      const NativeKeyStoreFailure('read', 'secret_service_unavailable'),
    )..ignore();
    await tester.pumpWidget(
      InvestApp(
        boot: boot,
        prefs: Prefs(themeMode: ThemeMode.light, language: 'fr', write: (_, _) async {}),
        resetNativeDeviceCopy: () async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.keyStoreNotUsed.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsNothing);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('an unsupported browser setup never offers browser vault erasure', (tester) async {
    final boot = Future<Book>.error(const WebVaultUnsupportedFailure())..ignore();
    await tester.pumpWidget(
      InvestApp(
        boot: boot,
        prefs: Prefs(themeMode: ThemeMode.light, language: 'en', write: (_, _) async {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyUnsupported.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('an unsupported browser setup never offers browser vault erasure in French', (
    tester,
  ) async {
    final boot = Future<Book>.error(const WebVaultUnsupportedFailure())..ignore();
    await tester.pumpWidget(
      InvestApp(
        boot: boot,
        prefs: Prefs(themeMode: ThemeMode.light, language: 'fr', write: (_, _) async {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyUnsupported.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('an unrelated startup failure never offers browser vault erasure', (tester) async {
    tester.view.physicalSize = phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prefs = Prefs(themeMode: ThemeMode.light, language: 'en', write: (_, _) async {});
    var resets = 0;
    final boot = Completer<Book>();
    await tester.pumpWidget(
      InvestApp(boot: boot.future, prefs: prefs, resetDeviceCopy: () async => resets++),
    );
    await tester.pump();
    boot.completeError(StateError('network unavailable'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
    expect(resets, 0);
  });

  testWidgets('the passkey gate opens the vault only after unlock and asks once', (tester) async {
    tester.view.physicalSize = phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prefs = Prefs(language: 'en', lock: true, write: (_, _) async {});
    final boot = Completer<Book>();
    final book = Book(FakeCore());
    await book.load();
    var accepted = false;
    var appUnlocks = 0;
    await tester.pumpWidget(
      InvestApp(
        boot: boot.future,
        prefs: prefs,
        unlock: (_) async {
          appUnlocks++;
          return true;
        },
        unlockBeforeBoot: () async {
          if (!accepted) return false;
          boot.complete(book);
          return true;
        },
      ),
    );
    await tester.pumpAndSettle();
    final unlock = find.byKey(const ValueKey('unlock-vault'));
    expect(unlock, findsOneWidget);
    await tester.tap(unlock);
    await tester.pumpAndSettle();
    expect(unlock, findsOneWidget);
    expect(boot.isCompleted, isFalse);

    accepted = true;
    await tester.tap(unlock);
    await tester.pumpAndSettle();
    expect(boot.isCompleted, isTrue);
    expect(unlock, findsNothing);
    expect(find.byKey(const ValueKey('app-locked')), findsNothing);
    expect(appUnlocks, 0);
  });
}
