// Trades (phase 3): from Today and Portfolio, recording a trade the
// holder made (a calm confirm with "Sleep on it" beside the yes), the
// Charter's pause, drafting, approving and cancelling, the watchlist,
// recurring contributions and "what if prices moved?". Phone and laptop,
// English and French, light and dark.

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_invest/strings.dart';
import 'package:dutiva_invest/trades_screen.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_test.dart' show laptop, openPortfolio, pumpApp;
import 'fake_core.dart';

/// Trades, from Portfolio's card.
Future<void> openTradesTab(WidgetTester tester, {bool french = false}) async {
  await openPortfolio(tester, french: french);
  final card = find.byKey(const ValueKey('trades-card'));
  await tester.scrollUntilVisible(card, 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(card);
  await tester.pumpAndSettle();
  await tester.tap(card);
  await tester.pumpAndSettle();
  expect(find.byType(TradesScreen), findsOneWidget);
}

Future<void> tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  final lists = find.byType(Scrollable);
  if (f.evaluate().isEmpty && lists.evaluate().isNotEmpty) {
    await tester.scrollUntilVisible(f, 200, scrollable: lists.first);
  }
  await tap(tester, f);
}

const twentyWords =
    'I read the annual report and the fund still fits the plan I wrote down for the long run, '
    'so adding now is fine';

void main() {
  testWidgets('Today leads to the trade waiting; recording it asks calmly first', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    final next = find.byKey(const ValueKey('today-trades'));
    await tester.scrollUntilVisible(next, 200);
    expect(find.text(InvestTrades.sumWaitingOne.en.replaceAll('{n}', '1')), findsOneWidget);
    await tap(tester, find.text(InvestTrades.review.en).first);
    expect(find.byType(TradesScreen), findsOneWidget);

    await tapKey(tester, 'trade-o1');
    expect(find.text(InvestTrades.humanOnly.en), findsOneWidget);
    expect(find.text('Your alert “Big daily drop” suggested this trade.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('trade-price')), '30.95');
    await tapKey(tester, 'trade-record');
    // The confirm says what it records, with "Sleep on it" beside the yes.
    expect(find.text(InvestTrades.confirmLive.en), findsOneWidget);
    expect(find.text(InvestTrades.sleepOnIt.en), findsWidgets);
    await tap(tester, find.text(InvestTrades.execute.en).last);
    expect(find.text(InvestTrades.recorded.en), findsOneWidget);
    final (what, record) = core.tradeCalls.last;
    expect(what, 'record');
    expect((record! as RecordTrade).price, '30.95');
    expect(core.orders.firstWhere((o) => o.id == 'o1').stage, 'done');
  });

  testWidgets('"Sleep on it" leaves the trade as it was', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    await openTradesTab(tester);
    await tapKey(tester, 'trade-o1');
    await tapKey(tester, 'trade-record');
    await tap(tester, find.text(InvestTrades.sleepOnIt.en).last);
    expect(find.text(InvestTrades.sleptOn.en), findsOneWidget);
    expect(core.tradeCalls.where((c) => c.$1 == 'record'), isEmpty);
  });

  testWidgets('outside the plan: a reason of twenty words, then the wait (French, dark)', (
    tester,
  ) async {
    final core = FakeCore()
      ..outcomes.addAll(const [
        TradeOutcome(
          kind: 'needs_reason',
          minWords: 20,
          words: ['Je n’ajoute à un placement que jusqu’à 10 %.'],
          breaks: [TradeBreak(key: 'unchecked', symbol: 'XEQT.TO')],
          glass: [],
          needs: [],
        ),
        TradeOutcome(
          kind: 'cooling',
          coolingUntil: '2026-11-23T14:00:00Z',
          minWords: 20,
          words: [],
          breaks: [],
          glass: [],
          needs: [],
        ),
      ]);
    await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
    await openTradesTab(tester, french: true);
    await tapKey(tester, 'trade-o1');
    await tapKey(tester, 'trade-record');
    await tap(tester, find.text(InvestTrades.execute.fr).last);
    expect(find.byKey(const ValueKey('trade-asked')), findsOneWidget);
    expect(find.text(InvestTrades.oopTitle.fr), findsOneWidget);
    expect(find.text('XEQT.TO n’a pas de suivi en bonne voie.'), findsOneWidget);
    final send = find.byKey(const ValueKey('trade-reason-send'));
    await tester.enterText(find.byKey(const ValueKey('trade-reason')), 'trop court');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('trade-reason')), twentyWords);
    await tester.pumpAndSettle();
    await tap(tester, send);
    final (_, record) = core.tradeCalls.last;
    expect((record! as RecordTrade).reason, twentyWords);
    expect(find.byKey(const ValueKey('trade-cooling')), findsOneWidget);
  });

  testWidgets('draft a trade on a laptop, approve it, then cancel it', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, size: laptop);
    await openTradesTab(tester);
    await tap(tester, find.byKey(const ValueKey('trade-draft')));
    expect(find.byType(Dialog), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('draft-symbol')), 'vfv.to');
    await tester.enterText(find.byKey(const ValueKey('draft-qty')), '3');
    await tap(tester, find.byKey(const ValueKey('form-save')));
    expect(find.text(InvestTrades.drafted.en), findsOneWidget);
    final draft = core.tradeCalls.last.$2! as NewTrade;
    expect((draft.symbol, draft.quantity, draft.side), ('vfv.to', '3', 'buy'));

    await tapKey(tester, 'trade-new3');
    await tapKey(tester, 'trade-approve');
    expect(core.orders.first.stage, 'approved');
    await tapKey(tester, 'trade-new3');
    await tapKey(tester, 'trade-cancel');
    await tap(tester, find.text(InvestTrades.cancelTrade.en).last);
    expect(core.orders.first.stage, 'closed');
  });

  testWidgets('English grouped decimal text reaches the core unchanged', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    await openTradesTab(tester);
    await tap(tester, find.byKey(const ValueKey('trade-draft')));
    await tester.enterText(find.byKey(const ValueKey('draft-symbol')), 'vfv.to');
    await tester.enterText(find.byKey(const ValueKey('draft-qty')), '1,234.50');
    await tester.enterText(find.byKey(const ValueKey('draft-price')), '2,345.75');
    await tap(tester, find.byKey(const ValueKey('form-save')));

    final draft = core.tradeCalls.last.$2! as NewTrade;
    expect(draft.quantity, '1,234.50');
    expect(draft.requestedPrice, '2,345.75');
  });

  testWidgets('French grouped decimal text reaches the core unchanged', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, language: 'fr');
    await openTradesTab(tester, french: true);
    await tap(tester, find.byKey(const ValueKey('trade-draft')));
    await tester.enterText(find.byKey(const ValueKey('draft-symbol')), 'vfv.to');
    await tester.enterText(find.byKey(const ValueKey('draft-qty')), '1 234,50');
    await tester.enterText(find.byKey(const ValueKey('draft-price')), '2 345,75');
    await tap(tester, find.byKey(const ValueKey('form-save')));

    final draft = core.tradeCalls.last.$2! as NewTrade;
    expect(draft.quantity, '1 234,50');
    expect(draft.requestedPrice, '2 345,75');
  });

  testWidgets('offline, a trade says why and nothing moves', (tester) async {
    final core = FakeCore()..onlineFailure = const Failure(kind: FailureKind.offline, code: '');
    await pumpApp(tester, core: core);
    await openTradesTab(tester);
    await tapKey(tester, 'trade-o1');
    await tapKey(tester, 'trade-approve');
    expect(find.text(InvestTrades.offline.en), findsOneWidget);
    expect(core.orders.firstWhere((o) => o.id == 'o1').stage, 'waiting');
  });

  testWidgets('the watchlist, a contribution paused, and what if prices fell (French)', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, language: 'fr');
    await openTradesTab(tester, french: true);

    await tapKey(tester, 'watch-add');
    await tester.enterText(find.byKey(const ValueKey('watch-symbol')), 'zag.to');
    await tap(tester, find.byKey(const ValueKey('form-save')));
    expect(core.watched.map((w) => w.symbol), contains('ZAG.TO'));

    final pause = find.descendant(
      of: find.byKey(const ValueKey('recurring-rc1')),
      matching: find.byType(Switch),
    );
    await tap(tester, pause);
    expect(core.contributions.single.enabled, isFalse);

    await tapKey(tester, 'whatif--20');
    expect(core.tradeCalls.last, ('stress', '-20'));
    expect(find.byKey(const ValueKey('whatif-result')), findsOneWidget);
    expect(find.textContaining('-17,8'), findsOneWidget);
    await tapKey(tester, 'whatif-keep');
    await tester.enterText(find.byKey(const ValueKey('scenario-name')), 'Une mauvaise année');
    await tap(tester, find.byKey(const ValueKey('scenario-save')));
    expect(core.kept.single.name, 'Une mauvaise année');
    expect(find.text('Une mauvaise année'), findsOneWidget);
  });

  testWidgets('a refused row write is shown and dismissed', (tester) async {
    final core = FakeCore()
      ..rowWrites.add(
        const RejectedRowWrite(
          seq: 7,
          table: 'invest_watchlist',
          rowId: 'row-1',
          error: 'duplicate',
        ),
      );
    await pumpApp(tester, core: core);
    await openTradesTab(tester);

    final banner = find.byKey(const ValueKey('rejected-row-writes'));
    await tester.scrollUntilVisible(banner, 200, scrollable: find.byType(Scrollable).last);
    expect(banner, findsOneWidget);
    expect(find.textContaining('watchlist change'), findsOneWidget);
    await tapKey(tester, 'dismiss-row-7');
    expect(core.dismissedRowWrites, [7]);
    expect(find.byKey(const ValueKey('rejected-row-writes')), findsNothing);
  });

  testWidgets('a year with no realized sales says so instead of sharing a header-only file', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, language: 'fr');
    await openTradesTab(tester, french: true);
    await tapKey(tester, 'gains-share');
    expect(find.text(InvestTrades.gainsNone.fr), findsOneWidget);
  });

  testWidgets('the export zone defaults to the device and the choice reaches the core', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, language: 'fr');
    await openTradesTab(tester, french: true);
    final zoneButton = find.byKey(const ValueKey('gains-zone'));
    await tester.scrollUntilVisible(zoneButton, 200, scrollable: find.byType(Scrollable).last);
    expect(find.text(InvestTrades.gainsZoneDevice.fr), findsOneWidget);
    await tapKey(tester, 'gains-share');
    expect(core.realizedZone, '');

    await tapKey(tester, 'gains-zone');
    await tester.pumpAndSettle();
    expect(find.text(InvestTrades.gainsZoneTitle.fr), findsOneWidget);
    expect(find.text(InvestTrades.gainsZoneBody.fr), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('gains-zone-field')), 'America/Winnipeg');
    await tapKey(tester, 'gains-zone-use');
    await tester.pumpAndSettle();
    expect(find.textContaining('America/Winnipeg'), findsOneWidget);
    await tapKey(tester, 'gains-share');
    expect(core.realizedZone, 'America/Winnipeg');

    await tapKey(tester, 'gains-zone');
    await tester.pumpAndSettle();
    await tapKey(tester, 'gains-zone-device');
    await tester.pumpAndSettle();
    expect(find.text(InvestTrades.gainsZoneDevice.fr), findsOneWidget);
    await tapKey(tester, 'gains-share');
    expect(core.realizedZone, '');
  });

  testWidgets('an unrecognized export zone says so in French instead of sharing', (tester) async {
    final core = FakeCore()..realizedFailsInvalid = true;
    await pumpApp(tester, core: core, language: 'fr');
    await openTradesTab(tester, french: true);
    final zoneButton = find.byKey(const ValueKey('gains-zone'));
    await tester.scrollUntilVisible(zoneButton, 200, scrollable: find.byType(Scrollable).last);
    await tapKey(tester, 'gains-zone');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('gains-zone-field')), 'Mars/Olympus');
    await tapKey(tester, 'gains-zone-use');
    await tester.pumpAndSettle();
    await tapKey(tester, 'gains-share');
    await tester.pumpAndSettle();
    expect(find.text(InvestTrades.gainsZoneInvalid.fr), findsOneWidget);
  });

  testWidgets('the gains copy says the device time zone chooses the export year', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, language: 'fr');
    await openTradesTab(tester, french: true);
    final share = find.byKey(const ValueKey('gains-share'));
    await tester.scrollUntilVisible(share, 200, scrollable: find.byType(Scrollable).last);
    expect(find.text(InvestTrades.gainsHint.fr), findsOneWidget);
    expect(InvestTrades.gainsHint.fr, contains('fuseau horaire actuel'));
  });

  test('every trades string has French', () {
    for (final m in [
      InvestTrades.title,
      InvestTrades.sleepOnIt,
      InvestTrades.oopStart,
      InvestTrades.whatIf,
      InvestTrades.gainsExport,
      InvestTrades.gainsHint,
      InvestTrades.rowRefused,
      InvestTrades.rowRefusedDismiss,
    ]) {
      expect(m.fr, isNotEmpty);
      expect(m.fr, isNot(m.en));
    }
    expect(S.portfolioTab.en, isNot(contains('book')));
  });
}
