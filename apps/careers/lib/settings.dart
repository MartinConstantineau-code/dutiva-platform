// Settings (ADR-0026, decision 10): this device's choices (language, theme,
// sensory and access), the candidate's data (download all of it; delete the
// profile and its applications), help that is offered and never required,
// and signing out.

import 'dart:convert';

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/dutiva_design.dart' show Space;
import 'package:dutiva_files/dutiva_files.dart';
import 'package:dutiva_l10n/careers.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dutiva_web/install_card.dart';
import 'package:dutiva_notice/background.dart' show BackgroundLookSwitches;

import 'app.dart';
import 'assistant.dart';
import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

/// Where the export is saved; a test swaps it.
@visibleForTesting
Future<bool> Function(String name, String json) saveExport = _saveExport;

Future<bool> _saveExport(String name, String json) async {
  final where = await getSaveLocation(suggestedName: name);
  if (where == null) return false;
  final bytes = Uint8List.fromList(utf8.encode(json));
  if (!kIsWeb) {
    await writeOwnerOnlyBytes(where.path, bytes, flush: true, replace: true);
    return true;
  }
  await XFile.fromData(bytes, mimeType: 'application/json', name: name).saveTo(where.path);
  return true;
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.workspace, required this.prefs});
  final Workspace workspace;
  final Prefs prefs;

  Future<void> _export(BuildContext context) async {
    final words = context.t;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final json = await workspace.core.exportJson();
      final saved = await saveExport('dutiva-careers-${workspace.today}.json', json);
      if (!saved) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(words(CareersCommon.exported))));
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(words(CareersCommon.failed))));
    }
  }

  Future<void> _deleteAccount(BuildContext context) async {
    final ok = await confirm(
      context,
      CareersCommon.deleteAccountAsk,
      CareersCommon.deleteAccountBody,
      CareersCommon.deleteAccount,
    );
    if (!ok || !context.mounted) return;
    final words = context.t;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await workspace.deleteAccount();
      Feel.commit();
      navigator.popUntil((r) => r.isFirst);
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    }
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await confirm(
      context,
      CareersCommon.deleteProfileAsk,
      CareersCommon.deleteProfileBody,
      CareersCommon.deleteProfile,
    );
    if (!ok || !context.mounted) return;
    final words = context.t;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await workspace.deleteProfile();
      Feel.commit();
      messenger.showSnackBar(SnackBar(content: Text(words(CareersCommon.deleted))));
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: prefs,
    builder: (context, _) => CareersScreen(
      title: context.t(CareersCommon.settings),
      children: [
        // Installing it from the browser, where it isn't yet.
        InstallCard(
          offer: appInstallOffer,
          appName: CareersCommon.appName,
          padding: const EdgeInsets.only(bottom: Space.md),
        ),
        CareersCard(
          title: context.t(CareersCommon.language),
          children: [
            SegmentedButton<String>(
              key: const ValueKey('language'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: 'system',
                  label: Text(context.t(CareersCommon.systemLanguage)),
                ),
                const ButtonSegment(value: 'en', label: Text('English')),
                const ButtonSegment(value: 'fr', label: Text('Français')),
              ],
              selected: {prefs.locale?.languageCode ?? 'system'},
              onSelectionChanged: (s) {
                Feel.selection();
                final v = s.single;
                prefs.setLocale(v == 'system' ? null : Locale(v, 'CA'));
              },
            ),
          ],
        ),
        CareersCard(
          title: context.t(CareersCommon.theme),
          children: [
            SegmentedButton<ThemeMode>(
              key: const ValueKey('theme'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text(context.t(CareersCommon.themeSystem)),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text(context.t(CareersCommon.themeLight)),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  label: Text(context.t(CareersCommon.themeDark)),
                ),
              ],
              selected: {prefs.themeMode},
              onSelectionChanged: (s) {
                Feel.selection();
                prefs.setThemeMode(s.single);
              },
            ),
          ],
        ),
        CareersCard(
          title: context.t(CareersCommon.access),
          children: [
            AccessPanel(
              settings: prefs.access,
              hints: const {
                AccessSetting.lowStimulation: CareersCommon.lowStimulationHint,
                AccessSetting.reduceMotion: CareersCommon.reduceMotionHint,
                AccessSetting.largerText: AccessText.largerTextHint,
                AccessSetting.readingType: AccessText.readingTypeHint,
              },
              onChanged: prefs.setAccess,
            ),
          ],
        ),
        ListenableBuilder(
          listenable: workspace,
          builder: (context, _) => CareersCard(
            title: careersLook.fill(context, AgentText.heading),
            children: [
              AgentSettingsSection(
                host: workspace,
                look: careersLook,
                heading: false,
                about: CareersAssistant.what,
              ),
              BackgroundLookSwitches(app: 'careers', assistant: careersLook.name),
            ],
          ),
        ),
        CareersCard(
          title: context.t(CareersCommon.yourData),
          children: [
            Quiet(context.t(CareersCommon.exportBody)),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.tonal(
                key: const ValueKey('export'),
                onPressed: () => _export(context),
                child: Text(context.t(CareersCommon.exportData)),
              ),
            ),
            if (workspace.profile != null) ...[
              const SizedBox(height: 16),
              Quiet(context.t(CareersCommon.deleteProfileBody)),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  key: const ValueKey('delete-profile'),
                  onPressed: () => _delete(context),
                  child: Text(context.t(CareersCommon.deleteProfile)),
                ),
              ),
            ],
          ],
        ),
        CareersCard(
          title: context.t(CareersCommon.help),
          children: [Quiet(context.t(CareersCommon.helpBody))],
        ),
        CareersCard(
          title: context.t(CareersCommon.account),
          children: [
            Quiet('${workspace.email ?? ''} · ${context.t(CareersCommon.accountBody)}'),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const ValueKey('sign-out'),
                onPressed: () async {
                  Navigator.of(context).popUntil((r) => r.isFirst);
                  await workspace.signOut();
                },
                child: Text(context.t(CareersCommon.signOut)),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                key: const ValueKey('delete-account'),
                onPressed: () => _deleteAccount(context),
                child: Text(context.t(CareersCommon.deleteAccount)),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
