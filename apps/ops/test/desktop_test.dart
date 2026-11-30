// Ops on a computer (the desktop audit, 2026-11-30, rolled out from HR):
// each place has an address and a title, and the browser's Back or a link
// reaches it; the rail names its places beside their icons on a wide
// window; Ctrl+K finds a place.

import 'package:dutiva_design/places.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show pumpApp;

const wide = Size(1440, 900);

/// The app's one [Places], from its router.
Places placesOf(WidgetTester tester) =>
    (Router.of(tester.element(find.byType(Navigator).first)).routerDelegate as PlacesDelegate)
        .places;

void main() {
  testWidgets('each place has an address and a title', (tester) async {
    await pumpApp(tester, size: wide);
    final places = placesOf(tester);
    expect(places.uri.path, '/');
    expect(places.title, contains(' · '));
    places.go(Uri(path: '/relationships'));
    await tester.pumpAndSettle();
    expect(places.uri.path, '/relationships');
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 1);
    // An address the app does not know leaves the person where they are.
    places.go(Uri(path: '/nowhere/at-all'));
    await tester.pumpAndSettle();
    expect(places.uri.path, '/relationships');
  });

  testWidgets('a wide window names the places beside their icons', (tester) async {
    await pumpApp(tester, size: wide);
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).extended, isTrue);
  });

  testWidgets('Ctrl+K finds a place', (tester) async {
    await pumpApp(tester, size: wide);
    final places = placesOf(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quick-find-field')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quick-find-1')));
    await tester.pumpAndSettle();
    expect(places.uri.path, '/relationships');
  });
}
