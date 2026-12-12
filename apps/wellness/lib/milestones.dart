// Story's milestone timeline (S3c): the member's journey as moments,
// newest first — a path finished, a moment added to the record. A
// milestone names a moment; it never counts, ranks or totals anything
// (ADR-0007: no followers, likes, points, levels or streaks).
//
// Derived, not stored: no new kind in the core. A finished path is a
// milestone on its finish date (the core reads `finished_at` back;
// S3c), and a record event is a milestone on the date the member gave
// it, or the day it was written. A finished path with no finish date
// names no moment and is left out, rather than dated from its start.
// A first check-in is not a milestone: the device keeps twelve weeks
// (S3a), so the earliest check-in here is not provably the first.
//
// The card sits in Story beside the twelve-week chart, in the
// timeline area (four-places spec §Story): newest first, one row per
// moment, each with what happened and when, in words. The dates use
// the app's own formatting (`MaterialLocalizations.formatMediumDate`,
// as Your record does). Only the member sees it.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';

import 'sections.dart';
import 'strings.dart';
import 'vault.dart';

/// What a milestone is a moment of.
enum MilestoneKind {
  /// A path whose every step was checked.
  path,

  /// A moment the member added to their record.
  event,
}

/// One moment in the journey: what happened, and on which day.
class Milestone {
  const Milestone({
    required this.day,
    required this.kind,
    required this.titleEn,
    required this.titleFr,
  });

  /// The day it happened, local, without a time.
  final DateTime day;
  final MilestoneKind kind;

  /// The path's title, or the record event's own title (the same in
  /// both languages: the member wrote it).
  final String titleEn;
  final String titleFr;
}

/// The day a timestamp falls on, in the member's own time: a date
/// (`YYYY-MM-DD`) as given, an RFC 3339 timestamp converted to local
/// time first, so an evening finish reads as that evening's day.
DateTime? _dayOf(String? value) {
  final parsed = value == null ? null : DateTime.tryParse(value);
  if (parsed == null) return null;
  final local = parsed.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// The milestones, newest first: finished paths on their finish date,
/// record events on their date.
///
/// Left out, rather than guessed at: an active path (not finished), a
/// finished path with no finish date (its start is not its finish), a
/// finished path whose catalogue entry is gone, a record item that is
/// not an event, and anything with a date that will not parse. Two
/// moments on one day keep a fixed order — a finished path before a
/// record event, then by title — so the list reads the same every
/// time; the order is a reading order, not a ranking.
List<Milestone> deriveMilestones({required Paths paths, required List<RecordItem> record}) {
  final out = <Milestone>[];
  for (final e in paths.enrollments) {
    if (e.status != 'finished') continue;
    final day = _dayOf(e.finishedAt);
    if (day == null) continue;
    final path = paths.paths.where((p) => p.id == e.pathId).firstOrNull;
    if (path == null) continue;
    out.add(
      Milestone(day: day, kind: MilestoneKind.path, titleEn: path.titleEn, titleFr: path.titleFr),
    );
  }
  for (final item in record) {
    if (item.kind != 'event') continue;
    final day = _dayOf(item.occurredOn) ?? _dayOf(item.createdAt);
    if (day == null) continue;
    out.add(
      Milestone(day: day, kind: MilestoneKind.event, titleEn: item.title, titleFr: item.title),
    );
  }
  out.sort((a, b) {
    final byDay = b.day.compareTo(a.day);
    if (byDay != 0) return byDay;
    final byKind = a.kind.index.compareTo(b.kind.index);
    if (byKind != 0) return byKind;
    return a.titleEn.compareTo(b.titleEn);
  });
  return out;
}

/// The milestone timeline in Story: the moments, newest first, each
/// with what happened and when. A load failure reads as no paths, as
/// on the paths card; the record's moments still show. The paths load
/// again whenever [pathsChanged] fires (the paths card's changes).
class MilestonesCard extends StatefulWidget {
  const MilestonesCard({super.key, required this.vault, this.pathsChanged});
  final Vault vault;

  /// Fires when the member's paths changed elsewhere on the screen.
  final Listenable? pathsChanged;

  @override
  State<MilestonesCard> createState() => _MilestonesCardState();
}

class _MilestonesCardState extends State<MilestonesCard> with AutomaticKeepAliveClientMixin {
  Paths? _paths;

  // Kept while scrolled away, so the paths are not asked for again.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
    widget.pathsChanged?.addListener(_load);
  }

  @override
  void didUpdateWidget(MilestonesCard old) {
    super.didUpdateWidget(old);
    if (old.pathsChanged != widget.pathsChanged) {
      old.pathsChanged?.removeListener(_load);
      widget.pathsChanged?.addListener(_load);
    }
  }

  @override
  void dispose() {
    widget.pathsChanged?.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = await widget.vault.core.paths();
      if (mounted) setState(() => _paths = p);
    } on Failure {
      // A load failure reads as no paths, as on the paths card.
      if (mounted) setState(() => _paths = const Paths(paths: [], enrollments: []));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final paths = _paths;
    if (paths == null) return const SizedBox.shrink();
    final t = WellnessTokens.of(context);
    final loc = MaterialLocalizations.of(context);
    final fr = context.isFrench;
    final milestones = deriveMilestones(paths: paths, record: widget.vault.record);
    return Card(
      key: const ValueKey('milestones'),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(WellnessStory.milestonesTitle),
              style: wellnessDisplay(size: 20, color: t.text1),
            ),
            const SizedBox(height: WellnessSpace.sm),
            if (milestones.isEmpty)
              Text(
                key: const ValueKey('milestones-empty'),
                context.t(WellnessStory.milestonesEmpty),
                style: TextStyle(color: t.text2, height: 1.6),
              )
            else
              CappedList(
                count: milestones.length,
                cap: 3,
                toggleKey: 'milestones-cap',
                row: (i) {
                  final m = milestones[i];
                  return Padding(
                    padding: EdgeInsets.only(top: i > 0 ? WellnessSpace.md : 0),
                    child: Column(
                      key: ValueKey('milestone-$i'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          loc.formatMediumDate(m.day),
                          style: TextStyle(
                            color: t.text2,
                            fontSize: WellnessTypeScale.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          m.kind == MilestoneKind.path
                              ? context.tf(WellnessStory.milestonePathFinished, {
                                  'path': fr ? m.titleFr : m.titleEn,
                                })
                              : fr
                              ? m.titleFr
                              : m.titleEn,
                          style: TextStyle(color: t.text1, height: 1.5),
                        ),
                      ],
                    ),
                  );
                },
                showAllLabel: () => cappedShowAll(context, milestones.length),
                showFewerLabel: context.t(S.showFewer),
              ),
          ],
        ),
      ),
    );
  }
}
