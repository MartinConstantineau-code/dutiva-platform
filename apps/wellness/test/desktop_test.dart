// Wellness on a computer (the desktop audit, 2026-11-30, rolled out from
// HR): each place has an address and a title, Mira's conversation and You
// too; the rail names its places beside their icons on a wide window;
// Ctrl+K finds a place; the wheel over the column's margins scrolls it;
// Mira's lists read as lists; the lock says what a computer will ask.

import 'package:dutiva_design/places.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_wellness/main.dart';
import 'package:dutiva_wellness/settings.dart';
import 'package:dutiva_wellness/strings.dart';
import 'package:dutiva_wellness/vault.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_core.dart';

const wide = Size(1440, 900);

DateTime morning() => DateTime(2026, 11, 10, 9);

Future<(Places, Vault)> pump(WidgetTester tester, {Size size = wide}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final vault = Vault(FakeCore(), now: morning);
  await vault.load();
  final places = Places();
  await tester.pumpWidget(
    WellnessApp(
      boot: Future.value(vault),
      prefs: Prefs(language: 'en', write: (_, _) async {}),
      now: morning,
      places: places,
    ),
  );
  await tester.pumpAndSettle();
  return (places, vault);
}

void main() {
  testWidgets('each place has an address and a title, You too', (tester) async {
    final (places, _) = await pump(tester);
    expect(places.uri.path, '/');
    expect(places.title, '${S.placeHome.en} · ${WellnessCommon.appName.en}');
    await tester.tap(find.text(S.placeStory.en).last);
    await tester.pumpAndSettle();
    expect(places.uri.path, '/journey');
    places.go(Uri(path: '/you'));
    await tester.pumpAndSettle();
    expect(places.uri.path, '/you');
    expect(places.title, startsWith(WellnessCommon.you.en));
  });

  testWidgets('Mira\'s conversation has its own address', (tester) async {
    final (places, vault) = await pump(tester);
    places.go(Uri(path: '/mira/talk'));
    await tester.pumpAndSettle();
    expect(places.uri.path, '/mira/talk');
    // Opened from anywhere, she is at the same address.
    await tester.tap(find.text(S.placeHome.en).last);
    await tester.pumpAndSettle();
    vault.mira.open();
    await tester.pumpAndSettle();
    expect(places.uri.path, '/mira/talk');
  });

  testWidgets('a wide window names the places beside their icons', (tester) async {
    await pump(tester);
    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.extended, isTrue);
  });

  testWidgets('Ctrl+K finds a place', (tester) async {
    final (places, _) = await pump(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('quick-find-field')), 'circ');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(places.uri.path, '/circles');
  });

  testWidgets('the wheel over the margins scrolls the page', (tester) async {
    await pump(tester, size: const Size(1440, 600));
    final list = find.byType(Scrollable).first;
    final before = tester.state<ScrollableState>(list).position.pixels;
    // Far right of the window, outside the reading column.
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(const Offset(1420, 400)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 200)));
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(list).position.pixels, greaterThan(before));
  });

  testWidgets('on a computer the lock names its sign-in and asks first', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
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
}
