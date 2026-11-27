// Sync while the app is closed (Android): when the member turns it on, the
// system runs a sync about once an hour, on a network, through WorkManager.
// The task opens the same encrypted database with the key the app already
// made (it never makes one: no key, nothing to do), syncs once and closes.
// Off by default. iOS waits for its BGTaskScheduler wiring, which needs a
// Mac to build and check.
//
// After the sync, Tally looks once (the core does nothing below "Do the
// legwork for me" or while paused), and, when the member asked to be told,
// a quiet notification says a suggestion waits (ADR-0034), never what.
//
// Not yet run on a device: treat it as unverified until it is.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart' show Msg;
import 'package:dutiva_notice/dutiva_notice.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'strings.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
const _keyName = 'dutiva.invest.db_key.v1';
const _task = 'invest.sync';

/// Only Android schedules it for now.
bool get backgroundSyncSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// The task the system runs.
@pragma('vm:entry-point')
void backgroundSyncDispatcher() {
  Workmanager().executeTask((task, _) async {
    if (_supabaseUrl.isEmpty || _anonKey.isEmpty) return true;
    try {
      await RustLib.init();
      final hex = await const FlutterSecureStorage().read(key: _keyName);
      if (hex == null || hex.length != 64) return true;
      final key = Uint8List.fromList(
        List.generate(32, (i) => int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16)),
      );
      final dir = await getApplicationSupportDirectory();
      final core = await DutivaCore.open(
        dbPath: '${dir.path}/invest.db',
        key: key,
        supabaseUrl: _supabaseUrl,
        anonKey: _anonKey,
      );
      await core.sync_();
      await _lookAndTell(core);
      return true;
    } on Failure catch (f) {
      // Offline or signed out: the next run, or the app, tries again.
      return f.kind == FailureKind.signedOut;
    } on Object {
      return false;
    }
  });
}

/// Tally's look, then the word, if asked for. A failure here never fails
/// the sync.
Future<void> _lookAndTell(DutivaCore core) async {
  try {
    await core.agentRun();
    final store = SharedPreferencesAsync();
    final lang =
        await store.getString('invest.language') ?? PlatformDispatcher.instance.locale.languageCode;
    String say(Msg m) => m.forLanguage(lang);
    await tellWhatWaits(
      on: await store.getString('invest.agent_tell') == 'on',
      app: 'invest',
      waiting: await core.agentProposals(),
      title: 'Tally',
      body: (n) => n == 1 ? say(S.waitingOne) : say(S.waitingMany).replaceAll('{n}', '$n'),
      store: store,
    );
  } on Object {
    // The app shows what waits when it opens.
  }
}

/// Starts the system's schedule once, at launch (Android only).
Future<void> initBackgroundSync() async {
  if (!backgroundSyncSupported) return;
  await Workmanager().initialize(backgroundSyncDispatcher);
}

/// Turns the hourly sync on or off.
Future<void> setBackgroundSync(bool on) async {
  if (!backgroundSyncSupported) return;
  if (!on) return Workmanager().cancelByUniqueName(_task);
  await Workmanager().registerPeriodicTask(
    _task,
    _task,
    frequency: const Duration(hours: 1),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );
}
