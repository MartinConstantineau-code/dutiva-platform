// The field guide's links (the web's links.ts): a line can point at one
// thing, a pause, an exercise, a path, a read, a habit or an item on Your
// record, and open it in one tap. The rules (which kinds, both parts or
// neither, a pair only in s5) live in the core.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'failures.dart';
import 'habits_card.dart';
import 'library_screen.dart';
import 'pause_screen.dart';
import 'practices_screen.dart';
import 'record_screen.dart';
import 'sections.dart';
import 'strings.dart';
import 'vault.dart';

const _practices = ['breathe', 'box', 'ground', 'soften'];

final _cache = Expando<Map<String, Future<GuideCatalog>>>();

/// What a guide line can link to, loaded once per vault and language.
class GuideCatalog {
  const GuideCatalog({this.exercises = const [], this.paths = const [], this.reads = const []});
  final List<Exercise> exercises;
  final List<GrowthPath> paths;
  final List<LibraryRead> reads;

  /// Kept once it loads whole; a part that failed is asked for again the
  /// next time, so one bad moment never means fewer links all session.
  static Future<GuideCatalog> of(Vault vault, String lang) {
    final cache = _cache[vault] ??= {};
    return cache.putIfAbsent(lang, () async {
      final (cat, whole) = await _load(vault, lang);
      if (!whole) cache.remove(lang);
      return cat;
    });
  }

  /// Each part fails quiet: an unreachable catalog only means fewer links.
  static Future<GuideCatalog> load(Vault vault, String lang) async => (await _load(vault, lang)).$1;

  /// The catalog, and whether every part of it loaded.
  static Future<(GuideCatalog, bool)> _load(Vault vault, String lang) async {
    final core = vault.core;
    var whole = true;
    Future<List<T>> quiet<T>(Future<List<T>> part) => part.catchError((Object _) {
      whole = false;
      return <T>[];
    });
    final cat = GuideCatalog(
      exercises: await quiet(core.exercises()),
      paths: await quiet(core.paths().then((p) => p.paths)),
      reads: await quiet(core.libraryReads(lang)),
    );
    return (cat, whole);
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
        sheetAnimationStyle: motionStyle(context),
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
      await startExerciseFlow(context, vault, e);
    case 'path':
      final p = cat?.paths.where((p) => p.slug == ref).firstOrNull;
      if (p == null) return;
      await showModalBottomSheet<void>(
        context: context,
        sheetAnimationStyle: motionStyle(context),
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
            Text(habit.name, style: wellnessDisplay(color: t.text1)),
            if (habit.smallVersion case final s?)
              Text(
                '${context.t(WellnessGuide.smallVersion)}: $s',
                style: TextStyle(color: t.text2),
              ),
            const SizedBox(height: WellnessSpace.md),
            _OnceButton(
              key: const ValueKey('habit-sheet-tick'),
              action: () async {
                await vault.setHabitDone(habit.id, !habit.done);
                Feel.selection();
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
            Text(fr ? path.titleFr : path.titleEn, style: wellnessDisplay(color: t.text1)),
            const SizedBox(height: WellnessSpace.sm),
            Text(fr ? path.summaryFr : path.summaryEn, style: TextStyle(color: t.text2)),
            const SizedBox(height: WellnessSpace.md),
            _OnceButton(
              key: const ValueKey('path-sheet-start'),
              action: () async {
                await vault.core.startPath(path.id);
                Feel.commit();
              },
              child: Text(context.t(WellnessPaths.start)),
            ),
          ],
        ),
      ),
    );
  }
}

/// A sheet's one action: it runs once however often it is tapped, closes
/// the sheet when it went through, and says why when it did not.
class _OnceButton extends StatefulWidget {
  const _OnceButton({super.key, required this.action, required this.child});
  final Future<void> Function() action;
  final Widget child;

  @override
  State<_OnceButton> createState() => _OnceButtonState();
}

class _OnceButtonState extends State<_OnceButton> {
  bool _busy = false;

  Future<void> _run() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.action();
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isCurrent) Navigator.of(context).pop();
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      FilledButton(onPressed: _busy ? null : _run, child: widget.child);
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
    sheetAnimationStyle: motionStyle(context),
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
      final exercises = cat?.exercises ?? const <Exercise>[];
      final paths = cat?.paths ?? const <GrowthPath>[];
      final reads = cat?.reads ?? const <LibraryRead>[];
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
              CappedList(
                count: habits.length,
                cap: 3,
                toggleKey: 'link-habits-cap',
                row: (i) => option('habit', habits[i].id, habits[i].name),
                showAllLabel: () => cappedShowAll(c, habits.length),
                showFewerLabel: c.t(S.showFewer),
              ),
            ],
            if (record.isNotEmpty) ...[
              heading(WellnessGuide.linkRecord),
              CappedList(
                count: record.length,
                cap: 3,
                toggleKey: 'link-record-cap',
                row: (i) => option('record', record[i].id, record[i].title),
                showAllLabel: () => cappedShowAll(c, record.length),
                showFewerLabel: c.t(S.showFewer),
              ),
            ],
            heading(WellnessGuide.linkKinds['practice']!),
            CappedList(
              count: _practices.length,
              cap: 3,
              toggleKey: 'link-practices-cap',
              row: (i) =>
                  option('practice', _practices[i], c.t(WellnessPause.titles[_practices[i]]!)),
              showAllLabel: () => cappedShowAll(c, _practices.length),
              showFewerLabel: c.t(S.showFewer),
            ),
            if (exercises.isNotEmpty) ...[
              heading(WellnessGuide.linkKinds['exercise']!),
              CappedList(
                count: exercises.length,
                cap: 3,
                toggleKey: 'link-exercises-cap',
                row: (i) {
                  final e = exercises[i];
                  return option('exercise', e.slug, fr ? e.titleFr : e.titleEn);
                },
                showAllLabel: () => cappedShowAll(c, exercises.length),
                showFewerLabel: c.t(S.showFewer),
              ),
            ],
            if (paths.isNotEmpty) ...[
              heading(WellnessGuide.linkKinds['path']!),
              CappedList(
                count: paths.length,
                cap: 3,
                toggleKey: 'link-paths-cap',
                row: (i) {
                  final p = paths[i];
                  return option('path', p.slug, fr ? p.titleFr : p.titleEn);
                },
                showAllLabel: () => cappedShowAll(c, paths.length),
                showFewerLabel: c.t(S.showFewer),
              ),
            ],
            if (reads.isNotEmpty) ...[
              heading(WellnessGuide.linkKinds['read']!),
              CappedList(
                count: reads.length,
                cap: 3,
                toggleKey: 'link-reads-cap',
                row: (i) => option('read', reads[i].slug, reads[i].title),
                showAllLabel: () => cappedShowAll(c, reads.length),
                showFewerLabel: c.t(S.showFewer),
              ),
            ],
          ],
        ),
      );
    },
  );
}
