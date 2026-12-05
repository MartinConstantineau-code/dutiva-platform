// The look while the app is closed (ADR-0034; `dutiva_notice`), as every
// Dutiva app on Android and iOS has it: about once an hour once the member turns
// it on, the system opens the same encrypted vault with the key the app
// made (never a new one), on the member's own server when they chose one
// (ADR-0012), syncs it, lets Mira look, and, if asked, says gently that
// something waits: no count, never what. Its system name stays
// `wellness.sync`, as before. Checked on an Android 17 emulator.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_notice/background.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'own_server.dart';
import 'settings.dart' show serverKeyKey, serverUrlKey;
import 'strings.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

/// The hourly run's system name.
const backgroundTask = 'wellness.sync';

/// The task the system runs.
@pragma('vm:entry-point')
void backgroundSyncDispatcher() => serveBackgroundLook(
  () => backgroundProductLook<WellnessCore>(
    init: RustLibWellness.init,
    app: 'wellness',
    syncs: true,
    title: WellnessCommon.appName,
    body: (lang, _) => S.waitingNotice.forLanguage(lang),
    open: () async {
      final store = SharedPreferencesAsync();
      final server = serverFor(
        savedUrl: await store.getString(serverUrlKey),
        savedKey: await store.getString(serverKeyKey),
        defaultUrl: _supabaseUrl,
        defaultKey: _anonKey,
      );
      if (server.url.isEmpty || server.key.isEmpty) return null;
      final key = await storedKey('dutiva.wellness.db_key.v1');
      if (key == null) return null;
      final dir = await getApplicationSupportDirectory();
      return WellnessCore.openWellness(
        dbPath: '${dir.path}/${vaultFileName(server.own)}',
        key: key,
        supabaseUrl: server.url,
        anonKey: server.key,
      );
    },
    sync: (core) => core.sync_(),
    agentRun: (core) => core.agentRun(),
    agentProposals: (core) => core.agentProposals(),
  ),
);
