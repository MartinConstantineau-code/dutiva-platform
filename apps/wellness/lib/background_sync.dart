// Sync while the app is closed (Android): when the member turns it on, the
// system runs a sync about once an hour, on a network, through WorkManager.
// The task opens the same encrypted database with the key the app already
// made (it never makes one: no key, nothing to do), syncs once and closes.
// Off by default. iOS waits for its BGTaskScheduler wiring, which needs a
// Mac to build and check. After the sync, Mira looks once and, when the
// member asked, a quiet notification says something waits (ADR-0034).
//
// Not yet run on a device: treat it as unverified until it is.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_notice/dutiva_notice.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'own_server.dart';
import 'settings.dart' show languageKey, serverKeyKey, serverUrlKey, tellWaitingKey;
import 'strings.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
const _keyName = 'dutiva.wellness.db_key.v1';
const _task = 'wellness.sync';

/// Only Android schedules it for now.
bool get backgroundSyncSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// The task the system runs.
@pragma('vm:entry-point')
void backgroundSyncDispatcher() {
  Workmanager().executeTask((task, _) async {
    try {
      // The member's own server when they chose one (ADR-0012), with its
      // own vault; otherwise the build's.
      final store = SharedPreferencesAsync();
      final server = serverFor(
        savedUrl: await store.getString(serverUrlKey),
        savedKey: await store.getString(serverKeyKey),
        defaultUrl: _supabaseUrl,
        defaultKey: _anonKey,
      );
      if (server.url.isEmpty || server.key.isEmpty) return true;
      await RustLib.init();
      final hex = await const FlutterSecureStorage().read(key: _keyName);
      if (hex == null || hex.length != 64) return true;
      final key = Uint8List.fromList(
        List.generate(32, (i) => int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16)),
      );
      final dir = await getApplicationSupportDirectory();
      final core = await DutivaCore.openWellness(
        dbPath: '${dir.path}/${vaultFileName(server.own)}',
        key: key,
        supabaseUrl: server.url,
        anonKey: server.key,
      );
      await core.sync_();
      // Mira looks once (nothing below "Do the legwork for me" or while
      // paused), and, when asked, a quiet word that something waits.
      try {
        await core.agentRun();
        final lang =
            await store.getString(languageKey) ?? PlatformDispatcher.instance.locale.languageCode;
        await tellWhatWaits(
          on: await store.getString(tellWaitingKey) == 'on',
          app: 'wellness',
          waiting: await core.agentProposals(),
          title: 'Mira',
          body: (_) => S.waitingNotice.forLanguage(lang),
          store: store,
        );
      } on Object {
        // The app shows what waits when it opens.
      }
      return true;
    } on Failure catch (f) {
      // Offline or signed out: the next run, or the app, tries again.
      return f.kind == FailureKind.signedOut;
    } on Object {
      return false;
    }
  });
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
