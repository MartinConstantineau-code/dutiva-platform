// You: the holder's own corner, as on the web app (memories, preferences,
// account), shown as a tab with native list rows that drill in.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'book.dart';
import 'memories_screen.dart';
import 'settings.dart';
import 'strings.dart';

class YouScreen extends StatelessWidget {
  const YouScreen({super.key, required this.book});
  final Book book;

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
        final waiting = book.memoryDrafts.length + book.memoriesDue.length;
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
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        minTileHeight: 64,
                        leading: Icon(LucideIcons.bookmark, color: t.signal),
                        title: Text(context.t(S.memories)),
                        subtitle: waiting == 0
                            ? null
                            : Text(
                                context.tf(S.memoriesWaitingCount, {'n': '$waiting'}),
                                style: TextStyle(color: t.status('pending')),
                              ),
                        trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                        onTap: () => Navigator.of(
                          context,
                        ).push(MaterialPageRoute<void>(builder: (_) => MemoriesScreen(book: book))),
                      ),
                    ),
                    const SizedBox(height: Space.xl),
                    PreferenceControls(prefs: prefs),
                    if (!book.preview) LockSwitch(prefs: prefs),
                    if (!book.preview) BackgroundSyncSwitch(prefs: prefs),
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
