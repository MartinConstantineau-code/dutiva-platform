// Settings: what the device holds, Recently deleted, what the key means,
// and the person's own choices (theme, language, access).

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dutiva_web/install_card.dart';
import 'package:dutiva_notice/background.dart' show BackgroundLookSwitches;

import 'key.dart';

import 'app.dart';
import 'assistant.dart';
import 'backup.dart';
import 'deleted.dart';
import 'hosted.dart';
import 'own.dart';
import 'portable.dart';
import 'portable_screen.dart';
import 'ui.dart';
import 'workspace.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.workspace,
    required this.prefs,
    this.portable,
    this.web = false,
  });
  final Workspace workspace;
  final Prefs prefs;
  final PortablePairing? portable;
  final bool web;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([workspace, prefs, ?portable]),
    builder: (context, _) {
      final u = workspace.usage;
      final fr = context.isFrench;
      final text = Theme.of(context).textTheme;
      Widget heading(Msg m) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.xl, Space.lg, Space.sm),
        child: Semantics(header: true, child: Text(context.t(m), style: text.titleMedium)),
      );
      final items = u?.items ?? 0;
      return LibraryPage(
        title: context.t(LibraryCommon.settings),
        slivers: [
          SliverList.list(
            children: [
              // Installing it from the browser, where it isn't yet: the
              // browser then keeps what's stored (see Storage).
              InstallCard(
                offer: appInstallOffer,
                appName: LibraryCommon.appName,
                padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, 0),
              ),
              heading(LibraryCommon.storage),
              ListTile(
                key: const ValueKey('usage'),
                leading: const Icon(LucideIcons.hardDrive),
                title: Text(
                  context.tf(LibraryCommon.storageLine, {
                    'items': context.tf(
                      plural(items, LibraryCommon.itemOne, LibraryCommon.itemMany),
                      {'n': '$items'},
                    ),
                    'size': formatBytes(u?.bytes.toInt() ?? 0, french: fr),
                  }),
                ),
                subtitle: u == null || u.items == 0
                    ? null
                    : Text(
                        context.tf(LibraryCommon.storedLine, {
                          'stored': formatBytes(u.stored.toInt(), french: fr),
                        }),
                      ),
              ),
              FutureBuilder<bool?>(
                future: workspace.kept(),
                builder: (context, snap) => snap.data == false
                    ? ListTile(
                        key: const ValueKey('not-kept'),
                        leading: Icon(
                          LucideIcons.triangleAlert,
                          color: DutivaTokens.of(context).status('partial'),
                        ),
                        title: Text(context.t(LibraryCommon.notKept)),
                        subtitle: Text(context.t(LibraryCommon.notKeptBody)),
                      )
                    : const SizedBox.shrink(),
              ),
              if (workspace.fileCleanupFailed)
                ListTile(
                  key: const ValueKey('file-cleanup-failed'),
                  leading: Icon(
                    LucideIcons.triangleAlert,
                    color: DutivaTokens.of(context).status('partial'),
                  ),
                  title: Text(context.t(LibraryCommon.fileCleanupFailed)),
                  subtitle: Text(context.t(LibraryCommon.fileCleanupFailedBody)),
                ),
              if (workspace.settings?.canTransform ?? false)
                SwitchListTile.adaptive(
                  key: const ValueKey('png-pixels'),
                  secondary: const Icon(LucideIcons.image),
                  title: Text(context.t(LibraryCommon.pngPixels)),
                  subtitle: Text(context.t(LibraryCommon.pngPixelsBody)),
                  value: workspace.settings!.pngPixels,
                  onChanged: (v) {
                    Feel.selection();
                    workspace.setPngPixels(v);
                  },
                ),
              if (workspace.syncUploadsOffered && workspace.settings != null)
                SwitchListTile.adaptive(
                  key: const ValueKey('large-uploads-metered'),
                  secondary: const Icon(LucideIcons.cloud),
                  title: Text(context.t(LibraryCommon.largeUploadsOnMetered)),
                  subtitle: Text(context.t(LibraryCommon.largeUploadsOnMeteredBody)),
                  value: workspace.settings!.largeUploadsOnMetered,
                  onChanged: (v) {
                    Feel.selection();
                    workspace.setLargeUploadsOnMetered(v);
                  },
                ),
              if (portable case final portable?) ...[
                if (portable.endpoint.isNotEmpty)
                  ListTile(
                    key: const ValueKey('portable-sync'),
                    leading: const Icon(LucideIcons.link),
                    title: Text(context.t(LibraryCommon.portableSync)),
                    subtitle: Text(
                      workspace.hostedActive
                          ? context.t(LibraryCommon.portableOn)
                          : portable.lastError != null
                          ? context.t(LibraryCommon.portableSetupIncomplete)
                          : workspace.hostedEmail != null
                          ? context.t(LibraryCommon.portablePending)
                          : context.t(LibraryCommon.portableSyncHint),
                    ),
                    trailing: const Icon(LucideIcons.chevronRight),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PortableScreen(workspace: workspace, portable: portable),
                      ),
                    ),
                  ),
              ],
              if (workspace.hostedOffered)
                ListTile(
                  key: const ValueKey('hosted-sync'),
                  leading: const Icon(LucideIcons.cloud),
                  title: Text(context.t(LibraryCommon.hostedSync)),
                  subtitle: Text(
                    workspace.hostedActive
                        ? context.tf(LibraryCommon.hostedSignedIn, {
                            'email': workspace.hostedEmail!,
                          })
                        : workspace.hostedEmail != null
                        ? context.t(LibraryCommon.hostedPending)
                        : context.t(LibraryCommon.hostedSyncHint),
                  ),
                  trailing: const Icon(LucideIcons.chevronRight),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => HostedScreen(workspace: workspace)),
                  ),
                ),
              // The `own` place: a server the person runs (ADR-0028,
              // decision 14). Set up, tested, synced or forgotten here.
              ListTile(
                key: const ValueKey('own-storage'),
                leading: const Icon(LucideIcons.server),
                title: Text(context.t(LibraryCommon.ownStorage)),
                subtitle: Text(workspace.own?.url ?? context.t(LibraryCommon.ownStorageHint)),
                trailing: const Icon(LucideIcons.chevronRight),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => OwnScreen(workspace: workspace, web: web),
                  ),
                ),
              ),
              ListTile(
                key: const ValueKey('backup'),
                leading: const Icon(LucideIcons.archive),
                title: Text(context.t(LibraryCommon.backup)),
                subtitle: Text(context.t(LibraryCommon.backupHint)),
                trailing: const Icon(LucideIcons.chevronRight),
                onTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute<void>(builder: (_) => BackupScreen(workspace: workspace))),
              ),
              ListTile(
                key: const ValueKey('recently-deleted'),
                leading: const Icon(LucideIcons.trash2),
                title: Text(context.t(LibraryShelf.recentlyDeleted)),
                subtitle: (u?.deletedItems ?? 0) == 0
                    ? null
                    : Text(
                        context.tf(
                          plural(u!.deletedItems, LibraryCommon.itemOne, LibraryCommon.itemMany),
                          {'n': '${u.deletedItems}'},
                        ),
                      ),
                trailing: const Icon(LucideIcons.chevronRight),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => DeletedScreen(workspace: workspace)),
                ),
              ),
              AgentSettingsSection(host: workspace, look: libraryLook, logScreen: libraryLogFrame),
              BackgroundLookSwitches(app: 'library', assistant: libraryLook.name, syncs: false),
              heading(LibraryCommon.aboutKey),
              ListTile(
                key: const ValueKey('library-key'),
                leading: const Icon(LucideIcons.keyRound),
                title: Text(context.t(LibraryCommon.keyActions)),
                trailing: const Icon(LucideIcons.chevronRight),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => LibraryKeyScreen(workspace: workspace)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.t(LibraryCommon.keyBody)),
                    if (web) ...[
                      const SizedBox(height: Space.sm),
                      Quiet(context.t(LibraryCommon.keyWeb)),
                    ],
                  ],
                ),
              ),
              heading(LibraryCommon.appearance),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                child: SegmentedButton<ThemeMode>(
                  key: const ValueKey('theme'),
                  segments: [
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text(context.t(LibraryCommon.themeSystem)),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      label: Text(context.t(LibraryCommon.themeLight)),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      label: Text(context.t(LibraryCommon.themeDark)),
                    ),
                  ],
                  selected: {prefs.themeMode},
                  onSelectionChanged: (s) {
                    Feel.selection();
                    prefs.setThemeMode(s.first);
                  },
                ),
              ),
              heading(LibraryCommon.language),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                child: SegmentedButton<String>(
                  key: const ValueKey('language'),
                  segments: [
                    ButtonSegment(value: '', label: Text(context.t(LibraryCommon.languageSystem))),
                    const ButtonSegment(value: 'en', label: Text('English')),
                    const ButtonSegment(value: 'fr', label: Text('Français')),
                  ],
                  selected: {prefs.locale?.languageCode ?? ''},
                  onSelectionChanged: (s) {
                    Feel.selection();
                    prefs.setLocale(switch (s.first) {
                      'fr' => supportedLocales.last,
                      'en' => supportedLocales.first,
                      _ => null,
                    });
                  },
                ),
              ),
              heading(AccessText.title),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                child: AccessPanel(
                  settings: prefs.access,
                  hints: const {
                    AccessSetting.lowStimulation: LibraryCommon.lowStimulationHint,
                    AccessSetting.reduceMotion: LibraryCommon.reduceMotionHint,
                    AccessSetting.largerText: AccessText.largerTextHint,
                    AccessSetting.readingType: AccessText.readingTypeHint,
                  },
                  onChanged: prefs.setAccess,
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
}
