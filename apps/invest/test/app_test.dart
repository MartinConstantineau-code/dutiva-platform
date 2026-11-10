import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_invest/book.dart';
import 'package:dutiva_invest/ledger_screen.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_invest/main.dart';
import 'package:dutiva_invest/settings.dart';
import 'package:dutiva_invest/strings.dart';
import 'package:flutter/material.dart';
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
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final written = <String, String?>{};
  final prefs = Prefs(themeMode: theme, language: language, write: (k, v) async => written[k] = v);
  final book = Book(core ?? FakeCore(), preview: preview);
  await book.load();
  await tester.pumpWidget(InvestApp(boot: Future.value(book), prefs: prefs));
  await tester.pumpAndSettle();
  return (book, prefs, written);
}

Future<void> openTfsa(WidgetTester tester) async {
  await tester.tap(find.text('TFSA'));
  await tester.pumpAndSettle();
}

void main() {
  group('preview book', () {
    testWidgets('says so, never syncs, and has no sign-out', (tester) async {
      final core = FakeCore()..email = null;
      await pumpApp(tester, core: core, preview: true, language: 'fr');
      expect(find.text(S.previewBanner.fr), findsOneWidget);
      expect(find.text(S.totalCash.fr), findsOneWidget);
      expect(find.byTooltip(S.syncNow.fr), findsNothing);
      expect(core.syncs, 0);
      // The account page on a phone has its own app bar; no sync there either.
      await openTfsa(tester);
      expect(find.byTooltip(S.syncNow.fr), findsNothing);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(S.settings.fr));
      await tester.pumpAndSettle();
      expect(find.text(S.signOut.fr), findsNothing);
    });
  });

  group('account list', () {
    testWidgets('totals cash per currency, in English', (tester) async {
      await pumpApp(tester);
      expect(find.text(S.totalCash.en), findsOneWidget);
      // Never a bare dollar sign: CAD reads CA$.
      expect(find.text(r'CA$1,250.00'), findsOneWidget);
      expect(find.text(r'2 accounts · CA$1,300.00 after 1 pending'), findsOneWidget);
    });

    testWidgets('the standing disclaimer shows on the ledger and at sign-in', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await tester.scrollUntilVisible(find.text(S.disclaimer.en), 200);
      expect(find.text(S.disclaimer.en), findsOneWidget);

      core.email = null;
      await pumpApp(tester, core: core, language: 'fr');
      expect(find.text(S.signInTitle.fr), findsWidgets);
      expect(find.text(S.disclaimer.fr), findsOneWidget);
    });

    testWidgets('and in French, dark', (tester) async {
      await pumpApp(tester, theme: ThemeMode.dark, language: 'fr');
      final context = tester.element(find.byType(LedgerScreen));
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(find.text(S.totalCash.fr), findsOneWidget);
      // French amounts use a narrow no-break space; build them the same way.
      String fr(String a) => formatMoney(a, 'CAD', french: true);
      expect(find.text(fr('1250.00')), findsOneWidget);
      expect(find.text('2 comptes · ${fr('1300.00')} après 1 en attente'), findsOneWidget);
    });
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
      await openTfsa(tester);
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
      await openTfsa(tester);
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
      // The first account is selected; picking TFSA shows its ledger
      // without leaving the list.
      expect(find.text('RRSP'), findsOneWidget);
      await openTfsa(tester);
      expect(find.text('RRSP'), findsOneWidget);
      expect(find.text('November 2026'), findsOneWidget);
    });
  });

  group('settings', () {
    testWidgets('switch the language and theme, and remember them', (tester) async {
      final (_, prefs, written) = await pumpApp(tester, theme: ThemeMode.system, language: null);
      await tester.tap(find.byTooltip(S.settings.en));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.french.en));
      await tester.pumpAndSettle();
      expect(prefs.language, 'fr');
      expect(written[languageKey], 'fr');
      // The open sheet and the screen behind it are now French.
      expect(find.text(S.settings.fr), findsWidgets);
      expect(find.text(S.totalCash.fr), findsOneWidget);

      await tester.tap(find.text(S.dark.fr));
      await tester.pumpAndSettle();
      expect(written[themeKey], 'dark');
      final context = tester.element(find.byType(LedgerScreen));
      expect(Theme.of(context).brightness, Brightness.dark);

      await tester.tap(find.text(S.followSystem.fr).first);
      await tester.pumpAndSettle();
      expect(written[themeKey], isNull);
    });

    testWidgets('sign-out lives in settings and confirms first', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await tester.tap(find.byTooltip(S.settings.en));
      await tester.pumpAndSettle();
      expect(find.text('Signed in as m@example.ca'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, S.signOut.en));
      await tester.pumpAndSettle();
      expect(find.text(S.signOutPendingOne.en), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, S.signOut.en));
      await tester.pumpAndSettle();
      expect(core.email, isNull);
      expect(find.text(S.sendCode.en), findsOneWidget);
    });

    test('stored values that are not understood fall back to the system', () {
      final p = Prefs.fromStored(theme: 'sepia', language: 'de', write: (_, _) async {});
      expect((p.themeMode, p.language, p.locale), (ThemeMode.system, null, null));
      final q = Prefs.fromStored(theme: 'dark', language: 'fr', write: (_, _) async {});
      expect((q.themeMode, q.locale?.languageCode), (ThemeMode.dark, 'fr'));
    });
  });
}
