// An item as the shelf shows it: a card with its thumbnail or its kind's
// icon (a grid), or a row with the words that matched (search, lists).

import 'dart:typed_data';

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'item_screen.dart';
import 'ui.dart';
import 'workspace.dart';

/// What a tile says under its title: the kind and the size.
String itemLine(BuildContext context, ShelfItem item) {
  final kind = context.t(LibraryShelf.kindOne[item.kind] ?? LibraryShelf.kindOne['other']!);
  return '$kind · ${formatBytes(item.size.toInt(), french: context.isFrench)}';
}

/// Opens an item's screen in this place's stack.
void openItem(BuildContext context, Workspace w, ShelfItem item) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => ItemScreen(workspace: w, itemId: item.id),
  ),
);

class ItemCover extends StatelessWidget {
  const ItemCover({super.key, required this.workspace, required this.item});
  final Workspace workspace;
  final ShelfItem item;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final icon = Center(child: Icon(kindIcon(item.kind), size: 32, color: t.text2));
    if (!item.hasThumbnail) return ColoredBox(color: t.raised, child: icon);
    return FutureBuilder<Uint8List?>(
      future: workspace.thumbnail(item),
      builder: (context, snap) => ColoredBox(
        color: t.raised,
        child: switch (snap.data) {
          final bytes? => Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true),
          null => icon,
        },
      ),
    );
  }
}

/// A card in the shelf's grid.
class ItemTile extends StatelessWidget {
  const ItemTile({super.key, required this.workspace, required this.item});
  final Workspace workspace;
  final ShelfItem item;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final text = Theme.of(context).textTheme;
    final through = item.leftOff?.fraction ?? 0;
    return Semantics(
      button: true,
      label: '${item.title}, ${itemLine(context, item)}',
      excludeSemantics: true,
      child: Material(
        color: t.panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.panel),
          side: BorderSide(color: t.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('item-${item.id}'),
          onTap: () => openItem(context, workspace, item),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ItemCover(workspace: workspace, item: item),
              ),
              if (through > 0)
                LinearProgressIndicator(
                  value: through,
                  minHeight: 3,
                  color: t.signal,
                  backgroundColor: t.line,
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.md, Space.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      itemLine(context, item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(color: t.text2),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A row in a list: the kind's cover, the title, and a line under it.
class ItemRow extends StatelessWidget {
  const ItemRow({super.key, required this.workspace, required this.item, this.line, this.trailing});
  final Workspace workspace;
  final ShelfItem item;
  final String? line;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return ListTile(
      key: ValueKey('row-${item.id}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.sm),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.control),
        child: SizedBox.square(
          dimension: 48,
          child: ItemCover(workspace: workspace, item: item),
        ),
      ),
      title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        line ?? itemLine(context, item),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: t.text2),
      ),
      trailing: trailing,
      onTap: trailing == null ? () => openItem(context, workspace, item) : null,
    );
  }
}

/// A grid of items that fits the window: two across on a phone, more as
/// it widens.
class ItemGrid extends StatelessWidget {
  const ItemGrid({super.key, required this.workspace, required this.items});
  final Workspace workspace;
  final List<ShelfItem> items;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: Space.lg),
    sliver: SliverGrid.builder(
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 220,
        mainAxisSpacing: Space.md,
        crossAxisSpacing: Space.md,
        childAspectRatio: 0.78,
      ),
      itemCount: items.length,
      itemBuilder: (context, i) => ItemTile(workspace: workspace, item: items[i]),
    ),
  );
}
