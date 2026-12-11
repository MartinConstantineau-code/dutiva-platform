// Memories: what the holder keeps for Tally, and what Tally proposed.
// The core holds every rule (docs/specs/memory-record.md); this screen
// shows the record and asks for the holder's choices.

import 'dart:async';

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'book.dart';
import 'carry_screens.dart';
import 'failures.dart';
import 'strings.dart';

/// A kind in the holder's language; an unknown one reads as itself.
Msg kindLabel(String kind) => S.memoryKinds[kind] ?? S.otherMemoryKinds[kind] ?? Msg(kind, kind);

/// Who wrote a memory. A copy the member carried in from another app reads
/// like any memory they kept: no origin line (ADR-0002, answered
/// question 1).
Msg sourceLabel(String source) => switch (source) {
  'model_proposed' => S.sourceTally,
  _ => S.sourceManual,
};

class MemoriesScreen extends StatefulWidget {
  const MemoriesScreen({super.key, required this.book});
  final Book book;

  @override
  State<MemoriesScreen> createState() => _MemoriesScreenState();
}

class _MemoriesScreenState extends State<MemoriesScreen> {
  /// Removed on screen, waiting for the Undo notice to close.
  final _leaving = <String>{};

  Book get book => widget.book;

  Future<void> _edit(Memory? memory) async {
    final removed = await showMemorySheet(context, book, memory);
    if (removed != null && mounted) _remove(removed);
  }

  /// Removal is undoable, as on the web: the memory leaves the screen at
  /// once and is deleted only once the notice closes without Undo.
  void _remove(Memory m) {
    Feel.commit();
    setState(() => _leaving.add(m.id));
    final messenger = ScaffoldMessenger.of(context);
    final locale = Localizations.localeOf(context);
    final name = m.text.length > 40 ? '${m.text.substring(0, 40)}…' : m.text;
    final notice = messenger.showSnackBar(
      SnackBar(
        content: Text(S.removed.of(locale).replaceAll('{name}', name)),
        action: SnackBarAction(label: S.undo.of(locale), onPressed: () {}),
        // A notice with an action would otherwise stay until dismissed,
        // leaving the memory hidden but never deleted.
        persist: false,
      ),
    );
    unawaited(
      notice.closed.then((reason) async {
        if (reason != SnackBarClosedReason.action) {
          try {
            await book.forgetMemory(m.id);
          } on Failure {
            // Already gone elsewhere: the reload shows the truth.
          }
        }
        if (mounted) setState(() => _leaving.remove(m.id));
      }),
    );
  }

  Future<void> _revokeAll() async {
    final ok = await confirm(
      context,
      title: context.t(S.revokeAll),
      body: context.t(S.revokeAllBody),
      confirmLabel: context.t(S.revokeAll),
      cancelLabel: context.t(S.cancel),
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final done = context.t(S.revokeAllDone);
    await book.revokeAllMemoryConsent();
    messenger.showSnackBar(SnackBar(content: Text(done)));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final t = DutivaTokens.of(context);
        bool shown(Memory m) => !_leaving.contains(m.id);
        final due = book.memoriesDue.where(shown).toList();
        final drafts = book.memoryDrafts.where(shown).toList();
        final kept = book.memoriesKept.where(shown).toList();
        return DutivaPage(
          title: context.t(S.memories),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _edit(null),
            icon: const Icon(LucideIcons.plus),
            label: Text(context.t(S.addMemory)),
          ),
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, 96),
          children: [
            Text(
              context.t(S.memoriesHint),
              style: TextStyle(color: t.text3, fontSize: TypeScale.label),
            ),
            const SizedBox(height: Space.lg),
            if (due.isNotEmpty)
              _Section(
                title: S.stillTrueTitle,
                children: [for (final m in due) _ReviewCard(book: book, memory: m)],
              ),
            if (drafts.isNotEmpty)
              _Section(
                title: S.memoriesWaiting,
                children: [for (final m in drafts) _DraftCard(book: book, memory: m)],
              ),
            if (kept.isEmpty && drafts.isEmpty && due.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.xl),
                child: Text(context.t(S.noMemories), style: TextStyle(color: t.text2)),
              ),
            for (final m in kept)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                // Swipe a memory away, as native lists allow; Undo
                // still follows.
                child: Dismissible(
                  key: ValueKey('memory-${m.id}'),
                  direction: DismissDirection.endToStart,
                  background: _SwipeBackground(),
                  onDismissed: (_) => _remove(m),
                  child: _MemoryTile(memory: m, preview: book.preview, onTap: () => _edit(m)),
                ),
              ),
            if (kept.any((m) => m.assistantMayRead))
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _revokeAll,
                  icon: const Icon(LucideIcons.eyeOff, size: 16),
                  label: Text(context.t(S.revokeAll)),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});
  final Msg title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.t(title),
            style: TextStyle(
              color: t.text3,
              fontSize: TypeScale.label,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: Space.sm),
          for (final c in children)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: c,
            ),
        ],
      ),
    );
  }
}

/// A small outlined label: chips, not banners (Invest BRAND.md).
class _Chip extends StatelessWidget {
  const _Chip(this.label, {this.icon});
  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: t.lineStrong),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: t.text2),
            const SizedBox(width: Space.xs),
          ],
          Text(
            label,
            style: TextStyle(color: t.text2, fontSize: TypeScale.labelSmall),
          ),
        ],
      ),
    );
  }
}

List<Widget> _chips(BuildContext context, Memory m) => [
  _Chip(context.t(kindLabel(m.kind))),
  _Chip(context.t(sourceLabel(m.source))),
  if (m.subjectRef != null) _Chip(m.subjectRef!),
  if (m.deviceOnly) _Chip(context.t(S.onThisDevice), icon: LucideIcons.smartphone),
  if (!m.deviceOnly && m.syncState == 'pending')
    _Chip(context.t(S.syncPending), icon: LucideIcons.clock),
  if (!m.deviceOnly && m.syncState == 'rejected')
    _Chip(context.t(S.syncRejected), icon: LucideIcons.triangleAlert),
  if (!m.deviceOnly && m.syncState == 'held')
    _Chip(context.t(S.syncHeld), icon: LucideIcons.triangleAlert),
];

class _MemoryTile extends StatelessWidget {
  const _MemoryTile({required this.memory, required this.preview, required this.onTap});
  final Memory memory;

  /// The preview book never syncs, so a waiting-to-sync mark would never clear.
  final bool preview;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final m = memory;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Space.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m.text),
                    const SizedBox(height: Space.xs),
                    Wrap(spacing: Space.xs, runSpacing: Space.xs, children: _chips(context, m)),
                  ],
                ),
              ),
              if (!m.assistantMayRead)
                Tooltip(
                  message: context.t(S.notReadable),
                  child: Padding(
                    padding: const EdgeInsets.only(left: Space.sm),
                    child: Icon(LucideIcons.eyeOff, size: 16, color: t.text3),
                  ),
                ),
              if (m.pendingSync && !preview)
                Tooltip(
                  message: context.t(S.syncPending),
                  child: Padding(
                    padding: const EdgeInsets.only(left: Space.sm),
                    child: Icon(LucideIcons.clock, size: 16, color: t.status('pending')),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DraftCard extends StatelessWidget {
  const _DraftCard({required this.book, required this.memory});
  final Book book;
  final Memory memory;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(memory.text),
            const SizedBox(height: Space.xs),
            Wrap(spacing: Space.xs, runSpacing: Space.xs, children: _chips(context, memory)),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.xs,
              children: [
                FilledButton(
                  onPressed: () {
                    Feel.commit();
                    book.confirmMemory(memory.id);
                  },
                  child: Text(context.t(S.accept)),
                ),
                TextButton(
                  onPressed: () => book.declineMemory(memory.id),
                  child: Text(context.t(S.decline)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.book, required this.memory});
  final Book book;
  final Memory memory;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(memory.text),
            const SizedBox(height: Space.xs),
            Wrap(spacing: Space.xs, runSpacing: Space.xs, children: _chips(context, memory)),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.xs,
              children: [
                OutlinedButton(
                  onPressed: () => book.answerMemoryReview(memory.id, true),
                  child: Text(context.t(S.stillTrue)),
                ),
                TextButton(
                  onPressed: () => book.answerMemoryReview(memory.id, false),
                  child: Text(context.t(S.noLonger)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Adds a memory (`memory` null) or edits one: a bottom sheet on phones, a
/// dialog on wide windows. Returns the memory when the holder removed it,
/// so the screen can offer Undo.
Future<Memory?> showMemorySheet(BuildContext context, Book book, Memory? memory) {
  final form = _MemoryForm(book: book, memory: memory);
  if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
    return showDialog<Memory>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => Dialog(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: form),
      ),
    );
  }
  return showModalBottomSheet<Memory>(
    context: context,
    sheetAnimationStyle: motionStyle(context),
    // Above the tab bar, as a sheet covers the screen on the platform.
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    // The sheet's own context, so it rises with the keyboard. The form
    // scrolls its fields and keeps its buttons in view.
    // SafeArea keeps the buttons clear of the system's navigation bar when
    // the keyboard is closed.
    builder: (sheet) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
      child: SafeArea(top: false, child: form),
    ),
  );
}

class _MemoryForm extends StatefulWidget {
  const _MemoryForm({required this.book, required this.memory});
  final Book book;
  final Memory? memory;

  @override
  State<_MemoryForm> createState() => _MemoryFormState();
}

class _MemoryFormState extends State<_MemoryForm> {
  late final _text = TextEditingController(text: widget.memory?.text ?? '');
  late String _kind = widget.memory?.kind ?? 'fact';
  late bool _read = widget.memory?.assistantMayRead ?? true;
  late bool _device = widget.memory?.deviceOnly ?? false;
  Msg? _error;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _retrySync() async {
    final m = widget.memory;
    if (m == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.book.retryMemorySync(m.id);
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Failure catch (f) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = failureMessage(f);
        });
      }
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final book = widget.book;
    final m = widget.memory;
    try {
      if (m == null) {
        await book.remember(
          NewMemory(
            text: _text.text,
            kind: _kind,
            deviceOnly: _device,
            assistantMayRead: _read && !_device,
            imported: false,
          ),
        );
      } else {
        if (_text.text.trim() != m.text || _kind != m.kind) {
          await book.editMemory(m.id, _text.text, _kind);
        }
        if (_device != m.deviceOnly) {
          await book.setMemoryDeviceOnly(m.id, _device);
        } else if (!_device && _read != m.assistantMayRead) {
          await book.setMemoryConsent(m.id, _read);
        }
      }
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Failure catch (f) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = failureMessage(f);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final m = widget.memory;
    final kinds = {...S.memoryKinds.keys, if (m != null) m.kind};
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The fields scroll; the buttons below stay in view, keyboard or not.
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    context.t(m == null ? S.addMemory : S.editMemory),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: Space.lg),
                  TextField(
                    controller: _text,
                    enabled: !_busy,
                    autofocus: m == null,
                    minLines: 2,
                    maxLines: 5,
                    maxLength: 4000,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: context.t(S.memoryInput),
                      hintText: context.t(S.memoryExample),
                      errorText: _error == null ? null : context.t(_error!),
                    ),
                  ),
                  const SizedBox(height: Space.sm),
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.xs,
                    children: [
                      for (final k in kinds)
                        ChoiceChip(
                          label: Text(context.t(kindLabel(k))),
                          selected: _kind == k,
                          onSelected: _busy
                              ? null
                              : (_) {
                                  Feel.selection();
                                  setState(() => _kind = k);
                                },
                        ),
                    ],
                  ),
                  if (m != null && (m.syncState == 'held' || m.syncState == 'rejected')) ...[
                    Text(
                      context.t(m.syncState == 'held' ? S.syncHeld : S.syncRejected),
                      style: TextStyle(color: t.text2, fontSize: TypeScale.label),
                    ),
                    const SizedBox(height: Space.xs),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _retrySync,
                      icon: const Icon(LucideIcons.refreshCw, size: 16),
                      label: Text(context.t(S.syncRetry)),
                    ),
                    const SizedBox(height: Space.md),
                  ] else
                    const SizedBox(height: Space.md),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(context.t(S.tallyMayRead)),
                    subtitle: Text(
                      context.t(S.tallyMayReadHint),
                      style: TextStyle(color: t.text3, fontSize: TypeScale.label),
                    ),
                    value: _read && !_device,
                    onChanged: _busy || _device || (m != null && !m.confirmed)
                        ? null
                        : (v) => setState(() => _read = v),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(context.t(S.deviceOnly)),
                    subtitle: Text(
                      context.t(S.deviceOnlyHint),
                      style: TextStyle(color: t.text3, fontSize: TypeScale.label),
                    ),
                    value: _device,
                    onChanged: _busy ? null : (v) => setState(() => _device = v),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Space.md),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: Space.sm,
            runSpacing: Space.xs,
            children: [
              // A memory kept on this device only never leaves it, and a
              // draft is not the holder's yet (the core refuses both).
              if (m != null && m.confirmed && !m.deviceOnly)
                TextButton.icon(
                  key: ValueKey('memory-send-${m.id}'),
                  onPressed: _busy ? null : () => showCarrySheet(context, widget.book, m),
                  icon: const Icon(LucideIcons.send, size: 16),
                  label: Text(context.t(CarryText.send)),
                ),
              if (m != null)
                TextButton.icon(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(m),
                  style: TextButton.styleFrom(foregroundColor: t.neg),
                  icon: const Icon(LucideIcons.trash2, size: 16),
                  label: Text(context.t(S.removeMemory)),
                ),
              TextButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: Text(context.t(S.cancel)),
              ),
              FilledButton(onPressed: _busy ? null : _save, child: Text(context.t(S.saveMemory))),
            ],
          ),
        ],
      ),
    );
  }
}

/// What shows under a memory as it is swiped away.
class _SwipeBackground extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Container(
      alignment: AlignmentDirectional.centerEnd,
      padding: const EdgeInsets.symmetric(horizontal: Space.xl),
      decoration: BoxDecoration(color: t.neg, borderRadius: BorderRadius.circular(Radii.panel)),
      child: Icon(LucideIcons.trash2, color: t.onFill),
    );
  }
}
