// A run target for seeing the four places on a device or emulator
// (ADR-0007; docs/specs/wellness-four-places.md, "Done means"): the real
// app over the tests' in-memory fake core, with a community name, two
// rooms' posts, memories waiting and a hard-day card, so every place has
// something in it. No server, no sign-in, nothing sent.
//
//   flutter run -t integration_test/four_places_preview.dart -d <device>
//   flutter run -t integration_test/four_places_preview.dart -d <device> \
//     --dart-define=LANG=fr --dart-define=DARK=true

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_wellness/main.dart';
import 'package:dutiva_wellness/settings.dart';
import 'package:dutiva_wellness/vault.dart';
import 'package:material_ui/material_ui.dart';

import '../test/fake_core.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const lang = String.fromEnvironment('LANG', defaultValue: 'en');
  const dark = bool.fromEnvironment('DARK');
  final core = FakeCore()
    ..me = const CommunityMe(
      handle: 'quiet river',
      handleStatus: 'active',
      tier: 'established',
      suspended: false,
      joined: [],
    )
    ..guideLines.addAll([
      FakeCore.line('g1', 's6', 'letter', 'Dear me, this passes.'),
      FakeCore.line('g2', 's6', 'move', 'A blanket and soup.'),
    ])
    ..posts.addAll([
      FakeCore.postOf(
        'c0',
        'Took the long way home and noticed the leaves. Small, but it helped.',
        createdAt: '2026-11-17T08:00:00Z',
      ),
      FakeCore.postOf(
        'c1',
        'Tea on the porch before anyone else was up.',
        mine: true,
        createdAt: '2026-11-17T07:00:00Z',
      ),
      FakeCore.postOf(
        'c2',
        'First week back at work. Tired, and a bit proud.',
        createdAt: '2026-11-16T18:00:00Z',
      ),
    ]);
  final prefs = Prefs(
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    language: lang,
    write: (_, _) async {},
  );
  final vault = Vault(core);
  await vault.load();
  runApp(WellnessApp(boot: Future.value(vault), prefs: prefs));
}
