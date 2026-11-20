// The library and the Knowledge Centre, offered the same way wherever
// reading helps (ADR-0010): after Home's end, on Journey's shelves, under
// the rooms in Circles and beside the notes in Listeners. One card, two
// doors: short reads and practices for today, and plain-word topics from
// named sources. Never shown in the preview, which has no shelf.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'knowledge_screen.dart';
import 'library_screen.dart';
import 'strings.dart';
import 'vault.dart';

/// The Knowledge Centre's mark, the same on every door to it.
const knowledgeIcon = LucideIcons.lightbulb;

/// The library's mark, the same on every door to it.
const libraryIcon = LucideIcons.library;

class LearnLinks extends StatelessWidget {
  const LearnLinks({super.key, required this.vault, this.id = 'learn'});
  final Vault vault;

  /// Key prefix, where a screen shows more than one.
  final String id;

  @override
  Widget build(BuildContext context) {
    if (vault.preview) return const SizedBox.shrink();
    final t = WellnessTokens.of(context);
    void open(Widget screen) =>
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    Widget door(String key, IconData icon, Msg title, Msg hint, Widget Function() screen) =>
        ListTile(
          key: ValueKey('$id-$key'),
          minTileHeight: 60,
          contentPadding: const EdgeInsets.symmetric(horizontal: WellnessSpace.lg),
          leading: CircleAvatar(
            radius: 18,
            backgroundColor: t.accentSoft,
            child: Icon(icon, size: 16, color: t.accentStrong),
          ),
          title: Text(context.t(title)),
          subtitle: Text(context.t(hint), style: TextStyle(color: t.text2)),
          trailing: Icon(LucideIcons.chevronRight, size: 16, color: t.text3),
          onTap: () => open(screen()),
        );
    return Card(
      key: ValueKey(id),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              WellnessSpace.lg,
              WellnessSpace.lg,
              WellnessSpace.lg,
              WellnessSpace.xs,
            ),
            child: Text(context.t(S.learnTitle), style: Theme.of(context).textTheme.titleLarge),
          ),
          door(
            'library',
            libraryIcon,
            WellnessLibrary.title,
            S.learnLibrary,
            () => LibraryScreen(vault: vault),
          ),
          Divider(
            height: 1,
            indent: WellnessSpace.lg,
            endIndent: WellnessSpace.lg,
            color: t.border,
          ),
          door(
            'knowledge',
            knowledgeIcon,
            WellnessKnowledge.title,
            S.learnKnowledge,
            () => KnowledgeCentreScreen(vault: vault),
          ),
          const SizedBox(height: WellnessSpace.sm),
        ],
      ),
    );
  }
}
