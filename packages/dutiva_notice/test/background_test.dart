import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_notice/background.dart';
import 'package:dutiva_notice/dutiva_notice.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workmanager/workmanager.dart';

Widget _app(Widget child) => MaterialApp(
  locale: const Locale('en', 'CA'),
  supportedLocales: const [Locale('en', 'CA'), Locale('fr', 'CA')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: Scaffold(body: ListView(children: [child])),
);

void main() {
  test('android and ios support the closed look and its quiet word', () {
    try {
      for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
        debugDefaultTargetPlatformOverride = platform;
        expect(backgroundLookSupported, isTrue);
        expect(waitingNoticeSupported, isTrue);
      }
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      expect(backgroundLookSupported, isFalse);
      expect(waitingNoticeSupported, isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('only a syncing look needs the network', () {
    expect(backgroundLookConstraints(syncs: true)?.networkType, NetworkType.connected);
    expect(backgroundLookConstraints(syncs: false), isNull);
  });

  testWidgets('the word waits for the look; without a server, it only looks', (tester) async {
    final look = BackgroundLook('library');
    await tester.pumpWidget(
      _app(
        BackgroundLookSwitches(
          app: 'library',
          assistant: const Msg('Library', 'Bibliothèque'),
          syncs: false,
          look: look,
        ),
      ),
    );
    expect(find.text(BackgroundText.lookOnly.en), findsOneWidget);
    expect(
      find.text('About once an hour, Library looks for what to suggest, on this device.'),
      findsOneWidget,
    );
    final tell = find.byKey(const ValueKey('tell-waiting'));
    expect(tester.widget<SwitchListTile>(tell).onChanged, isNull);
    look.on = true;
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    look.notifyListeners();
    await tester.pump();
    expect(tester.widget<SwitchListTile>(tell).onChanged, isNotNull);
  });
}
