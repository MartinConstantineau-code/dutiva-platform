// Collections hold items of any kind (ADR-0028, decision 4). Making,
// renaming and deleting one; deleting a collection keeps its items.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'item_tile.dart';
import 'ui.dart';
import 'workspace.dart';

class CollectionsScreen extends StatelessWidget {
  const CollectionsScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      final cs = workspace.collections;
      return LibraryPage(
        title: context.t(LibraryCommon.collections),
        floating: FloatingActionButton.extended(
          key: const ValueKey('new-collection'),
          onPressed: () => nameCollection(context, workspace, null),
          icon: const Icon(LucideIcons.folderPlus),
          label: Text(context.t(LibraryShelf.newCollection)),
        ),
        slivers: [
          if (cs.isEmpty)
            const SliverToBoxAdapter(
              child: EmptyState(
                icon: LucideIcons.folders,
                title: LibraryShelf.noCollectionsTitle,
                body: LibraryShelf.noCollectionsBody,
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: Space.sm),
              sliver: SliverList.builder(
                itemCount: cs.length,
                itemBuilder: (context, i) {
                  final c = cs[i];
                  final count = plural(c.items, LibraryCommon.itemOne, LibraryCommon.itemMany);
                  return ListTile(
                    key: ValueKey('collection-${c.id}'),
                    leading: const Icon(LucideIcons.folder),
                    title: Text(c.name),
                    subtitle: Text(context.tf(count, {'n': '${c.items}'})),
                    trailing: const Icon(LucideIcons.chevronRight),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CollectionScreen(workspace: workspace, collectionId: c.id),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      );
    },
  );
}

/// Names a new collection, or renames [current].
Future<void> nameCollection(BuildContext context, Workspace w, ShelfCollection? current) =>
    showAdaptiveDialog<void>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => _NameDialog(workspace: w, current: current),
    );

/// The name's field and its rule's words; it owns its field, so the field
/// outlives the dialog's closing animation.
class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.workspace, required this.current});
  final Workspace workspace;
  final ShelfCollection? current;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.current?.name ?? '');
  Msg? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await widget.workspace.saveCollection(widget.current?.id, _name.text);
      Feel.commit();
      if (mounted) Navigator.pop(context);
    } on Object catch (e) {
      if (mounted) setState(() => _error = failureWords(e));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog.adaptive(
    title: Text(
      context.t(widget.current == null ? LibraryShelf.newCollection : LibraryShelf.rename),
    ),
    content: TextField(
      key: const ValueKey('collection-name'),
      controller: _name,
      autofocus: true,
      decoration: InputDecoration(
        labelText: context.t(LibraryShelf.name),
        errorText: _error == null ? null : context.t(_error!),
      ),
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t(LibraryCommon.cancel)),
      ),
      FilledButton(
        key: const ValueKey('collection-save'),
        onPressed: _save,
        child: Text(context.t(LibraryCommon.save)),
      ),
    ],
  );
}

class CollectionScreen extends StatefulWidget {
  const CollectionScreen({super.key, required this.workspace, required this.collectionId});
  final Workspace workspace;
  final String collectionId;

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  List<ShelfItem> _items = const [];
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
    final items = await widget.workspace.core.items(ShelfFilter(collection: widget.collectionId));
    if (mounted && serial == _loadSerial) setState(() => _items = items);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final c = w.collections.where((c) => c.id == widget.collectionId).firstOrNull;
    if (c == null) return const Scaffold();
    return Scaffold(
      appBar: AppBar(
        title: Text(c.name),
        actions: [
          IconButton(
            key: const ValueKey('rename'),
            tooltip: context.t(LibraryShelf.rename),
            icon: const Icon(LucideIcons.pencil),
            onPressed: () => nameCollection(context, w, c),
          ),
          IconButton(
            key: const ValueKey('delete-collection'),
            tooltip: context.t(LibraryShelf.deleteCollection),
            icon: const Icon(LucideIcons.trash2),
            onPressed: () async {
              final yes = await confirm(
                context,
                title: context.t(LibraryShelf.deleteCollection),
                body: context.tf(LibraryShelf.deleteCollectionBody, {'name': c.name}),
                yes: context.t(LibraryShelf.delete),
                destructive: true,
              );
              if (!yes || !context.mounted) return;
              try {
                await w.deleteCollection(c.id);
                if (context.mounted) Navigator.of(context).pop();
              } on Object catch (e) {
                if (context.mounted) say(context, context.t(failureWords(e)));
              }
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ColumnSlivers(
          slivers: [
            const SliverPadding(padding: EdgeInsets.only(top: Space.md)),
            if (_items.isEmpty)
              const SliverToBoxAdapter(
                child: EmptyState(icon: LucideIcons.folder, title: LibraryShelf.emptyCollection),
              )
            else
              ItemGrid(workspace: w, items: _items),
          ],
        ),
      ),
    );
  }
}
