// One item: open it (or why this device can't), save a copy, its details,
// its own fields to edit, its collections, and deleting it to Recently
// deleted with a way back.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'item_tile.dart';
import 'ui.dart';
import 'viewer.dart';
import 'workspace.dart';

class ItemScreen extends StatefulWidget {
  const ItemScreen({super.key, required this.workspace, required this.itemId});
  final Workspace workspace;
  final String itemId;

  @override
  State<ItemScreen> createState() => _ItemScreenState();
}

class _ItemScreenState extends State<ItemScreen> {
  ShelfItem? _item;
  bool _saving = false;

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
    final item = await widget.workspace.core.item(widget.itemId);
    if (mounted) setState(() => _item = item);
  }

  Future<void> _open(ShelfItem item) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ViewerScreen(workspace: widget.workspace, item: item),
      ),
    );
    await _load();
  }

  Future<void> _saveCopy(ShelfItem item) async {
    setState(() => _saving = true);
    try {
      final saved = await widget.workspace.saveCopy(item);
      if (saved && mounted) say(context, context.t(LibraryShelf.copySaved));
    } on Object catch (e) {
      if (mounted) say(context, context.t(failureWords(e)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _movePlace(ShelfItem item, String place) async {
    setState(() => _saving = true);
    try {
      await widget.workspace.setPlace(item, place);
      if (mounted) {
        Feel.commit();
        say(context, context.t(LibraryShelf.movedPlace));
      }
    } on Object catch (e) {
      if (mounted) say(context, context.t(failureWords(e)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _restore(ShelfItem item) async {
    try {
      await widget.workspace.restore(item.id);
      Feel.commit();
      if (mounted) say(context, context.t(LibraryShelf.restored));
    } on Object catch (e) {
      if (mounted) say(context, context.t(failureWords(e)));
    }
  }

  Future<void> _delete(ShelfItem item) async {
    final w = widget.workspace;
    try {
      await w.delete(item);
    } on Object catch (e) {
      if (mounted) say(context, context.t(failureWords(e)));
      return;
    }
    if (!mounted) return;
    Feel.commit();
    final messenger = ScaffoldMessenger.of(context);
    final undo = context.t(LibraryShelf.undo);
    final words = context.t(LibraryShelf.deleted);
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(words),
          // It goes on its own, as a short word does; Recently deleted keeps
          // the way back.
          persist: false,
          action: SnackBarAction(label: undo, onPressed: () => w.restore(item.id)),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    if (item == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator.adaptive()));
    }
    final t = DutivaTokens.of(context);
    final fr = context.isFrench;
    final text = Theme.of(context).textTheme;
    Widget fact(Msg label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(context.t(label), style: text.bodyMedium?.copyWith(color: t.text2)),
          ),
          Expanded(child: SelectableText(value)),
        ],
      ),
    );
    Widget moveButton(String key, String place, Msg label, IconData icon) => Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: OutlinedButton.icon(
        key: ValueKey(key),
        onPressed: _saving ? null : () => _movePlace(item, place),
        icon: Icon(icon),
        label: Text(context.t(label)),
      ),
    );

    if (item.deletedAt != null) {
      return LibraryScreen(
        title: item.title,
        children: [
          Container(
            decoration: card(context),
            padding: const EdgeInsets.all(Space.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.t(LibraryShelf.recentlyDeleted), style: text.titleMedium),
                const SizedBox(height: Space.xs),
                Quiet(context.t(LibraryShelf.deleted)),
                const SizedBox(height: Space.md),
                FilledButton.icon(
                  key: const ValueKey('restore-deleted'),
                  onPressed: () => _restore(item),
                  icon: const Icon(LucideIcons.rotateCcw),
                  label: Text(context.t(LibraryShelf.restore)),
                ),
              ],
            ),
          ),
        ],
      );
    }
    return LibraryScreen(
      title: item.title,
      actions: [
        IconButton(
          key: const ValueKey('edit'),
          tooltip: context.t(LibraryShelf.edit),
          icon: const Icon(LucideIcons.pencil),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => EditScreen(workspace: widget.workspace, item: item),
            ),
          ),
        ),
      ],
      children: [
        // A cover, never taller than a third of a laptop window.
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 240),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Radii.panel),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: ItemCover(workspace: widget.workspace, item: item),
            ),
          ),
        ),
        const SizedBox(height: Space.lg),
        if (item.playable)
          FilledButton.icon(
            key: const ValueKey('open'),
            onPressed: () => _open(item),
            icon: Icon(kindIcon(item.kind)),
            label: Text(context.t(LibraryShelf.open)),
          )
        else
          Container(
            key: const ValueKey('cant-open'),
            decoration: card(context),
            padding: const EdgeInsets.all(Space.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.t(LibraryShelf.cantOpen), style: text.titleMedium),
                const SizedBox(height: Space.xs),
                Quiet(context.t(LibraryShelf.cantOpenBody)),
              ],
            ),
          ),
        const SizedBox(height: Space.sm),
        OutlinedButton.icon(
          key: const ValueKey('save-copy'),
          onPressed: _saving ? null : () => _saveCopy(item),
          icon: _saving
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                )
              : const Icon(LucideIcons.download),
          label: Text(context.t(LibraryShelf.saveCopy)),
        ),
        // Where this item is kept (ADR-0028, decisions 7 and 14). Dutiva
        // sync is offered only after this device's hosted activation; moving
        // back remains visible if a synced item is already here.
        if (widget.workspace.hostedActive) ...[
          const SizedBox(height: Space.sm),
          if (item.place != 'synced')
            moveButton('move-synced', 'synced', LibraryShelf.moveToSynced, LucideIcons.cloud),
          if (widget.workspace.own != null && item.place != 'own')
            moveButton('move-own', 'own', LibraryShelf.moveToOwn, LucideIcons.server),
          if (item.place != 'device')
            moveButton('move-device', 'device', LibraryShelf.moveToDevice, LucideIcons.hardDrive),
        ] else if (item.place == 'synced') ...[
          const SizedBox(height: Space.sm),
          // Hosted activation can be interrupted after an item is synced.
          // Taking it home must never depend on first detouring through the
          // person's separate server.
          moveButton('move-device', 'device', LibraryShelf.moveToDevice, LucideIcons.hardDrive),
          if (widget.workspace.own != null)
            moveButton('move-own', 'own', LibraryShelf.moveToOwn, LucideIcons.server),
        ] else if (widget.workspace.own != null) ...[
          const SizedBox(height: Space.sm),
          moveButton(
            'move-place',
            item.place == 'own' ? 'device' : 'own',
            item.place == 'own' ? LibraryShelf.moveToDevice : LibraryShelf.moveToOwn,
            item.place == 'own' ? LucideIcons.hardDrive : LucideIcons.server,
          ),
        ],
        const SizedBox(height: Space.xl),
        Text(context.t(LibraryShelf.details), style: text.titleMedium),
        const SizedBox(height: Space.sm),
        if (item.author case final a?) fact(LibraryShelf.author, a),
        fact(LibraryShelf.type, context.t(LibraryShelf.kindOne[item.kind]!)),
        fact(LibraryShelf.file, item.fileName),
        fact(LibraryShelf.size, formatBytes(item.size.toInt(), french: fr)),
        if (item.pages case final p?) fact(LibraryShelf.pages, '$p'),
        fact(LibraryShelf.added, formatWhen(item.addedAt, french: fr)),
        fact(
          LibraryShelf.kept,
          context.t(switch (item.place) {
            'own' => LibraryShelf.keptOwn,
            'synced' => LibraryShelf.keptSynced,
            _ => LibraryShelf.keptDevice,
          }),
        ),
        if (item.leftOff case final l? when l.fraction > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: MeasureBar(
              label: context.t(LibraryShelf.leftOff),
              value: context.tf(LibraryShelf.percentThrough, {
                'n': '${(l.fraction * 100).round()}',
              }),
              fraction: l.fraction,
              minHeight: 4,
            ),
          ),
        if (item.tags.isNotEmpty) fact(LibraryShelf.tags, item.tags.join(', ')),
        if (item.notes.isNotEmpty) fact(LibraryShelf.notes, item.notes),
        if (widget.workspace.collections.isNotEmpty) ...[
          const SizedBox(height: Space.xl),
          Text(context.t(LibraryShelf.inCollections), style: text.titleMedium),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final c in widget.workspace.collections)
                FilterChip(
                  key: ValueKey('in-${c.id}'),
                  label: Text(c.name),
                  selected: item.collections.contains(c.id),
                  onSelected: (on) async {
                    Feel.selection();
                    try {
                      await widget.workspace.setInCollection(item, c.id, on);
                    } on Object catch (e) {
                      if (context.mounted) say(context, context.t(failureWords(e)));
                    }
                  },
                ),
            ],
          ),
        ],
        const SizedBox(height: Space.xl),
        TextButton.icon(
          key: const ValueKey('delete'),
          style: TextButton.styleFrom(foregroundColor: t.neg),
          onPressed: () => _delete(item),
          icon: const Icon(LucideIcons.trash2),
          label: Text(context.t(LibraryShelf.delete)),
        ),
      ],
    );
  }
}

/// An item's own fields: title, author, tags, notes. The rules (blank,
/// too long, too many tags) are the core's; their words show here.
class EditScreen extends StatefulWidget {
  const EditScreen({super.key, required this.workspace, required this.item});
  final Workspace workspace;
  final ShelfItem item;

  @override
  State<EditScreen> createState() => _EditScreenState();
}

class _EditScreenState extends State<EditScreen> {
  late final _title = TextEditingController(text: widget.item.title);
  late final _author = TextEditingController(text: widget.item.author ?? '');
  late final _tags = TextEditingController(text: widget.item.tags.join(', '));
  late final _notes = TextEditingController(text: widget.item.notes);
  Msg? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_title, _author, _tags, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.workspace.update(
        widget.item,
        ShelfEdit(
          title: _title.text,
          tags: _tags.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList(),
          notes: _notes.text,
          author: _author.text,
        ),
      );
      if (!mounted) return;
      Feel.commit();
      say(context, context.t(LibraryCommon.saved));
      Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) setState(() => _error = failureWords(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    InputDecoration label(Msg m, [Msg? hint]) =>
        InputDecoration(labelText: context.t(m), helperText: hint == null ? null : context.t(hint));
    return LibraryScreen(
      title: context.t(LibraryShelf.edit),
      children: [
        TextField(
          key: const ValueKey('edit-title'),
          controller: _title,
          decoration: label(LibraryShelf.title),
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('edit-author'),
          controller: _author,
          decoration: label(LibraryShelf.author),
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('edit-tags'),
          controller: _tags,
          decoration: label(LibraryShelf.tags, LibraryShelf.tagsHint),
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('edit-notes'),
          controller: _notes,
          decoration: label(LibraryShelf.notes),
          minLines: 3,
          maxLines: 8,
        ),
        if (_error case final e?) ...[
          const SizedBox(height: Space.md),
          Semantics(
            liveRegion: true,
            child: Text(context.t(e), style: TextStyle(color: t.neg)),
          ),
        ],
        const SizedBox(height: Space.lg),
        FilledButton(
          key: const ValueKey('edit-save'),
          onPressed: _busy ? null : _save,
          child: Text(context.t(LibraryCommon.save)),
        ),
      ],
    );
  }
}
