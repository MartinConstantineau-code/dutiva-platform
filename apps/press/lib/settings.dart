// Settings: which organization's desk, this device's choices (language,
// theme, sensory and access), syncing, leaving and signing out.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.workspace, required this.prefs});
  final Workspace workspace;
  final Prefs prefs;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Msg? _error;

  Future<void> _leave() async {
    final w = widget.workspace;
    final name = w.active?.name ?? '';
    final yes = await showAdaptiveDialog<bool>(
      context: context,
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.tf(PressCommon.leaveAsk, {'name': name})),
        content: Text(c.t(PressCommon.leaveBody)),
        actions: [
          TextButton(
            key: const ValueKey('leave-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(PressCommon.stay)),
          ),
          TextButton(
            key: const ValueKey('leave-confirm'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(c).neg),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(PressCommon.leave)),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final navigator = Navigator.of(context);
    try {
      await w.leaveOrganization();
      Feel.commit();
      navigator.popUntil((r) => r.isFirst);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final prefs = widget.prefs;
    return ListenableBuilder(
      listenable: Listenable.merge([w, prefs]),
      builder: (context, _) => PressScreen(
        title: context.t(PressCommon.settings),
        children: [
          PressCard(
            title: context.t(PressCommon.organization),
            children: [
              if (w.active case final m?) Text(m.name),
              if (w.email case final e?) Quiet(e),
              for (final m in w.memberships)
                if (m.organizationId != w.active?.organizationId)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(LucideIcons.arrowLeftRight),
                    title: Text(m.name),
                    subtitle: Text(context.t(PressCommon.switchOrg)),
                    onTap: () => w.switchTo(m.organizationId),
                  ),
              ListTile(
                key: const ValueKey('sync-now'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.refreshCw),
                title: Text(context.t(PressCommon.syncNow)),
                onTap: w.syncing ? null : w.sync,
              ),
              ListTile(
                key: const ValueKey('leave'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.logOut),
                title: Text(context.t(PressCommon.leave)),
                onTap: _leave,
              ),
              if (_error != null) FormError(context.t(_error!)),
              const SizedBox(height: Space.sm),
              Quiet(context.t(PressCommon.signOutNote)),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const ValueKey('sign-out'),
                  onPressed: () async {
                    final navigator = Navigator.of(context);
                    await w.signOut();
                    navigator.popUntil((r) => r.isFirst);
                  },
                  child: Text(context.t(PressCommon.signOut)),
                ),
              ),
            ],
          ),
          PressCard(
            title: context.t(PressCommon.language),
            children: [
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: 'system', label: Text(context.t(PressCommon.themeSystem))),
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
          PressCard(
            title: context.t(PressCommon.theme),
            children: [
              SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: ThemeMode.system,
                    label: Text(context.t(PressCommon.themeSystem)),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    label: Text(context.t(PressCommon.themeLight)),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    label: Text(context.t(PressCommon.themeDark)),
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
          PressCard(
            title: context.t(AccessText.title),
            children: [
              AccessPanel(
                settings: prefs.access,
                hints: const {
                  AccessSetting.lowStimulation: PressCommon.lowStimulationHint,
                  AccessSetting.reduceMotion: PressCommon.reduceMotionHint,
                  AccessSetting.largerText: AccessText.largerTextHint,
                  AccessSetting.readingType: AccessText.readingTypeHint,
                  AccessSetting.hideCounts: PressCommon.hideCountsHint,
                  AccessSetting.focusMode: PressCommon.focusModeHint,
                },
                onChanged: (s, on) {
                  Feel.selection();
                  prefs.setAccess(s, on);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
