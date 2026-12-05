// The look while the app is closed (ADR-0034; `dutiva_notice`), as every
// Dutiva app on Android and iOS has it: about once an hour once the member turns
// it on, the system opens the same encrypted book with the key the app
// made (never a new one), syncs it, lets Tally look, and, if asked, says
// that a suggestion waits, never what. Its system name stays
// `invest.sync`, as before. Its closed worker was checked on an Android 17 emulator;
// its quiet word still waits for a seeded suggestion.

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:dutiva_notice/background.dart';
import 'package:path_provider/path_provider.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

/// The hourly run's system name.
const backgroundTask = 'invest.sync';

/// The task the system runs.
@pragma('vm:entry-point')
void backgroundSyncDispatcher() => serveBackgroundLook(
  () => backgroundProductLook<InvestCore>(
    init: RustLibInvest.init,
    app: 'invest',
    syncs: true,
    title: InvestCommon.appName,
    open: () async {
      if (_supabaseUrl.isEmpty || _anonKey.isEmpty) return null;
      final key = await storedKey('dutiva.invest.db_key.v1');
      if (key == null) return null;
      final dir = await getApplicationSupportDirectory();
      return InvestCore.openInvest(
        dbPath: '${dir.path}/invest.db',
        key: key,
        supabaseUrl: _supabaseUrl,
        anonKey: _anonKey,
      );
    },
    sync: (core) => core.sync_(),
    agentRun: (core) => core.agentRun(),
    agentProposals: (core) => core.agentProposals(),
  ),
);
