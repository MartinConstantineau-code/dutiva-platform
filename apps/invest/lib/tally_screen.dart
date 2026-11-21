// Tally: what she proposed, waiting for the holder's yes, and the
// memories she may read. Talking with her comes in phase 4 of the plan
// (docs/plans/invest-native.md).

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'book.dart';
import 'memories_screen.dart';
import 'strings.dart';

class TallyScreen extends StatelessWidget {
  const TallyScreen({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final t = DutivaTokens.of(context);
        final waiting = book.waiting;
        return Scaffold(
          appBar: AppBar(title: Text(context.t(S.tallyTab))),
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.all(Space.lg),
                  children: [
                    Text(context.t(S.tallyIntro), style: TextStyle(color: t.text2)),
                    const SizedBox(height: Space.lg),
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
                    const SizedBox(height: Space.lg),
                    Text(
                      context.t(S.tallyChatComing),
                      style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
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
