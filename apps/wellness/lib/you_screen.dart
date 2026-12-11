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

import 'package:dutiva_web/install_card.dart';
import 'package:dutiva_web/install_offer.dart';
import 'package:dutiva_notice/background.dart' show BackgroundLookSwitches;

import 'background_sync.dart' show backgroundTask;
import 'june_debug_screen.dart';
import 'mira_data_screen.dart';
import 'profile_screen.dart';
import 'push_offer.dart';
import 'reminders_card.dart';
import 'sections.dart';
import 'your_data.dart';
import 'settings.dart';
import 'strings.dart';
import 'vault.dart';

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
            child: ReadingColumn(
              ListView(
                padding: const EdgeInsets.all(WellnessSpace.lg),
                children: [
                  SectionLabel(context.t(S.identitySection)),
                  _Faces(vault: vault),
                  InstallCard(
                    offer: install ?? appInstallOffer,
                    appName: WellnessCommon.appName,
                    cardKey: const ValueKey('you-install'),
                    buttonKey: const ValueKey('you-install-button'),
                    padding: const EdgeInsets.only(top: WellnessSpace.md),
                  ),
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
                  const SizedBox(height: WellnessSpace.lg),
                  Disclosure(
                    title: context.t(S.wellbeingSection),
                    count: scanCount(context, 3 + (vault.preview ? 0 : 6) + (kDebugMode ? 1 : 0)),
                    toggleKey: 'you-wellbeing-toggle',
                    open: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PreferenceControls(prefs: prefs),
                        if (!vault.preview) ...[
                          const SizedBox(height: WellnessSpace.lg),
                          SocialFeedSettings(vault: vault, prefs: prefs),
                        ],
                        const SizedBox(height: WellnessSpace.lg),
                        SensoryAccessSection(prefs: prefs),
                        if (!vault.preview) LetterSwitch(prefs: prefs),
                        VoiceRepliesSwitch(prefs: prefs, speech: vault.speech),
                        if (!vault.preview) LockSwitch(prefs: prefs),
                        if (!vault.preview)
                          RemindersCard(
                            core: vault.core,
                            offer: push,
                            nativePush: vault.nativePush,
                          ),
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
                            onPressed: () => Navigator.of(context, rootNavigator: true).push(
                              MaterialPageRoute<void>(builder: (_) => const JuneDebugScreen()),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: WellnessSpace.lg),
                  Disclosure(
                    title: context.t(S.privacySection),
                    count: scanCount(context, 2 + (vault.preview ? 0 : 1)),
                    toggleKey: 'you-privacy-toggle',
                    open: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Where Mira thinks and where the words are kept
                        // (ADR-0012): the preview has no server to choose.
                        if (!vault.preview)
                          Card(
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              key: const ValueKey('you-mira-data'),
                              minTileHeight: 72,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: WellnessSpace.lg,
                              ),
                              leading: Icon(LucideIcons.sparkles, color: t.accentStrong),
                              title: Text(context.t(WellnessMind.title)),
                              subtitle: Text(
                                context.t(WellnessMind.youLine),
                                style: TextStyle(color: t.text2),
                              ),
                              trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => MiraDataScreen(vault: vault),
                                ),
                              ),
                            ),
                          ),
                        Card(
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            key: const ValueKey('you-data'),
                            minTileHeight: 72,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: WellnessSpace.lg,
                            ),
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
                          const SizedBox(height: WellnessSpace.lg),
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
                      ],
                    ),
                  ),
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
        );
      },
    );
  }
}

/// The feed's member-facing choices (ADR-0009, section 5): opening the
/// member's own quiet profile, and whether private moments and check-in
/// sharing appear. None of it publishes anything by itself.
class SocialFeedSettings extends StatefulWidget {
  const SocialFeedSettings({super.key, required this.vault, required this.prefs});

  final Vault vault;
  final Prefs prefs;

  @override
  State<SocialFeedSettings> createState() => _SocialFeedSettingsState();
}

class _SocialFeedSettingsState extends State<SocialFeedSettings> {
  bool? _privateMoments;
  String? _handle;

  @override
  void initState() {
    super.initState();
    widget.vault.core.privateMomentsOn().then((on) {
      if (mounted) setState(() => _privateMoments = on);
    }, onError: (Object _) {});
    widget.vault.core.communityMe().then((me) {
      if (mounted && me.handleStatus == 'active') setState(() => _handle = me.handle);
    }, onError: (Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Card(
      key: const ValueKey('you-feed-settings'),
      margin: EdgeInsets.zero,
      child: Column(
        children: [
          if (_handle case final handle?)
            ListTile(
              key: const ValueKey('you-profile'),
              leading: Icon(LucideIcons.circleUserRound, color: t.accentStrong),
              title: Text(context.t(S.yourProfile)),
              subtitle: Text(handle, style: TextStyle(color: t.text2)),
              trailing: Icon(LucideIcons.chevronRight, color: t.text3),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ProfileScreen(
                    core: widget.vault.core,
                    handle: handle,
                    onMira: () => widget.vault.mira.open(),
                  ),
                ),
              ),
            ),
          SwitchListTile.adaptive(
            key: const ValueKey('you-private-moments'),
            title: Text(context.t(S.privateMomentsFeed)),
            value: _privateMoments ?? true,
            onChanged: _privateMoments == null
                ? null
                : (on) async {
                    setState(() => _privateMoments = on);
                    await widget.vault.core.setPrivateMomentsOn(on);
                  },
          ),
          SwitchListTile.adaptive(
            key: const ValueKey('you-share-checkins-row'),
            title: Text(context.t(S.shareCheckinsRow)),
            value: widget.prefs.shareCheckinsRow,
            onChanged: (on) => widget.prefs.setShareCheckinsRow(on),
          ),
        ],
      ),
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
