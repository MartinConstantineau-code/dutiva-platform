// Paths on Today (the web's PathsSection, under "For you today"): the
// member's path with its steps to check as they happen, or one suggestion
// (a sleep path in the evening, otherwise the web's daily pick) and the
// others on request. One path at a time; progress only accumulates, and a
// finished path is "yours to revisit". The core holds those rules.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/material.dart';

import 'adaptive.dart';
import 'atmosphere.dart';
import 'settings.dart';
import 'vault.dart';

class PathsCard extends StatefulWidget {
  const PathsCard({super.key, required this.vault, required this.now});
  final Vault vault;
  final DateTime Function() now;

  @override
  State<PathsCard> createState() => _PathsCardState();
}

class _PathsCardState extends State<PathsCard> {
  Paths? _paths;
  bool _showOthers = false;
  bool _busy = false;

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
    } on Failure {
      // The next load shows what the server holds.
    }
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final paths = _paths;
    if (paths == null || paths.paths.isEmpty) return const SizedBox.shrink();
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    final fr = context.isFrench;
    // Hide all counts (S5): step totals and the done-of-total become
    // words. The checkboxes themselves still show which steps are done.
    final hideCounts = PrefsScope.maybeOf(context)?.hideCounts ?? false;
    final mine =
        paths.enrollments.where((e) => e.status == 'active').firstOrNull ??
        paths.enrollments.where((e) => e.status == 'finished').firstOrNull;
    final path = mine == null ? null : paths.paths.where((p) => p.id == mine.pathId).firstOrNull;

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
        onPressed: _busy || (mine?.status == 'active')
            ? null
            : () {
                Feel.commit();
                _do(() => widget.vault.core.startPath(p.id));
              },
        child: Text(context.t(WellnessPaths.start)),
      ),
    );

    final List<Widget> body;
    if (path != null && mine != null) {
      final active = mine.status == 'active';
      body = [
        Text(fr ? path.titleFr : path.titleEn, style: text.titleMedium),
        Text(
          hideCounts
              ? context.t(active ? WellnessPaths.progressWords : WellnessPaths.finished)
              : context.tf(WellnessPaths.progress, {
                      'done': '${mine.donePositions.length}',
                      'total': '${path.steps.length}',
                    }) +
                    (active ? '' : ' · ${context.t(WellnessPaths.finished)}'),
          style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall),
        ),
        for (final s in path.steps)
          CheckboxListTile.adaptive(
            key: ValueKey('path-step-${s.position}'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: mine.donePositions.contains(s.position),
            title: Text(fr ? s.titleFr : s.titleEn),
            subtitle: mine.donePositions.contains(s.position)
                ? null
                : Text(fr ? s.bodyFr : s.bodyEn),
            onChanged: !active || _busy
                ? null
                : (v) {
                    Feel.selection();
                    _do(() => widget.vault.core.setPathStep(mine.id, s.position, v ?? false));
                  },
          ),
        if (active)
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
      final evening = const {DayPhase.evening, DayPhase.night}.contains(dayPhase(now));
      final pick = evening ? paths.paths.where((p) => p.theme == 'sleep').firstOrNull : null;
      final suggestion = pick ?? paths.paths[dailyIndex(paths.paths.length, now)];
      final others = paths.paths.where((p) => p.id != suggestion.id).toList();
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
          ],
        ),
      ),
    );
  }
}
