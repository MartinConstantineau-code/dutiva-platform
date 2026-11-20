// The vault's own bookkeeping, below the screens: a sync asked for while
// one runs is never dropped, and signing out or erasing the account
// leaves nothing of the member's in the app's memory.

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dutiva_wellness/vault.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';

/// A core whose sync waits until the test lets it finish.
class _SlowSync extends FakeCore {
  Completer<void>? gate;

  @override
  Future<void> sync() async {
    await super.sync();
    if (gate case final g?) await g.future;
  }
}

/// Lets the vault's background work run.
Future<void> settle() async {
  for (var i = 0; i < 50; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a vault closed for another server no longer syncs or retries', () async {
    final core = FakeCore();
    final network = StreamController<List<ConnectivityResult>>();
    final vault = Vault(core, now: () => DateTime(2026, 11, 10, 9), connectivity: network.stream);
    await vault.load();
    await settle();
    final syncs = core.syncs;
    final retries = core.miraRetries;
    await vault.close();
    await vault.sync();
    network.add([ConnectivityResult.wifi]);
    await settle();
    expect(core.syncs, syncs, reason: 'nothing goes to the server left behind');
    expect(core.miraRetries, retries);
    expect(vault.closed, isTrue);
    await network.close();
  });

  test('a sync asked for while one runs runs again when it ends', () async {
    final core = _SlowSync()..gate = Completer<void>();
    final vault = Vault(core, now: () => DateTime(2026, 11, 10, 9));
    await vault.load(); // starts the first sync, held at the gate
    await settle();
    expect(core.syncs, 1);
    expect(vault.syncing, isTrue);

    // A change lands meanwhile: its sync is not lost, and two asks make
    // one more run, not two.
    unawaited(vault.sync());
    unawaited(vault.sync());
    final gate = core.gate!;
    core.gate = null;
    gate.complete();
    await settle();
    expect(core.syncs, 2);
    expect(vault.syncing, isFalse);
  });

  test('a failed sync does not loop', () async {
    final core = _SlowSync()..gate = Completer<void>();
    final vault = Vault(core, now: () => DateTime(2026, 11, 10, 9));
    await vault.load();
    await settle();
    unawaited(vault.sync());
    core.offline = true;
    final gate = core.gate!;
    core.gate = null;
    gate.complete();
    await settle();
    // The held run went once more and failed; nothing keeps retrying.
    expect(core.syncs, 2);
    expect(vault.syncFailure, isNotNull);
    expect(vault.syncing, isFalse);
  });

  for (final erase in [false, true]) {
    test(erase ? 'erasing the account forgets it all' : 'signing out forgets it all', () async {
      final core = FakeCore()..greetingText = 'Good morning, Sam.';
      final vault = Vault(core, now: () => DateTime(2026, 11, 10, 9));
      await vault.load();
      await vault.loadGreeting('en');
      await vault.moreDays();
      vault.guideChanged = true;
      expect(vault.greeting, 'Good morning, Sam.');
      expect(vault.dayCount, 21);

      if (erase) {
        await vault.deleteAccount();
      } else {
        await vault.signOut();
      }
      expect(vault.signedIn, isFalse);
      expect(vault.greeting, isNull);
      expect(vault.letter, isNull);
      expect(vault.guideChanged, isFalse);
      expect(vault.dayCount, 7);
    });
  }
}
