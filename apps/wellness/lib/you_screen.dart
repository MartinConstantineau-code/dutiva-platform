// You: the member's own corner, as on the web: what Mira knows, the field
// guide, Your record, the library, preferences (the Sunday letter among
// them), Your data, the account.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'guide_screen.dart';
import 'june_debug_screen.dart';
import 'library_screen.dart';
import 'memories_screen.dart';
import 'record_screen.dart';
import 'your_data.dart';
import 'settings.dart';
import 'strings.dart';
import 'vault.dart';

class YouScreen extends StatelessWidget {
  const YouScreen({super.key, required this.vault});
  final Vault vault;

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
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        minTileHeight: 72,
                        contentPadding: const EdgeInsets.symmetric(horizontal: WellnessSpace.lg),
                        leading: Icon(LucideIcons.leaf, color: t.accentStrong),
                        title: Text(context.t(WellnessMemoryText.whatMiraKnows)),
                        subtitle: vault.waiting == 0
                            ? null
                            : Text(
                                context.tf(S.waiting, {'n': '${vault.waiting}'}),
                                style: TextStyle(color: t.accentStrong),
                              ),
                        trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => MemoriesScreen(vault: vault)),
                        ),
                      ),
                    ),
                    const SizedBox(height: WellnessSpace.md),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        key: const ValueKey('you-guide'),
                        minTileHeight: 72,
                        contentPadding: const EdgeInsets.symmetric(horizontal: WellnessSpace.lg),
                        leading: Icon(LucideIcons.bookOpen, color: t.accentStrong),
                        title: Text(context.t(WellnessGuide.title)),
                        subtitle: Text(
                          context.t(guideCountLine(vault.guide.lines)),
                          style: TextStyle(color: t.text2),
                        ),
                        trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                        onTap: () => Navigator.of(
                          context,
                        ).push(MaterialPageRoute<void>(builder: (_) => GuideScreen(vault: vault))),
                      ),
                    ),
                    const SizedBox(height: WellnessSpace.md),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        key: const ValueKey('you-record'),
                        minTileHeight: 72,
                        contentPadding: const EdgeInsets.symmetric(horizontal: WellnessSpace.lg),
                        leading: Icon(LucideIcons.clipboardList, color: t.accentStrong),
                        title: Text(context.t(WellnessRecord.title)),
                        trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                        onTap: () => openRecord(context, vault),
                      ),
                    ),
                    const SizedBox(height: WellnessSpace.md),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        key: const ValueKey('you-library'),
                        minTileHeight: 72,
                        contentPadding: const EdgeInsets.symmetric(horizontal: WellnessSpace.lg),
                        leading: Icon(LucideIcons.library, color: t.accentStrong),
                        title: Text(context.t(WellnessLibrary.title)),
                        trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => LibraryScreen(vault: vault)),
                        ),
                      ),
                    ),
                    const SizedBox(height: WellnessSpace.xl),
                    PreferenceControls(prefs: prefs),
                    if (!vault.preview) LetterSwitch(prefs: prefs),
                    VoiceRepliesSwitch(prefs: prefs, speech: vault.speech),
                    if (!vault.preview) LockSwitch(prefs: prefs),
                    if (!vault.preview) BackgroundSyncSwitch(prefs: prefs),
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
