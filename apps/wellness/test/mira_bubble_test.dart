// Mira as an Android bubble, over a fake port: the menu offers it only
// where the device has bubbles, says what stops it, and the bubble's
// window draws her conversation alone.

import 'package:dutiva_wellness/mira_bubble.dart';
import 'package:dutiva_wellness/strings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart';

class FakeBubble implements BubblePort {
  FakeBubble({this.device = BubbleState.ready, this.answer = FloatResult.floating});

  BubbleState device;
  FloatResult answer;
  final floats = <Map<String, Object?>>[];
  var settingsOpened = 0;
  final _inBubble = ValueNotifier(false);

  set bubble(bool v) => _inBubble.value = v;

  @override
  ValueListenable<bool> get inBubble => _inBubble;

  @override
  bool get wantsAvatar => false;

  @override
  Future<BubbleState> state() async => device;

  @override
  Future<FloatResult> float({
    required String name,
    required String you,
    required String line,
    required String channel,
    Uint8List? avatar,
  }) async {
    floats.add({'name': name, 'you': you, 'line': line, 'channel': channel});
    return answer;
  }

  @override
  Future<void> close() async {}

  @override
  Future<void> openSettings() async => settingsOpened++;
}

Finder floatItem() => find.byKey(const ValueKey('mira-float'));

void main() {
  testWidgets('Mira floats from her menu, in the member’s words', (tester) async {
    final bubble = FakeBubble();
    await pumpApp(tester, bubble: bubble);
    await openMiraTab(tester);
    await openMiraMenu(tester);
    await tester.tap(floatItem());
    await tester.pumpAndSettle();
    expect(bubble.floats, [
      {
        'name': WellnessCommon.mira.en,
        'you': WellnessMira.bubbleYou.en,
        'line': WellnessMira.presence.en,
        'channel': WellnessMira.bubbleChannel.en,
      },
    ]);
  });

  testWidgets('in French, and as a button on a wide window', (tester) async {
    final bubble = FakeBubble();
    await pumpApp(tester, bubble: bubble, size: laptop, language: 'fr');
    await openMiraTab(tester, french: true);
    await tester.tap(floatItem());
    await tester.pumpAndSettle();
    expect(bubble.floats.single['you'], WellnessMira.bubbleYou.fr);
    expect(bubble.floats.single['line'], WellnessMira.presence.fr);
  });

  testWidgets('bubbles off: it says so and opens the settings', (tester) async {
    final bubble = FakeBubble(device: BubbleState.off);
    await pumpApp(tester, bubble: bubble);
    await openMiraTab(tester);
    await openMiraMenu(tester);
    await tester.tap(floatItem());
    await tester.pumpAndSettle();
    expect(bubble.floats, isEmpty);
    expect(find.text(WellnessMira.bubblesOff.en), findsOneWidget);
    await tester.tap(find.text(WellnessMira.bubbleSettings.en));
    await tester.pumpAndSettle();
    expect(bubble.settingsOpened, 1);
  });

  testWidgets('notifications not yet allowed: it says what to do', (tester) async {
    final bubble = FakeBubble(answer: FloatResult.permission);
    await pumpApp(tester, bubble: bubble);
    await openMiraTab(tester);
    await openMiraMenu(tester);
    await tester.tap(floatItem());
    await tester.pumpAndSettle();
    expect(find.text(WellnessMira.bubbleAllow.en), findsOneWidget);
  });

  testWidgets('no bubbles on this device: no menu item', (tester) async {
    await pumpApp(tester, bubble: FakeBubble(device: BubbleState.unsupported));
    await openMiraTab(tester);
    await openMiraMenu(tester);
    expect(floatItem(), findsNothing);
  });

  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('the bubble’s window is her conversation alone (${theme.name})', (tester) async {
      final bubble = FakeBubble();
      await pumpApp(tester, bubble: bubble, theme: theme, size: const Size(360, 640));
      bubble.bubble = true;
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mira-bubble')), findsOneWidget);
      expect(find.byKey(const ValueKey('mira-composer')), findsOneWidget);
      // No places: the app's bar isn't drawn in the bubble.
      expect(find.text(S.placeTalk.en), findsNothing);
      // And no way to float the bubble from inside it.
      await openMiraMenu(tester);
      expect(floatItem(), findsNothing);
      bubble.bubble = false;
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mira-bubble')), findsNothing);
    });
  }

  // Android's app bubbles float the whole app in a small window (from the
  // launcher icon): every place has to hold at that size, in both themes.
  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('the whole app holds at an app bubble’s size (${theme.name})', (tester) async {
      await pumpApp(tester, theme: theme, size: const Size(320, 480));
      for (final place in [S.placeStory, S.placeMira, S.placeTalk, S.placeCircles, S.placeHome]) {
        await goTo(tester, place);
        expect(tester.takeException(), isNull, reason: place.en);
      }
    });
  }
}
