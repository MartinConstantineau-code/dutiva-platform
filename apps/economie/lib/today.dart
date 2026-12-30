// Today: the polished shell's interim truth. It shows member-maintained
// ledger cash only, never calling it bank truth or safe-to-spend.

import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'ledger.dart';
import 'settings.dart';
import 'ui.dart';
import 'workspace.dart';

class TodayScreen extends StatelessWidget {
  const TodayScreen({
    super.key,
    required this.workspace,
    required this.prefs,
    required this.aiSurfaceEnabled,
  });

  final Workspace workspace;
  final Prefs prefs;
  final bool aiSurfaceEnabled;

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
          builder: (_) => SettingsScreen(
            prefs: prefs,
            workspace: workspace,
            aiSurfaceEnabled: aiSurfaceEnabled,
          ),
        ),
        icon: const Icon(LucideIcons.settings),
      ),
    ],
    children: [
      const SizedBox(height: Space.md),
      _CashHero(workspace: workspace, prefs: prefs),
      if (workspace.activeAccounts.isNotEmpty) ...[
        const SizedBox(height: Space.lg),
        FilledButton.icon(
          key: const ValueKey('today-add-entry'),
          onPressed: () => showEntrySheet(context, workspace),
          icon: const Icon(LucideIcons.plus),
          label: Text(context.t(EconomieCommon.addEntry)),
        ),
      ],
      if (workspace.accounts.isNotEmpty) ...[
        const SizedBox(height: Space.xl),
        _AccountsCard(workspace: workspace),
      ],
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

class _AccountsCard extends StatelessWidget {
  const _AccountsCard({required this.workspace});

  final Workspace workspace;

  @override
  Widget build(BuildContext context) => EconomieCard(
    title: context.t(EconomieCommon.accounts),
    child: Column(
      children: [
        for (final account in workspace.activeAccounts)
          ListTile(
            key: ValueKey('account-${account.id}'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(switch (account.accountType) {
              AccountType.chequing => LucideIcons.landmark,
              AccountType.creditCard => LucideIcons.creditCard,
              AccountType.savings => LucideIcons.piggyBank,
              AccountType.cash => LucideIcons.banknote,
            }),
            title: Text(account.name),
            subtitle: Text(context.t(accountTypeText(account.accountType))),
            trailing: Text(
              moneyText(context, account.balanceMinor, account.currency),
              style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
            ),
            onTap: () => showAccountSheet(context, workspace, account: account),
          ),
        if (workspace.archivedAccounts.isNotEmpty)
          for (final account in workspace.archivedAccounts)
            ListTile(
              key: ValueKey('account-${account.id}'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(LucideIcons.archive),
              title: Text(account.name),
              subtitle: Text(context.t(EconomieCommon.archived)),
              onTap: () => showAccountSheet(context, workspace, account: account),
            ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('add-account'),
            onPressed: () => showAccountSheet(context, workspace),
            icon: const Icon(LucideIcons.plus),
            label: Text(context.t(EconomieCommon.addAccount)),
          ),
        ),
      ],
    ),
  );
}
