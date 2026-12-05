// On a device or emulator: the held crisis turn in the real encrypted
// vault (ADR-0005, decision 3). No server, no sign-in — the hold is
// local by design, so the whole point is provable offline.
//
// Two launches, a real process boundary between them: the first holds
// the turn, the second — after a force-stop — reads it back. Drive it:
//
//   flutter run -t integration_test/crisis_hold_test.dart -d <device>
//   adb shell am force-stop ca.dutiva.wellness
//   flutter run -t integration_test/crisis_hold_test.dart -d <device>
//
// (or `flutter test integration_test/crisis_hold_test.dart -d <device>`
// where install space permits — it builds and runs both launches
// itself).
//
// The flag file under the app dir, not SharedPreferences, marks the
// second launch: a force-stop keeps the file.

import 'dart:io';

import 'package:dutiva_bridge/wellness.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

Future<WellnessCore> openVault(String dbPath, Uint8List key) => WellnessCore.openWellness(
  dbPath: dbPath,
  key: key,
  supabaseUrl: 'http://10.0.2.2:9', // nothing answers: the emulator's "offline"
  anonKey: 'none',
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a held crisis turn survives a force-stop and reopen', (tester) async {
    await RustLibWellness.init();
    final dir = await getApplicationSupportDirectory();
    final dbPath = '${dir.path}${Platform.pathSeparator}crisis_it.db';
    final flag = File('${dir.path}${Platform.pathSeparator}crisis_it.flag');
    // One fixed key: a real force-stop loses memory, so the second launch
    // reopens the same encrypted file with the same key.
    final key = Uint8List.fromList(List.generate(32, (i) => (i * 7 + 13) % 256));

    if (!flag.existsSync()) {
      // First launch: the crisis turn is held before any send is tried.
      final first = await openVault(dbPath, key);
      await first.miraHoldUnsent(
        threadId: 't1',
        message: 'I want to kill myself',
        lang: 'en',
        photos: [
          Uint8List.fromList([1, 2, 3]),
        ],
        signal: const CrisisSignal(selfHarm: true, others: false),
      );
      final sealed = await first.miraUnsent(threadId: 't1');
      expect(sealed?.text, 'I want to kill myself');
      expect(File(dbPath).existsSync(), isTrue, reason: 'the hold lives in the encrypted file');
      flag.writeAsStringSync('held', flush: true);
      debugPrint('CRISIS-IT: held — force-stop, then reopen');
      return;
    }

    // Second launch, after the force-stop: a fresh process and a fresh
    // connection to the same encrypted file. The words, the flags and the
    // photo come back with no network at all.
    final second = await openVault(dbPath, key);
    final held = await second.miraUnsent(threadId: 't1');
    expect(held?.text, 'I want to kill myself');
    expect(held?.lang, 'en');
    expect(held?.photos.length, 1);
    expect(held?.selfHarm, isTrue);
    expect(held?.stale, isFalse);

    // The retry with no network keeps the hold (it goes when the
    // network returns); a stale hold waits on the member either way.
    try {
      await second.miraRetryUnsent(threadId: 't1', force: false).drain<void>();
    } on Object {
      // unreachable: expected — the hold must stay
    }
    expect((await second.miraUnsent(threadId: 't1'))?.text, 'I want to kill myself');

    await second.miraClearUnsent(threadId: 't1');
    expect(await second.miraUnsent(threadId: 't1'), isNull);
    flag.deleteSync();
    debugPrint('CRISIS-IT: PASS');
  });
}
