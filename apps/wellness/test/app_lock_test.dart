// The app lock over the whole app: whatever is pushed over it is covered
// too, the app under it is kept as it was, and a device that can no
// longer unlock has a way out (signing out, asked first).

import 'package:dutiva_wellness/home_shell.dart';
import 'package:dutiva_wellness/main.dart';
import 'package:dutiva_wellness/settings.dart';
import 'package:dutiva_wellness/strings.dart';
import 'package:dutiva_wellness/vault.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';

DateTime morning() => DateTime(2026, 11, 10, 9);

/// The whole app with the lock on; the device answers from [answers].
Future<(Vault, Prefs, List<String>)> pumpLocked(
  WidgetTester tester, {
  required List<bool> answers,
  Size size = const Size(400, 932),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final written = <String>[];
  final prefs = Prefs(
    themeMode: ThemeMode.light,
    language: 'en',
    lock: true,
    write: (key, value) async => written.add('$key=$value'),
  );
  final vault = Vault(FakeCore(), now: morning);
  await vault.load();
  await tester.pumpWidget(
    WellnessApp(
      boot: Future.value(vault),
      prefs: prefs,
      now: morning,
      unlock: (_) async => answers.removeAt(0),
    ),
  );
  await tester.pumpAndSettle();
  return (vault, prefs, written);
}

/// The app goes to the background and comes back.
Future<void> awayAndBack(WidgetTester tester) async {
  final binding = tester.binding;
  binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  await tester.pump();
  binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}

void main() {
  for (final size in const [Size(400, 932), Size(1280, 800)]) {
    testWidgets('a dialog over the app is covered too, and the app is kept as it was '
        '(${size.width.toInt()} wide)', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpLocked(tester, answers: [true, false, true], size: size);
      expect(find.byKey(const ValueKey('app-locked')), findsNothing);

      // Somewhere other than Home, with a dialog on the root navigator.
      await tester.tap(find.text(S.placeStory.en).last);
      await tester.pumpAndSettle();
      final shell = tester.state(find.byType(HomeShell));
      final shelf = find.byKey(const ValueKey('shelf-memories'));
      expect(shelf, findsOneWidget);
      showDialog<void>(
        context: tester.element(shelf),
        useRootNavigator: true,
        builder: (_) => const AlertDialog(content: Text('Over everything')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Over everything').hitTestable(), findsOneWidget);

      // Away and back: the device says no, so it stays locked over all of it.
      await awayAndBack(tester);
      expect(find.byKey(const ValueKey('app-locked')), findsOneWidget);
      expect(find.text('Over everything').hitTestable(), findsNothing);
      expect(shelf.hitTestable(), findsNothing);
      // Nothing under the lock reaches a screen reader.
      expect(find.semantics.byLabel('Over everything'), findsNothing);

      // Unlocked: the dialog and the place are as they were, never rebuilt.
      await tester.tap(find.byKey(const ValueKey('app-lock-unlock')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('app-locked')), findsNothing);
      expect(find.text('Over everything').hitTestable(), findsOneWidget);
      expect(identical(tester.state(find.byType(HomeShell)), shell), isTrue);
      expect(find.semantics.byLabel('Over everything'), findsOne);
      semantics.dispose();
    });
  }

  testWidgets('a device that can no longer unlock: sign out, asked first', (tester) async {
    final (vault, prefs, written) = await pumpLocked(tester, answers: [false]);
    expect(find.byKey(const ValueKey('app-locked')), findsOneWidget);

    // Asked first; "Cancel" keeps everything.
    await tester.tap(find.byKey(const ValueKey('app-lock-sign-out')));
    await tester.pumpAndSettle();
    expect(find.text(S.signOutBody.en), findsOneWidget);
    await tester.tap(find.text(WellnessCommon.cancel.en));
    await tester.pumpAndSettle();
    expect(vault.signedIn, isTrue);
    expect(find.byKey(const ValueKey('app-locked')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('app-lock-sign-out')));
    await tester.pumpAndSettle();
    // The dialog's own button, last on screen (the title says it too).
    await tester.tap(find.text(WellnessCommon.signOut.en).last);
    await tester.pumpAndSettle();
    expect(vault.signedIn, isFalse);
    expect(prefs.lock, isFalse);
    expect(written, contains('$lockKey=null'));
    expect(find.byKey(const ValueKey('app-locked')), findsNothing);
    expect(find.text(WellnessCommon.signInTitle.en), findsOneWidget);
  });

  testWidgets('the lock in French, dark', (tester) async {
    tester.view.physicalSize = const Size(400, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prefs = Prefs(
      themeMode: ThemeMode.dark,
      language: 'fr',
      lock: true,
      write: (_, _) async {},
    );
    final vault = Vault(FakeCore(), now: morning);
    await vault.load();
    await tester.pumpWidget(
      WellnessApp(
        boot: Future.value(vault),
        prefs: prefs,
        now: morning,
        unlock: (_) async => false,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(S.locked.fr), findsOneWidget);
    expect(find.text(S.unlock.fr), findsOneWidget);
    expect(find.text(WellnessCommon.signOut.fr), findsOneWidget);
  });

  testWidgets('the keyboard reaches the lock: Enter unlocks', (tester) async {
    await pumpLocked(tester, answers: [false, true]);
    expect(find.byKey(const ValueKey('app-locked')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-locked')), findsNothing);
  });
}
