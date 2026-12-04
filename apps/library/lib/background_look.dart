// The look while the app is closed (ADR-0034; `dutiva_notice`): the
// system runs it about once an hour once the member turns it on in
// Settings. It opens the same encrypted copy with the key the app made
// (never a new one), lets the assistant look, and, if asked, says that
// a suggestion waits. Android and iOS use the system scheduler; no iOS closed task or physical-hardware run has been observed.

import 'package:dutiva_bridge/library.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:dutiva_notice/background.dart';
import 'package:path_provider/path_provider.dart';

/// The task the system runs.
@pragma('vm:entry-point')
void backgroundLookDispatcher() => serveBackgroundLook(
  () => backgroundProductLook<LibraryCore>(
    app: 'library',
    init: RustLibLibrary.init,
    syncs: false,
    title: LibraryCommon.appName,
    open: () async {
      final key = await storedKey('dutiva.library.db_key.v1');
      final items = await storedKey('dutiva.library.items_key.v1');
      if (key == null || items == null) return null;
      final dir = await getApplicationSupportDirectory();
      return LibraryCore.openLibrary(dbPath: '${dir.path}/library.db', key: key, libraryKey: items);
    },
    agentRun: (core) => core.agentRun(),
    agentProposals: (core) => core.agentProposals(),
  ),
);
