// Recently deleted (ADR-0028, decision 4): 30 days to change one's mind,
// then the core removes the item and the app its file. Deleting from here
// is final and asked once.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'item_tile.dart';
import 'ui.dart';
import 'workspace.dart';

class DeletedScreen extends StatefulWidget {
  const DeletedScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<DeletedScreen> createState() => _DeletedScreenState();
}

class _DeletedScreenState extends State<DeletedScreen> {
  List<ShelfItem>? _items;
  var _loadSerial = 0;

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final serial = ++_loadSerial;
    final items = await widget.workspace.core.deleted();
    if (mounted && serial == _loadSerial) setState(() => _items = items);
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final w = widget.workspace;
    final t = DutivaTokens.of(context);
    return LibraryScreen(
      title: context.t(LibraryShelf.recentlyDeleted),
      children: [
        Quiet(context.t(LibraryShelf.deletedIntro)),
        const SizedBox(height: Space.md),
        if (items == null)
          const Center(child: CircularProgressIndicator.adaptive())
        else if (items.isEmpty)
          const EmptyState(icon: LucideIcons.trash2, title: LibraryShelf.nothingDeleted)
        else
          for (final item in items)
            ItemRow(
              workspace: w,
              item: item,
              line: context.tf(LibraryShelf.removedOn, {
                'date': formatWhen(item.purgeAt ?? '', french: context.isFrench),
              }),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: ValueKey('restore-${item.id}'),
                    tooltip: context.t(LibraryShelf.restore),
                    icon: const Icon(LucideIcons.rotateCcw),
                    onPressed: () async {
                      try {
                        await w.restore(item.id);
                        Feel.commit();
                        if (context.mounted) say(context, context.t(LibraryShelf.restored));
                      } on Object catch (e) {
                        if (context.mounted) say(context, context.t(failureWords(e)));
                      }
                    },
                  ),
                  IconButton(
                    key: ValueKey('forever-${item.id}'),
                    tooltip: context.t(LibraryShelf.deleteForever),
                    color: t.neg,
                    icon: const Icon(LucideIcons.x),
                    onPressed: () async {
                      final yes = await confirm(
                        context,
                        title: context.t(LibraryShelf.deleteForever),
                        body: context.tf(LibraryShelf.deleteForeverBody, {'title': item.title}),
                        yes: context.t(LibraryShelf.deleteForever),
                        destructive: true,
                      );
                      if (!yes) return;
                      try {
                        await w.deleteForever(item.id);
                        Feel.commit();
                      } on Object catch (e) {
                        if (context.mounted) say(context, context.t(failureWords(e)));
                      }
                    },
                  ),
                ],
              ),
            ),
      ],
    );
  }
}
