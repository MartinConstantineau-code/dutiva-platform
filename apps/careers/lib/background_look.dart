// The look while the app is closed (ADR-0034; `dutiva_notice`): the
// system runs it about once an hour once the member turns it on in
// Settings. It opens the same encrypted copy with the key the app made
// (never a new one), syncs, lets the assistant look, and, if asked, says that
// a suggestion waits. Android and iOS use the system scheduler; no iOS closed task or physical-hardware run has been observed.

import 'package:dutiva_bridge/careers.dart';
import 'package:dutiva_l10n/careers.dart';
import 'package:dutiva_notice/background.dart';
import 'package:path_provider/path_provider.dart';

/// The build's project, as `main.dart` reads it.
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

/// The task the system runs.
@pragma('vm:entry-point')
void backgroundLookDispatcher() => serveBackgroundLook(
  () => backgroundProductLook<CareersCore>(
    app: 'careers',
    syncs: true,
    title: CareersCommon.appName,
    init: RustLibCareers.init,
    open: () async {
      if (_supabaseUrl.isEmpty || _anonKey.isEmpty) return null;
      final key = await storedKey('dutiva.careers.db_key.v1');
      if (key == null) return null;
      final dir = await getApplicationSupportDirectory();
      return CareersCore.openCareers(
        dbPath: '${dir.path}/careers.db',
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
