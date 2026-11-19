// The field guide's links (the web's links.ts): a line can point at one
// thing, a pause, an exercise, a path, a read, a habit or an item on Your
// record, and open it in one tap. The rules (which kinds, both parts or
// neither, a pair only in s5) live in the core.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/material.dart';

import 'adaptive.dart';
import 'habits_card.dart';
import 'library_screen.dart';
import 'pause_screen.dart';
import 'practices_screen.dart';
import 'record_screen.dart';
import 'vault.dart';

const _practices = ['breathe', 'box', 'ground', 'soften'];

final _cache = Expando<Map<String, Future<GuideCatalog>>>();

/// What a guide line can link to, loaded once per vault and language.
class GuideCatalog {
  const GuideCatalog({this.exercises = const [], this.paths = const [], this.reads = const []});
  final List<Exercise> exercises;
  final List<GrowthPath> paths;
  final List<LibraryRead> reads;

  static Future<GuideCatalog> of(Vault vault, String lang) =>
      (_cache[vault] ??= {}).putIfAbsent(lang, () => load(vault, lang));

  /// Each part fails quiet: an unreachable catalog only means fewer links.
  static Future<GuideCatalog> load(Vault vault, String lang) async {
    final core = vault.core;
    return GuideCatalog(
      exercises: await core.exercises().catchError((_) => <Exercise>[]),
      paths: await core.paths().then((p) => p.paths).catchError((_) => <GrowthPath>[]),
      reads: await core.libraryReads(lang).catchError((_) => <LibraryRead>[]),
    );
  }
}

/// What a link reads as, or null when its target is not here.
String? linkLabel(
  BuildContext context,
  GuideCatalog? cat,
  String type,
  String ref, {
  Vault? vault,
}) {
  final fr = context.isFrench;
  switch (type) {
    case 'habit':
      return vault?.habits.where((h) => h.id == ref).firstOrNull?.name;
    case 'record':
      return vault?.record.where((r) => r.id == ref).firstOrNull?.title;
    case 'practice':
      final t = WellnessPause.titles[ref];
      return t == null ? null : context.t(t);
    case 'exercise':
      final e = cat?.exercises.where((e) => e.slug == ref).firstOrNull;
      return e == null ? null : (fr ? e.titleFr : e.titleEn);
    case 'path':
      final p = cat?.paths.where((p) => p.slug == ref).firstOrNull;
      return p == null ? null : (fr ? p.titleFr : p.titleEn);
    case 'read':
      return cat?.reads.where((r) => r.slug == ref).firstOrNull?.title;
  }
  return null;
}

/// One tap from the line to what it names.
Future<void> openLink(
  BuildContext context,
  Vault vault,
  GuideCatalog? cat,
  String type,
  String ref,
) async {
  switch (type) {
    case 'habit':
      final h = vault.habits.where((h) => h.id == ref).firstOrNull;
      if (h == null) return;
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        showDragHandle: true,
        builder: (c) => _HabitSheet(vault: vault, habit: h),
      );
    case 'record':
      // As the web: Your record opens, at the item.
      await openRecord(context, vault, highlight: ref);
    case 'practice':
      await openPause(context, vault, practice: ref);
    case 'exercise':
      final e = cat?.exercises.where((e) => e.slug == ref).firstOrNull;
      if (e == null) return;
      final run = await vault.core.startExercise(e.id, byMira: false);
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ExerciseFlowScreen(vault: vault, exercise: e, runId: run),
        ),
      );
    case 'path':
      final p = cat?.paths.where((p) => p.slug == ref).firstOrNull;
      if (p == null) return;
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        showDragHandle: true,
        builder: (c) => _PathSheet(vault: vault, path: p),
      );
    case 'read':
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LibraryScreen(vault: vault, openRead: ref),
        ),
      );
  }
}

/// A linked habit: tick it for today, or give it a low-battery version.
class _HabitSheet extends StatelessWidget {
  const _HabitSheet({required this.vault, required this.habit});
  final Vault vault;
  final Habit habit;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(WellnessSpace.lg, 0, WellnessSpace.lg, WellnessSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(habit.name, style: wellnessDisplay(color: t.text)),
            if (habit.smallVersion case final s?)
              Text(
                '${context.t(WellnessGuide.smallVersion)}: $s',
                style: TextStyle(color: t.text2),
              ),
            const SizedBox(height: WellnessSpace.md),
            FilledButton(
              key: const ValueKey('habit-sheet-tick'),
              onPressed: () async {
                Feel.selection();
                await vault.setHabitDone(habit.id, !habit.done);
                if (context.mounted) Navigator.of(context).pop();
              },
              child: Text(
                context.tf(habit.done ? WellnessToday.habitUnmark : WellnessToday.habitMarkDone, {
                  'name': habit.name,
                }),
              ),
            ),
            TextButton(
              onPressed: () => editHabitSmallVersion(context, vault, habit),
              child: Text(context.t(WellnessGuide.smallVersion)),
            ),
          ],
        ),
      ),
    );
  }
}

class _PathSheet extends StatelessWidget {
  const _PathSheet({required this.vault, required this.path});
  final Vault vault;
  final GrowthPath path;

  @override
  Widget build(BuildContext context) {
    final fr = context.isFrench;
    final t = WellnessTokens.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(WellnessSpace.lg, 0, WellnessSpace.lg, WellnessSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(fr ? path.titleFr : path.titleEn, style: wellnessDisplay(color: t.text)),
            const SizedBox(height: WellnessSpace.sm),
            Text(fr ? path.summaryFr : path.summaryEn, style: TextStyle(color: t.text2)),
            const SizedBox(height: WellnessSpace.md),
            FilledButton(
              onPressed: () async {
                Feel.commit();
                await vault.core.startPath(path.id);
                if (context.mounted) Navigator.of(context).pop();
              },
              child: Text(context.t(WellnessPaths.start)),
            ),
          ],
        ),
      ),
    );
  }
}

/// The member picks what a line links to: (type, ref), ('', '') for no
/// link, or null when they close the sheet.
Future<(String, String)?> pickLink(
  BuildContext context,
  GuideCatalog? cat, {
  bool linked = false,
  List<Habit> habits = const [],
  List<RecordItem> record = const [],
}) {
  final fr = context.isFrench;
  return showModalBottomSheet<(String, String)>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) {
      Widget heading(Msg m) => Padding(
        padding: const EdgeInsets.only(top: WellnessSpace.md, bottom: WellnessSpace.xs),
        child: Text(c.t(m), style: Theme.of(c).textTheme.titleSmall),
      );
      Widget option(String type, String ref, String label) => ListTile(
        key: ValueKey('link-$type-$ref'),
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        onTap: () => Navigator.of(c).pop((type, ref)),
      );
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            WellnessSpace.lg,
            0,
            WellnessSpace.lg,
            WellnessSpace.lg,
          ),
          children: [
            Text(c.t(WellnessGuide.linkAria), style: Theme.of(c).textTheme.titleLarge),
            if (linked)
              ListTile(
                key: const ValueKey('link-none'),
                contentPadding: EdgeInsets.zero,
                title: Text(c.t(WellnessGuide.linkNone)),
                onTap: () => Navigator.of(c).pop(('', '')),
              ),
            if (habits.isNotEmpty) ...[
              heading(WellnessGuide.linkHabit),
              for (final h in habits) option('habit', h.id, h.name),
            ],
            if (record.isNotEmpty) ...[
              heading(WellnessGuide.linkRecord),
              for (final r in record) option('record', r.id, r.title),
            ],
            heading(WellnessGuide.linkKinds['practice']!),
            for (final id in _practices) option('practice', id, c.t(WellnessPause.titles[id]!)),
            if (cat?.exercises.isNotEmpty ?? false) ...[
              heading(WellnessGuide.linkKinds['exercise']!),
              for (final e in cat!.exercises)
                option('exercise', e.slug, fr ? e.titleFr : e.titleEn),
            ],
            if (cat?.paths.isNotEmpty ?? false) ...[
              heading(WellnessGuide.linkKinds['path']!),
              for (final p in cat!.paths) option('path', p.slug, fr ? p.titleFr : p.titleEn),
            ],
            if (cat?.reads.isNotEmpty ?? false) ...[
              heading(WellnessGuide.linkKinds['read']!),
              for (final r in cat!.reads) option('read', r.slug, r.title),
            ],
          ],
        ),
      );
    },
  );
}
