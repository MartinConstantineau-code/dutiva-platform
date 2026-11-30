// Invest on a computer (the desktop audit, 2026-11-30, rolled out from
// HR): each place has an address and a title; the rail names its places
// beside their icons on a wide window and keeps Tally's badge; Ctrl+K
// finds a place; the lock says what a computer will ask; a phone keeps
// its bar.

import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_invest/book.dart';
import 'package:dutiva_invest/main.dart';
import 'package:dutiva_invest/settings.dart';
import 'package:dutiva_invest/strings.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_core.dart';

const wide = Size(1440, 900);
const phone = Size(400, 860);

Future<Places> pump(WidgetTester tester, {Size size = wide}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final book = Book(FakeCore());
  await book.load();
  final places = Places();
  await tester.pumpWidget(
    InvestApp(
      boot: Future.value(book),
      prefs: Prefs(language: 'en', write: (_, _) async {}),
      places: places,
    ),
  );
  await tester.pumpAndSettle();
  return places;
}

void main() {
  testWidgets('each place has an address and a title', (tester) async {
    final places = await pump(tester);
    expect(places.uri.path, '/');
    expect(places.title, '${S.todayTab.en} · ${S.appName.en}');
    await tester.tap(find.text(S.portfolioTab.en).last);
    await tester.pumpAndSettle();
    expect(places.uri.path, '/portfolio');
    expect(places.title, startsWith(S.portfolioTab.en));
    // The browser's Back (or a link) goes to an address.
    places.go(Uri(path: '/tally'));
    await tester.pumpAndSettle();
    expect(places.uri.path, '/tally');
  });

  testWidgets('a wide window names the places beside their icons', (tester) async {
    await pump(tester);
    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.extended, isTrue);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('Ctrl+K finds a place', (tester) async {
    final places = await pump(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quick-find-field')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('quick-find-field')), 'check');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(places.uri.path, '/checkups');
  });

  testWidgets('on a computer the lock names its sign-in and asks first', (tester) async {
    tester.view.physicalSize = wide;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final prefs = Prefs(language: 'en', write: (_, _) async {});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LockSwitch(prefs: prefs, supported: () async => true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(LockText.switchComputer.en), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lock-switch')));
    await tester.pumpAndSettle();
    expect(find.text(LockText.beforeTitle.en), findsOneWidget);
    await tester.tap(find.text(LockText.beforeNot.en));
    await tester.pumpAndSettle();
    expect(prefs.lock, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a phone keeps its bar', (tester) async {
    await pump(tester, size: phone);
    expect(find.byType(NavigationRail), findsNothing);
    expect(onComputer, isFalse);
  });
}
