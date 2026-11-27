// You (ADR-0007; docs/specs/wellness-four-places.md): the member's two
// faces side by side (the private one, and the handle others see), the
// hard-day card, preferences (the Sunday letter among them), Your data and
// the account. What Mira knows, the guide, the record and the library are
// Story's shelves now.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'assistant.dart';
import 'hard_day_screen.dart';

import 'package:dutiva_web/install_offer.dart';
import 'package:dutiva_notice/background.dart' show BackgroundLookSwitches;

import 'background_sync.dart' show backgroundTask;
import 'june_debug_screen.dart';
import 'mira_data_screen.dart';
import 'push_offer.dart';
import 'reminders_card.dart';
import 'your_data.dart';
import 'settings.dart';
import 'strings.dart';
import 'vault.dart';

/// The browser's install offer, one for the app.
final appInstallOffer = InstallOffer();

class YouScreen extends StatelessWidget {
  const YouScreen({super.key, required this.vault, this.install, this.push = const PushOffer()});
  final Vault vault;

  /// Where reminders arrive (the browser's push; a test gives its own).
  final PushOffer push;

  /// The web app's install offer (the app's own unless a test gives one).
  final InstallOffer? install;

  Future<void> _signOut(BuildContext context) async {
    final ok = await confirm(
      context,
      title: context.t(WellnessCommon.signOut),
      body: context.t(S.signOutBody),
      confirmLabel: context.t(WellnessCommon.signOut),
      cancelLabel: context.t(WellnessCommon.cancel),
      destructive: true,
    );
    if (ok) {
      Feel.warning();
      await vault.signOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = PrefsScope.of(context);
    final version = coreVersionOrEmpty();
    return ListenableBuilder(
      listenable: vault,
      builder: (context, _) {
        final t = WellnessTokens.of(context);
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(title: Text(context.t(WellnessCommon.you))),
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
                child: ListView(
                  padding: const EdgeInsets.all(WellnessSpace.lg),
                  children: [
                    _Faces(vault: vault),
                    InstallCard(offer: install ?? appInstallOffer),
                    if (vault.hasHardDayCard) ...[
                      const SizedBox(height: WellnessSpace.md),
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          key: const ValueKey('you-hard-day'),
                          minTileHeight: 64,
                          contentPadding: const EdgeInsets.symmetric(horizontal: WellnessSpace.lg),
                          leading: Icon(LucideIcons.heartHandshake, color: t.accentStrong),
                          title: Text(context.t(WellnessGuide.hardDayLink)),
                          trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => HardDayScreen(vault: vault)),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: WellnessSpace.xl),
                    PreferenceControls(prefs: prefs),
                    const SizedBox(height: WellnessSpace.lg),
                    SensoryAccessSection(prefs: prefs),
                    if (!vault.preview) LetterSwitch(prefs: prefs),
                    VoiceRepliesSwitch(prefs: prefs, speech: vault.speech),
                    if (!vault.preview) LockSwitch(prefs: prefs),
                    if (!vault.preview) RemindersCard(core: vault.core, offer: push),
                    // How much Mira may do (ADR-0034).
                    if (!vault.preview) ...[
                      AgentSettingsSection(
                        host: MiraHost(vault),
                        look: wellnessLook(vault),
                        about: WellnessAgent.what,
                      ),
                      // The browser has no look while closed to switch.
                      BackgroundLookSwitches(
                        app: 'wellness',
                        assistant: wellnessLook(vault).name,
                        task: backgroundTask,
                      ),
                    ],
                    if (kDebugMode) ...[
                      const SizedBox(height: WellnessSpace.lg),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.graphic_eq),
                        label: const Text('June voice (debug)'),
                        onPressed: () => Navigator.of(
                          context,
                          rootNavigator: true,
                        ).push(MaterialPageRoute<void>(builder: (_) => const JuneDebugScreen())),
                      ),
                    ],
                    const SizedBox(height: WellnessSpace.lg),
                    // Where Mira thinks and where the words are kept
                    // (ADR-0012): the preview has no server to choose.
                    if (!vault.preview)
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          key: const ValueKey('you-mira-data'),
                          minTileHeight: 72,
                          contentPadding: const EdgeInsets.symmetric(horizontal: WellnessSpace.lg),
                          leading: Icon(LucideIcons.sparkles, color: t.accentStrong),
                          title: Text(context.t(WellnessMind.title)),
                          subtitle: Text(
                            context.t(WellnessMind.youLine),
                            style: TextStyle(color: t.text2),
                          ),
                          trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => MiraDataScreen(vault: vault)),
                          ),
                        ),
                      ),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        key: const ValueKey('you-data'),
                        minTileHeight: 72,
                        contentPadding: const EdgeInsets.symmetric(horizontal: WellnessSpace.lg),
                        leading: Icon(LucideIcons.shieldCheck, color: t.accentStrong),
                        title: Text(context.t(WellnessData.title)),
                        subtitle: Text(
                          context.t(WellnessData.intro),
                          style: TextStyle(color: t.text2),
                        ),
                        trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => YourDataScreen(vault: vault)),
                        ),
                      ),
                    ),
                    if (!vault.preview) ...[
                      const SizedBox(height: WellnessSpace.xl),
                      Text(context.t(S.account), style: TextStyle(color: t.text2)),
                      const SizedBox(height: WellnessSpace.sm),
                      if (vault.email != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
                          child: Text(context.tf(S.signedInAs, {'email': vault.email!})),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => _signOut(context),
                        style: OutlinedButton.styleFrom(foregroundColor: t.clay),
                        icon: const Icon(LucideIcons.logOut, size: 18),
                        label: Text(context.t(WellnessCommon.signOut)),
                      ),
                    ],
                    const SizedBox(height: WellnessSpace.xl),
                    if (version.isNotEmpty)
                      Text(
                        context.tf(S.coreVersion, {'version': version}),
                        style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                      ),
                    const SizedBox(height: WellnessSpace.sm),
                    Text(
                      context.t(WellnessCommon.disclaimer),
                      style: TextStyle(
                        color: t.text3,
                        fontSize: WellnessTypeScale.label,
                        height: 1.6,
                      ),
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

/// The member's two faces (ADR-0007, decision 1): the private one, seen by
/// them alone, and the handle, the only one anyone else sees. Side by side
/// on wide windows, stacked on phones; never mixed.
class _Faces extends StatefulWidget {
  const _Faces({required this.vault});
  final Vault vault;

  @override
  State<_Faces> createState() => _FacesState();
}

class _FacesState extends State<_Faces> {
  String? _handle;

  @override
  void initState() {
    super.initState();
    if (widget.vault.preview) return;
    widget.vault.core.communityMe().then((me) {
      if (mounted && me.handleStatus == 'active') setState(() => _handle = me.handle);
    }, onError: (Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    Widget face(Key key, IconData icon, String title, String line) => Card(
      key: key,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: t.accentStrong),
            const SizedBox(height: WellnessSpace.sm),
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: WellnessSpace.xs),
            Text(
              line,
              style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall),
            ),
          ],
        ),
      ),
    );
    final private = face(
      const ValueKey('face-private'),
      LucideIcons.lock,
      widget.vault.email ?? context.t(S.account),
      context.t(S.faceOnlyYou),
    );
    final shared = face(
      const ValueKey('face-shared'),
      LucideIcons.users,
      _handle ?? context.t(S.faceNoHandle),
      context.t(S.faceOthersSee),
    );
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth >= 560
          ? IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: private),
                  const SizedBox(width: WellnessSpace.sm),
                  Expanded(child: shared),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                private,
                const SizedBox(height: WellnessSpace.sm),
                shared,
              ],
            ),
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
        final t = WellnessTokens.of(context);
        return Padding(
          padding: const EdgeInsets.only(top: WellnessSpace.md),
          child: Card(
            key: const ValueKey('you-install'),
            child: Padding(
              padding: const EdgeInsets.all(WellnessSpace.lg),
              child: Row(
                children: [
                  Icon(LucideIcons.monitorDown, color: t.accentStrong),
                  const SizedBox(width: WellnessSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.t(S.installTitle),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: WellnessSpace.xs),
                        Text(
                          context.t(offer.available ? S.installHint : S.installIos),
                          style: TextStyle(color: t.text2, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                  if (offer.available) ...[
                    const SizedBox(width: WellnessSpace.md),
                    FilledButton(
                      key: const ValueKey('you-install-button'),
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
