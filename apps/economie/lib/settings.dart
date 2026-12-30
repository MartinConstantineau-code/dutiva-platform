// Quiet settings and data entry. Wave R1 scaffolding already makes the
// device choices real; backup, restore, export and erase controls join in
// the history/data slice, plainly marked until then.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data_controls.dart';
import 'ui.dart';
import 'workspace.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.prefs, required this.workspace});

  final Prefs prefs;
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => EconomiePage(
    title: EconomieCommon.settings,
    children: [
      const SizedBox(height: Space.md),
      EconomieCard(
        title: context.t(EconomieCommon.language),
        child: SegmentedButton<String>(
          key: const ValueKey('language'),
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: 'system', label: Text(context.t(EconomieCommon.system))),
            const ButtonSegment(value: 'en', label: Text('English')),
            const ButtonSegment(value: 'fr', label: Text('Français')),
          ],
          selected: {prefs.locale?.languageCode ?? 'system'},
          onSelectionChanged: (selection) {
            Feel.selection();
            final value = selection.single;
            prefs.setLocale(value == 'system' ? null : Locale(value, 'CA'));
          },
        ),
      ),
      const SizedBox(height: Space.lg),
      EconomieCard(
        title: context.t(EconomieCommon.theme),
        child: SegmentedButton<ThemeMode>(
          key: const ValueKey('theme'),
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: ThemeMode.system, label: Text(context.t(EconomieCommon.system))),
            ButtonSegment(value: ThemeMode.light, label: Text(context.t(EconomieCommon.light))),
            ButtonSegment(value: ThemeMode.dark, label: Text(context.t(EconomieCommon.dark))),
          ],
          selected: {prefs.themeMode},
          onSelectionChanged: (selection) {
            Feel.selection();
            prefs.setThemeMode(selection.single);
          },
        ),
      ),
      const SizedBox(height: Space.lg),
      EconomieCard(
        title: context.t(EconomieCommon.palette),
        child: PalettePicker(value: prefs.palette, onChanged: prefs.setPalette),
      ),
      const SizedBox(height: Space.lg),
      EconomieCard(
        title: context.t(EconomieCommon.access),
        child: AccessPanel(
          settings: prefs.access,
          hints: const {
            AccessSetting.lowStimulation: EconomieCommon.lowStimulationHint,
            AccessSetting.reduceMotion: EconomieCommon.reduceMotionHint,
          },
          onChanged: (setting, on) {
            Feel.selection();
            prefs.setAccess(setting, on);
          },
        ),
      ),
      const SizedBox(height: Space.lg),
      DataControlsPanel(workspace: workspace, prefs: prefs),
    ],
  );
}
