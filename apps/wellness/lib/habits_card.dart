// Small kindnesses (the web's habits, on TodayEntryCard): their own quiet
// card below the check-in. Tick what you did; the rest does not count
// against you, and nothing here keeps a streak. On a low-battery day a
// habit's small version leads, and keeping it keeps the habit. Removing
// takes two taps. The rules (names, the small version, sync) live in the
// core's habits module.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'failures.dart';
import 'sections.dart';
import 'strings.dart';
import 'sync_state_line.dart';
import 'vault.dart';

class HabitsCard extends StatefulWidget {
  const HabitsCard({super.key, required this.vault});
  final Vault vault;

  @override
  State<HabitsCard> createState() => _HabitsCardState();
}

class _HabitsCardState extends State<HabitsCard> with AutomaticKeepAliveClientMixin {
  final _name = TextEditingController();
  String? _armed;

  // Kept while Home scrolls it away, with a name half typed.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final name = _name.text.trim();
    // Enter in the field is the same as Add, so it holds to Add's rule:
    // nothing to add, or the preview, adds nothing.
    if (name.isEmpty || widget.vault.preview) return;
    Feel.commit();
    try {
      await widget.vault.addHabit(name);
      // Cleared once it is kept, so a refusal leaves the name to retry.
      if (_name.text.trim() == name) _name.clear();
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    }
  }

  /// A write that may be refused: said in a snack bar, never lost quietly.
  Future<void> _write(Future<void> Function() call) async {
    try {
      await call();
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    }
  }

  Future<void> _small(Habit h) => editHabitSmallVersion(context, widget.vault, h);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = WellnessTokens.of(context);
    final vault = widget.vault;
    final habits = vault.habits;
    final low = vault.today?.dayMode == 'low';
    return Card(
      key: const ValueKey('habits'),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                context.t(WellnessToday.habitsTitle),
                style: wellnessDisplay(size: 20, color: t.text1),
              ),
            ),
            const SizedBox(height: WellnessSpace.xs),
            Text(
              context.t(WellnessToday.habitsHint),
              style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall, height: 1.6),
            ),
            const SizedBox(height: WellnessSpace.md),
            if (habits.isEmpty)
              Text(context.t(WellnessToday.habitsEmpty), style: TextStyle(color: t.text2))
            else
              CappedList(
                count: habits.length,
                cap: 3,
                toggleKey: 'habits-cap',
                row: (i) => _row(context, habits[i], low),
                showAllLabel: () => cappedShowAll(context, habits.length),
                showFewerLabel: context.t(S.showFewer),
              ),
            const SizedBox(height: WellnessSpace.sm),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('habit-add-field'),
                    controller: _name,
                    maxLength: 200,
                    buildCounter: (
                      _, {
                      required currentLength,
                      required isFocused,
                      required maxLength,
                    }) => null,
                    textCapitalization: TextCapitalization.sentences,
                    onSubmitted: (_) => _add(),
                    decoration: InputDecoration(
                      hintText: context.t(WellnessToday.habitsAddPlaceholder),
                    ),
                  ),
                ),
                const SizedBox(width: WellnessSpace.sm),
                FilledButton(
                  key: const ValueKey('habit-add'),
                  onPressed: _name.text.trim().isEmpty || vault.preview ? null : _add,
                  child: Text(context.t(WellnessToday.habitsAdd)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, Habit h, bool low) {
    final t = WellnessTokens.of(context);
    final small = low ? h.smallVersion : null;
    return Padding(
      key: ValueKey('habit-${h.id}'),
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  label: context.tf(
                    h.done ? WellnessToday.habitUnmark : WellnessToday.habitMarkDone,
                    {'name': h.name},
                  ),
                  checked: h.done,
                  child: InkWell(
                    key: ValueKey('habit-tick-${h.id}'),
                    borderRadius: BorderRadius.circular(WellnessRadii.control),
                    onTap: () {
                      Feel.selection();
                      _write(() => widget.vault.setHabitDone(h.id, !h.done));
                    },
                    child: Container(
                      constraints: const BoxConstraints(minHeight: wellnessMinTarget),
                      padding: const EdgeInsets.symmetric(vertical: WellnessSpace.sm),
                      child: Row(
                        children: [
                          Icon(
                            h.done ? LucideIcons.circleCheck : LucideIcons.circle,
                            size: 22,
                            color: h.done ? t.signal : t.text3,
                          ),
                          const SizedBox(width: WellnessSpace.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(small ?? h.name, style: TextStyle(color: t.text1)),
                                if (small != null)
                                  Text(
                                    '${h.name} · ${context.t(WellnessGuide.smallCounts)}',
                                    style: TextStyle(
                                      color: t.text3,
                                      fontSize: WellnessTypeScale.label,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (h.habitSyncError != null || h.habitPendingSync)
                  Padding(
                    padding: const EdgeInsets.only(left: 34),
                    child: SyncStateLine(
                      stateKey: ValueKey('habit-sync-state-${h.id}'),
                      pendingSync: h.habitPendingSync,
                      syncError: h.habitSyncError,
                      conflictMessage: WellnessToday.habitSyncConflict,
                      refusedMessage: WellnessToday.habitSyncRefused,
                    ),
                  ),
                if (h.tickSyncError != null || h.tickPendingSync)
                  Padding(
                    padding: const EdgeInsets.only(left: 34),
                    child: SyncStateLine(
                      stateKey: ValueKey('habit-tick-sync-state-${h.id}'),
                      pendingSync: h.tickPendingSync,
                      syncError: h.tickSyncError,
                      conflictMessage: WellnessToday.habitTickSyncConflict,
                      refusedMessage: WellnessToday.habitTickSyncRefused,
                    ),
                  ),
              ],
            ),
          ),
          if (widget.vault.hasModes)
            IconButton(
              key: ValueKey('habit-small-${h.id}'),
              tooltip: '${context.t(WellnessGuide.smallVersion)}: ${h.name}',
              icon: Icon(LucideIcons.batteryLow, size: 18, color: t.text3),
              onPressed: () => _small(h),
            ),
          if (_armed == h.id)
            TextButton(
              key: ValueKey('habit-remove-confirm-${h.id}'),
              style: TextButton.styleFrom(foregroundColor: t.clay),
              onPressed: () async {
                Feel.warning();
                setState(() => _armed = null);
                await _write(() => widget.vault.removeHabit(h.id));
              },
              child: Text(context.t(WellnessToday.habitRemoveConfirm)),
            )
          else
            IconButton(
              key: ValueKey('habit-remove-${h.id}'),
              tooltip: context.tf(WellnessToday.habitRemove, {'name': h.name}),
              icon: Icon(LucideIcons.x, size: 18, color: t.text3),
              onPressed: () => setState(() => _armed = h.id),
            ),
        ],
      ),
    );
  }
}

/// Asks for a habit's low-battery version and saves it (empty clears it).
Future<void> editHabitSmallVersion(BuildContext context, Vault vault, Habit h) async {
  final text = TextEditingController(text: h.smallVersion ?? '');
  final save = await showAdaptiveDialog<bool>(
    context: context,
    animationStyle: motionStyle(context),
    builder: (c) => AlertDialog.adaptive(
      title: Text(c.t(WellnessGuide.smallVersion)),
      content: Material(
        type: MaterialType.transparency,
        child: TextField(
          key: const ValueKey('habit-small-field'),
          controller: text,
          autofocus: true,
          maxLength: 200,
          decoration: InputDecoration(hintText: c.t(WellnessGuide.smallPlaceholderHabit)),
        ),
      ),
      actions: [
        adaptiveAction(
          c,
          onPressed: () => Navigator.pop(c, false),
          child: Text(c.t(WellnessGuide.cancel)),
        ),
        adaptiveAction(
          c,
          key: const ValueKey('habit-small-save'),
          primary: true,
          onPressed: () => Navigator.pop(c, true),
          child: Text(c.t(WellnessGuide.save)),
        ),
      ],
    ),
  );
  if (save == true) {
    Feel.commit();
    try {
      await vault.setHabitSmallVersion(h.id, text.text);
    } on Failure catch (f) {
      if (context.mounted) showFailure(context, f);
    }
  }
  // After the dialog has finished closing.
  Future<void>.delayed(const Duration(seconds: 1), text.dispose);
}
