// Headlines (phase 7): Today's card about what the holder owns, hidden on
// an anxious day and in drop mode; a holding's list from its check-up,
// price stories folded; muting a source and taking it back; Your plan's
// muted sources and the paywall choice. Phone and laptop, English and
// French, light and dark. The list's rules are the core's (news.rs).

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_invest/headlines.dart' show NewsList;
import 'package:dutiva_invest/plan_screen.dart';
import 'package:dutiva_invest/strings.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show laptop, openYou, pumpApp;
import 'checkups_test.dart' show openCheckupDetail, openCheckups, tapKey;
import 'fake_core.dart';

Future<void> showOnToday(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
}

final card = find.byKey(const ValueKey('headlines'));

/// Opens the headlines section: collapsed by default, the stories wait
/// behind the one header line until the holder asks.
Future<void> openHeadlines(WidgetTester tester) async {
  if (find.descendant(of: card, matching: find.byType(NewsList)).evaluate().isNotEmpty) {
    return;
  }
  final toggle = find.byKey(const ValueKey('headlines-toggle'));
  await showOnToday(tester, toggle);
  await tester.tap(toggle);
  await tester.pumpAndSettle();
}

/// The last write the list made (each one is followed by a read again).
(String, Object?) lastWrite(FakeCore core) => core.newsCalls.lastWhere((c) => c.$1 != 'news');

void main() {
  testWidgets('Today ends with the headlines about what the holder owns', (tester) async {
    await pumpApp(tester);
    await showOnToday(tester, card);
    await openHeadlines(tester);
    expect(find.descendant(of: card, matching: find.text(InvestNews.headlines.en)), findsOne);
    expect(find.text('Shopify launches a new checkout for small merchants'), findsOneWidget);
    // The kind reads as a plain label; the third-party note sits on top.
    expect(find.descendant(of: card, matching: find.text(InvestCommon.newsKindEvent.en)), findsOne);
    expect(find.text(InvestCommon.newsThirdParty.en), findsOneWidget);
    // A subscription-only story waits behind its own line.
    expect(find.text('Shopify shares jump 6% to a record high'), findsNothing);
    expect(find.byKey(const ValueKey('news-show-paywalled')), findsOneWidget);
    // The old "coming next" line is gone.
    expect(find.textContaining('come to this app next'), findsNothing);
  });

  testWidgets('an anxious day hides Today\'s headlines, and so does drop mode', (tester) async {
    final core = FakeCore();
    final (book, _, _) = await pumpApp(tester, core: core);
    await book.setMoneyFeeling('anxious');
    await book.sync();
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    // Showing amounts anyway brings back the amounts, not the headlines.
    await book.showAmountsToday();
    await tester.pumpAndSettle();
    expect(card, findsNothing);

    final drop = FakeCore()..charterState = 'stress';
    await pumpApp(tester, core: drop);
    expect(card, findsNothing);
  });

  testWidgets('muting a source hides it, and Undo brings it back (French, dark)', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
    await showOnToday(tester, card);
    await openHeadlines(tester);
    expect(find.descendant(of: card, matching: find.text(InvestNews.headlines.fr)), findsOne);
    await tester.ensureVisible(find.byKey(const ValueKey('headline-menu-n1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('headline-menu-n1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(InvestCommon.newsMute.fr.replaceAll('{source}', 'CBC')));
    await tester.pumpAndSettle();
    expect(lastWrite(core), ('mute', 'CBC'));
    expect(find.text('Shopify launches a new checkout for small merchants'), findsNothing);
    expect(find.text(InvestCommon.newsHidNote.fr.replaceAll('{source}', 'CBC')), findsOneWidget);
    expect(find.byKey(const ValueKey('news-muted')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('news-undo-mute')));
    await tester.pumpAndSettle();
    expect(lastWrite(core), ('unmute', 'CBC'));
    expect(find.text('Shopify launches a new checkout for small merchants'), findsOneWidget);
  });

  testWidgets('a failed mute says so and changes nothing', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    await showOnToday(tester, card);
    await openHeadlines(tester);
    core.onlineFailure = const Failure(kind: FailureKind.offline, code: 'offline');
    await tester.ensureVisible(find.byKey(const ValueKey('headline-menu-n1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('headline-menu-n1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(InvestCommon.newsMute.en.replaceAll('{source}', 'CBC')));
    await tester.pumpAndSettle();
    expect(core.mutedSources, isEmpty);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Shopify launches a new checkout for small merchants'), findsOneWidget);
  });

  testWidgets('a holding\'s headlines open from its check-up, price stories folded, on a laptop', (
    tester,
  ) async {
    final core = FakeCore()..showPaywalled = true;
    await pumpApp(tester, core: core, size: laptop);
    await openCheckups(tester);
    await openCheckupDetail(tester, 't1');
    await tapKey(tester, 'news-t1');
    final list = find.byKey(const ValueKey('holding-news-SHOP.TO'));
    expect(list, findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    expect(core.newsCalls.any((c) => c == ('news', ('SHOP.TO', false))), isTrue);
    expect(
      find.descendant(of: list, matching: find.text(InvestCommon.newsPriceMoves.en)),
      findsOne,
    );
    expect(find.text('Shopify shares jump 6% to a record high'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('news-show-price')));
    await tester.pumpAndSettle();
    expect(find.text('Shopify shares jump 6% to a record high'), findsOneWidget);
    // Its own ticker is not repeated on its rows.
    expect(find.descendant(of: list, matching: find.text('SHOP.TO')), findsNothing);
  });

  testWidgets('a holding\'s headlines are a sheet on a phone', (tester) async {
    await pumpApp(tester);
    await openCheckups(tester);
    await openCheckupDetail(tester, 't1');
    await tapKey(tester, 'news-t1');
    expect(find.byKey(const ValueKey('holding-news-SHOP.TO')), findsOneWidget);
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('Your plan lists muted sources and keeps the paywall choice (French)', (
    tester,
  ) async {
    final core = FakeCore()..mutedSources.add('Globe');
    await pumpApp(tester, core: core, language: 'fr');
    await openYou(tester, french: true);
    final muted = find.byKey(const ValueKey('muted-sources'));
    await tester.scrollUntilVisible(muted, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text(InvestNews.mutes.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('muted-Globe')), findsOneWidget);
    // Taking one back.
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('muted-Globe')),
        matching: find.byTooltip('${InvestCommon.remove.fr} Globe'),
      ),
    );
    await tester.pumpAndSettle();
    expect(lastWrite(core), ('unmute', 'Globe'));
    expect(find.text(InvestNews.noMutes.fr), findsOneWidget);
    // Muting one by name.
    await tester.tap(find.byKey(const ValueKey('mute-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('mute-field')), '  Zacks ');
    await tester.tap(find.byKey(const ValueKey('mute-save')));
    await tester.pumpAndSettle();
    expect(lastWrite(core), ('mute', 'Zacks'));
    // Subscription-only sources, on this device only.
    final paywall = find.byKey(const ValueKey('show-paywalled'));
    await tester.ensureVisible(paywall);
    await tester.pumpAndSettle();
    expect(find.text(S.newsShowPaywalled.fr), findsOneWidget);
    await tester.tap(paywall);
    await tester.pumpAndSettle();
    expect(lastWrite(core), ('paywalled', true));
  });

  testWidgets('"Manage in Your plan" goes to Your plan', (tester) async {
    final core = FakeCore()..mutedSources.add('Globe');
    await pumpApp(tester, core: core);
    final manage = find.byKey(const ValueKey('news-manage'));
    await openHeadlines(tester);
    await showOnToday(tester, manage);
    await tester.tap(manage);
    await tester.pumpAndSettle();
    expect(find.byType(PlanScreen), findsOneWidget);
  });

  testWidgets('no headlines yet: the card says when they come', (tester) async {
    final core = FakeCore()..headlineRows = [];
    await pumpApp(tester, core: core, theme: ThemeMode.dark);
    await showOnToday(tester, card);
    await openHeadlines(tester);
    expect(find.text(InvestNews.noneTitle.en), findsOneWidget);
    expect(find.text(InvestNews.noneBody.en), findsOneWidget);
  });

  testWidgets('before the first read there is no card at all', (tester) async {
    final core = FakeCore()..newsReadAt = null;
    await pumpApp(tester, core: core);
    expect(card, findsNothing);
  });
}
