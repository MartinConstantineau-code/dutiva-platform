// Your plan: steadying first (ADR-0013), then the holder's preferences,
// the app lock and their account. The Charter and the decision log come
// in phase 5 of the plan (docs/plans/invest-native.md). In a browser
// that can install the web app, Your plan offers it (ADR-0008).

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart' show InvestAgent;
import 'package:dutiva_web/install_offer.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:dutiva_notice/background.dart' show BackgroundLookSwitches;

import 'background_sync.dart' show backgroundTask;
import 'adaptive.dart';
import 'assistant.dart';
import 'book.dart';
import 'charter_screen.dart' show CharterCard;
import 'headlines.dart';
import 'settings.dart';
import 'your_data.dart';
import 'strings.dart';

/// The browser's install offer, one for the app.
final appInstallOffer = InstallOffer();

class PlanScreen extends StatelessWidget {
  const PlanScreen({super.key, required this.book, this.install});
  final Book book;

  /// The install offer (a fake in tests); the app's own by default.
  final InstallOffer? install;

  Future<void> _signOut(BuildContext context) async {
    final pending = book.pendingCount;
    final ok = await confirm(
      context,
      title: context.t(S.signOut),
      body: switch (pending) {
        0 => context.t(S.signOutConfirm),
        1 => context.t(S.signOutPendingOne),
        _ => context.tf(S.signOutPending, {'count': '$pending'}),
      },
      confirmLabel: context.t(S.signOut),
      cancelLabel: context.t(S.cancel),
      destructive: true,
    );
    if (ok) {
      Feel.warning();
      await book.signOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = PrefsScope.of(context);
    final version = coreVersionOrEmpty();
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final t = DutivaTokens.of(context);
        return Scaffold(
          appBar: AppBar(title: Text(context.t(S.youTab))),
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.all(Space.lg),
                  children: [
                    CharterCard(book: book),
                    const SizedBox(height: Space.md),
                    _Steadying(book: book),
                    const SizedBox(height: Space.md),
                    InstallCard(offer: install ?? appInstallOffer),
                    PreferenceControls(prefs: prefs),
                    if (!book.preview) LockSwitch(prefs: prefs),
                    // How much Tally may do (ADR-0034).
                    if (!book.preview) ...[
                      const SizedBox(height: Space.md),
                      Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: Space.sm),
                          child: Column(
                            children: [
                              AgentSettingsSection(
                                host: book,
                                look: investLook(book),
                                about: InvestAgent.what,
                              ),
                              BackgroundLookSwitches(
                                app: 'invest',
                                assistant: investLook(book).name,
                                task: backgroundTask,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    // Headlines: muted sources and the paywall choice.
                    const SizedBox(height: Space.md),
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(Space.lg),
                        child: MutedSources(book: book),
                      ),
                    ),
                    if (!book.preview) ...[
                      const SizedBox(height: Space.xl),
                      Text(context.t(S.account), style: TextStyle(color: t.text2)),
                      const SizedBox(height: Space.sm),
                      if (book.email != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: Space.sm),
                          child: Text(context.tf(S.signedInAs, {'email': book.email!})),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => _signOut(context),
                        style: OutlinedButton.styleFrom(foregroundColor: t.neg),
                        icon: const Icon(LucideIcons.logOut, size: 18),
                        label: Text(context.t(S.signOut)),
                      ),
                      YourData(book: book),
                    ],
                    const SizedBox(height: Space.xl),
                    if (version.isNotEmpty)
                      Text(
                        context.tf(S.coreVersion, {'version': version}),
                        style: TextStyle(color: t.text3, fontSize: TypeScale.label),
                      ),
                    const SizedBox(height: Space.sm),
                    Text(
                      context.t(S.disclaimer),
                      style: TextStyle(color: t.text3, fontSize: TypeScale.label),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Installing the web app (ADR-0008), offered in the app itself: the
/// browser's prompt where it has one, and on iPhone or iPad how to add it
/// from Safari's Share menu. Nothing once installed, or on a device.
class InstallCard extends StatelessWidget {
  const InstallCard({super.key, required this.offer});
  final InstallOffer offer;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: offer,
      builder: (context, _) {
        if (offer.installed) return const SizedBox.shrink();
        final ios = defaultTargetPlatform == TargetPlatform.iOS;
        if (!offer.available && !ios) return const SizedBox.shrink();
        final t = DutivaTokens.of(context);
        return Padding(
          padding: const EdgeInsets.only(bottom: Space.xl),
          child: Card(
            key: const ValueKey('plan-install'),
            child: Padding(
              padding: const EdgeInsets.all(Space.lg),
              child: Row(
                children: [
                  Icon(LucideIcons.monitorDown, color: t.signal),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.t(S.installTitle),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: Space.xs),
                        Text(
                          context.t(offer.available ? S.installHint : S.installIos),
                          style: TextStyle(color: t.text2, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                  if (offer.available) ...[
                    const SizedBox(width: Space.md),
                    FilledButton(
                      key: const ValueKey('plan-install-button'),
                      onPressed: () async {
                        if (await offer.prompt()) Feel.commit();
                      },
                      child: Text(context.t(S.installAction)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The steadying settings: set on a calm day, followed on a hard one.
class _Steadying extends StatelessWidget {
  const _Steadying({required this.book});
  final Book book;

  Future<void> _forget(BuildContext context) async {
    final ok = await confirm(
      context,
      title: context.t(S.forgetFeelings),
      body: context.t(S.forgetFeelingsBody),
      confirmLabel: context.t(S.delete),
      cancelLabel: context.t(S.cancel),
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    Feel.warning();
    await book.forgetMoneyFeelings();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.t(S.forgetFeelingsDone))));
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final steady = book.steady;
    final checkinOn = steady?.checkinOn ?? true;
    final hide = steady?.hideAmounts ?? false;
    return Card(
      key: const ValueKey('steadying'),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.t(S.steadyTitle),
              style: const TextStyle(fontSize: TypeScale.title, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: Space.xs),
            Text(
              context.t(S.steadyHint),
              style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('steady-checkin'),
              contentPadding: EdgeInsets.zero,
              title: Text(context.t(S.steadyCheckin)),
              subtitle: Text(context.t(S.steadyCheckinHint)),
              value: checkinOn,
              onChanged: (on) {
                Feel.selection();
                book.setSteadySettings(checkinOn: on, hideAmounts: hide);
              },
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('steady-hide'),
              contentPadding: EdgeInsets.zero,
              title: Text(context.t(S.steadyHide)),
              subtitle: Text(context.t(S.steadyHideHint)),
              value: hide,
              onChanged: (on) {
                Feel.selection();
                book.setSteadySettings(checkinOn: checkinOn, hideAmounts: on);
              },
            ),
            const SizedBox(height: Space.sm),
            Text(
              context.t(S.steadyPrivacy),
              style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
            ),
            const SizedBox(height: Space.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => _forget(context),
                style: TextButton.styleFrom(foregroundColor: t.neg),
                icon: const Icon(LucideIcons.trash2, size: 18),
                label: Text(context.t(S.forgetFeelings)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
