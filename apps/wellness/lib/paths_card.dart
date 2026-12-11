// Paths on Today (the web's PathsSection, under "For you today"): the
// member's path with its steps to check as they happen, or one suggestion
// (a sleep path in the evening, otherwise the web's daily pick) and the
// others on request. One path at a time: only an active path is the
// member's, so finishing one opens the offers again. Progress only
// accumulates, and a finished path is "yours to revisit": listed under
// the offers, it opens to its steps as they were kept. The core holds
// those rules.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'atmosphere.dart';
import 'failures.dart';
import 'sections.dart';
import 'settings.dart';
import 'strings.dart';
import 'vault.dart';

class PathsCard extends StatefulWidget {
  const PathsCard({super.key, required this.vault, required this.now, this.onChanged});
  final Vault vault;
  final DateTime Function() now;

  /// Told after a path is started, stepped or left, once the card has
  /// reloaded: Story's milestones read the same paths.
  final VoidCallback? onChanged;

  @override
  State<PathsCard> createState() => _PathsCardState();
}

class _PathsCardState extends State<PathsCard> with AutomaticKeepAliveClientMixin {
  Paths? _paths;
  bool _showOthers = false;
  bool _busy = false;

  /// The finished enrolments opened to revisit their steps.
  final _open = <String>{};

  // Kept while scrolled away: a lazy list would otherwise drop the card
  // and ask the server for the paths again on the way back.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await widget.vault.core.paths();
      if (mounted) setState(() => _paths = p);
    } on Failure {
      // A load failure reads as no paths, as on the web.
      if (mounted) setState(() => _paths = const Paths(paths: [], enrollments: []));
    }
  }

  Future<void> _do(Future<void> Function() call) async {
    setState(() => _busy = true);
    try {
      await call();
    } on Failure catch (f) {
      // Said once; the next load shows what the server holds.
      if (mounted) showFailure(context, f);
    }
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final paths = _paths;
    if (paths == null || paths.paths.isEmpty) return const SizedBox.shrink();
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    final fr = context.isFrench;
    // Hide all counts (S5): step totals and the done-of-total become
    // words. The checkboxes themselves still show which steps are done.
    final hideCounts = PrefsScope.maybeOf(context)?.hideCounts ?? false;
    GrowthPath? pathOf(PathEnrollment e) => paths.paths.where((p) => p.id == e.pathId).firstOrNull;
    // Only an active path is the member's: a finished one is theirs to
    // revisit, never a bar to starting the next (the core refuses a
    // start only while one is active).
    final mine = paths.enrollments.where((e) => e.status == 'active').firstOrNull;
    final path = mine == null ? null : pathOf(mine);
    final finished = [
      for (final e in paths.enrollments)
        if (e.status == 'finished')
          if (pathOf(e) case final p?) (e, p),
    ];

    Widget offer(GrowthPath p) => ListTile(
      key: ValueKey('path-${p.slug}'),
      contentPadding: EdgeInsets.zero,
      title: Text(fr ? p.titleFr : p.titleEn),
      subtitle: Text(
        '${fr ? p.summaryFr : p.summaryEn}\n'
        '${hideCounts ? context.t(WellnessPaths.stepsWords) : context.tf(WellnessPaths.steps, {'total': '${p.steps.length}'})}',
      ),
      isThreeLine: true,
      trailing: FilledButton(
        onPressed: _busy || mine != null
            ? null
            : () {
                Feel.commit();
                _do(() => widget.vault.core.startPath(p.id));
              },
        child: Text(context.t(WellnessPaths.start)),
      ),
    );

    // A path's steps: checkable while it is active, as they were kept
    // once it is finished.
    List<Widget> steps(PathEnrollment e, GrowthPath p, {required bool active, String key = ''}) => [
      for (final s in p.steps)
        CheckboxListTile.adaptive(
          key: ValueKey('path-step-$key${s.position}'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: e.donePositions.contains(s.position),
          title: Text(fr ? s.titleFr : s.titleEn),
          subtitle: e.donePositions.contains(s.position) ? null : Text(fr ? s.bodyFr : s.bodyEn),
          onChanged: !active || _busy
              ? null
              : (v) {
                  Feel.selection();
                  _do(() => widget.vault.core.setPathStep(e.id, s.position, v ?? false));
                },
        ),
    ];

    final List<Widget> body;
    if (path != null && mine != null) {
      body = [
        Text(fr ? path.titleFr : path.titleEn, style: text.titleMedium),
        Text(
          hideCounts
              ? context.t(WellnessPaths.progressWords)
              : context.tf(WellnessPaths.progress, {
                  'done': '${mine.donePositions.length}',
                  'total': '${path.steps.length}',
                }),
          style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall),
        ),
        ...steps(mine, path, active: true),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: _busy ? null : () => _do(() => widget.vault.core.leavePath(mine.id)),
            child: Text(context.t(WellnessPaths.leave)),
          ),
        ),
      ];
    } else {
      final now = widget.now();
      // The offers leave out what the member has finished, unless that is
      // every path: then any may be walked again.
      final done = {for (final (_, p) in finished) p.id};
      final fresh = paths.paths.where((p) => !done.contains(p.id)).toList();
      final offers = fresh.isEmpty ? paths.paths : fresh;
      final evening = const {DayPhase.evening, DayPhase.night}.contains(dayPhase(now));
      final pick = evening ? offers.where((p) => p.theme == 'sleep').firstOrNull : null;
      final suggestion = pick ?? offers[dailyIndex(offers.length, now)];
      final others = offers.where((p) => p.id != suggestion.id).toList();
      body = [
        Text(context.t(WellnessPaths.hint), style: TextStyle(color: t.text2, height: 1.5)),
        offer(suggestion),
        if (others.isNotEmpty) ...[
          TextButton(
            onPressed: () => setState(() => _showOthers = !_showOthers),
            child: Text(
              hideCounts
                  ? context.t(WellnessPaths.othersWords)
                  : context.tf(WellnessPaths.others, {'n': '${others.length}'}),
            ),
          ),
          if (_showOthers) ...others.map(offer),
        ],
      ];
    }

    // Finished paths, under the offers or the path in progress: each
    // opens to its steps as they were kept.
    final revisit = finished.isEmpty
        ? null
        : CappedList(
            count: finished.length,
            cap: 3,
            toggleKey: 'paths-finished-cap',
            row: (i) {
              final (e, p) = finished[i];
              return Column(
                children: [
                  ListTile(
                    key: ValueKey('path-finished-${e.id}'),
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: wellnessMinTarget,
                    title: Text(fr ? p.titleFr : p.titleEn),
                    subtitle: Text(
                      context.t(WellnessPaths.finished),
                      style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall),
                    ),
                    trailing: Icon(
                      _open.contains(e.id) ? Icons.expand_less : Icons.expand_more,
                      color: t.text2,
                    ),
                    onTap: () =>
                        setState(() => _open.contains(e.id) ? _open.remove(e.id) : _open.add(e.id)),
                  ),
                  if (_open.contains(e.id)) ...steps(e, p, active: false, key: '${e.id}-'),
                ],
              );
            },
            showAllLabel: () => cappedShowAll(context, finished.length),
            showFewerLabel: context.t(S.showFewer),
          );

    return Card(
      key: const ValueKey('paths'),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.t(WellnessPaths.forYou), style: text.titleLarge),
            const SizedBox(height: WellnessSpace.sm),
            ...body,
            if (revisit case final revisit?) ...[
              const SizedBox(height: WellnessSpace.sm),
              Divider(color: t.border, height: 1),
              revisit,
            ],
          ],
        ),
      ),
    );
  }
}
