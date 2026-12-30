// Today: the polished shell's interim truth. It shows member-maintained
// ledger cash only, never calling it bank truth or safe-to-spend.

import 'package:dutiva_design/economie.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'settings.dart';
import 'ui.dart';
import 'workspace.dart';

class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key, required this.workspace, required this.prefs});

  final Workspace workspace;
  final Prefs prefs;

  @override
  Widget build(BuildContext context) => EconomiePage(
    title: EconomieCommon.today,
    actions: [
      IconButton(
        key: const ValueKey('today-settings'),
        tooltip: context.t(EconomieCommon.settingsAndData),
        onPressed: () => openPlace<void>(
          context,
          path: '/settings',
          label: PlaceLabel((context) => context.t(EconomieCommon.settings)),
          builder: (_) => SettingsScreen(prefs: prefs),
        ),
        icon: const Icon(LucideIcons.settings),
      ),
    ],
    children: [
      const SizedBox(height: Space.md),
      _CashHero(workspace: workspace, prefs: prefs),
      const SizedBox(height: Space.xl),
      EconomieCard(
        title: context.t(EconomieCommon.localFirstTitle),
        body: context.t(EconomieCommon.localFirstBody),
      ),
    ],
  );
}

class _CashHero extends StatelessWidget {
  const _CashHero({required this.workspace, required this.prefs});

  final Workspace workspace;
  final Prefs prefs;

  @override
  Widget build(BuildContext context) {
    if (workspace.accounts.isEmpty) {
      return EconomieCard(
        title: context.t(EconomieCommon.trackedCash),
        body: context.t(EconomieCommon.noAccountsYet),
        child: FilledButton.tonal(
          key: const ValueKey('open-setup'),
          onPressed: prefs.reopenSetup,
          child: Text(context.t(EconomieCommon.openSetup)),
        ),
      );
    }
    final summary = workspace.summary;
    if (summary == null) {
      return EconomieCard(
        title: context.t(EconomieCommon.trackedCash),
        body: context.t(EconomieCommon.cashUnavailable),
      );
    }
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          children: [
            Text(
              context.t(EconomieCommon.trackedCash),
              style: TextStyle(fontSize: TypeScale.label, color: EconomieTokens.of(context).text2),
            ),
            const SizedBox(height: Space.sm),
            AmountHero(minor: summary.liquidCashMinor, currency: workspace.accounts.first.currency),
            const SizedBox(height: Space.md),
            Quiet(context.t(EconomieCommon.manualCashHint), align: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
