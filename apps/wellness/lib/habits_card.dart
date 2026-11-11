// Small kindnesses (the web's habits, on TodayEntryCard): their own quiet
// card below the check-in. Tick what you did; the rest does not count
// against you, and nothing here keeps a streak. On a low-battery day a
// habit's small version leads, and keeping it keeps the habit. Removing
// takes two taps. The rules (names, the small version, sync) live in the
// core's habits module.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'vault.dart';

class HabitsCard extends StatefulWidget {
  const HabitsCard({super.key, required this.vault});
  final Vault vault;

  @override
  State<HabitsCard> createState() => _HabitsCardState();
}

class _HabitsCardState extends State<HabitsCard> {
  final _name = TextEditingController();
  String? _armed;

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
    if (name.isEmpty) return;
    Feel.commit();
    _name.clear();
    await widget.vault.addHabit(name);
  }

  Future<void> _small(Habit h) => editHabitSmallVersion(context, widget.vault, h);

  @override
  Widget build(BuildContext context) {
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
                style: wellnessDisplay(size: 20, color: t.text),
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
              for (final h in habits) _row(context, h, low),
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
            child: Semantics(
              label: context.tf(h.done ? WellnessToday.habitUnmark : WellnessToday.habitMarkDone, {
                'name': h.name,
              }),
              checked: h.done,
              child: InkWell(
                key: ValueKey('habit-tick-${h.id}'),
                borderRadius: BorderRadius.circular(WellnessRadii.control),
                onTap: () {
                  Feel.selection();
                  widget.vault.setHabitDone(h.id, !h.done);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: WellnessSpace.sm),
                  child: Row(
                    children: [
                      Icon(
                        h.done ? LucideIcons.circleCheck : LucideIcons.circle,
                        size: 22,
                        color: h.done ? t.accentStrong : t.text3,
                      ),
                      const SizedBox(width: WellnessSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(small ?? h.name, style: TextStyle(color: t.text)),
                            if (small != null)
                              Text(
                                '${h.name} · ${context.t(WellnessGuide.smallCounts)}',
                                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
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
                await widget.vault.removeHabit(h.id);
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
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: Text(c.t(WellnessGuide.cancel)),
        ),
        FilledButton(
          key: const ValueKey('habit-small-save'),
          onPressed: () => Navigator.pop(c, true),
          child: Text(c.t(WellnessGuide.save)),
        ),
      ],
    ),
  );
  if (save == true) {
    Feel.commit();
    await vault.setHabitSmallVersion(h.id, text.text);
  }
  // After the dialog has finished closing.
  Future<void>.delayed(const Duration(seconds: 1), text.dispose);
}
