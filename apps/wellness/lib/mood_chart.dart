// Story's twelve-week mood chart (S3b): the member's mood as a river
// across twelve weeks, in four named seasons. The Nov 18 design's
// gradient mood-river chart, in the app's tokens: `gold` (the original
// clay) for the river, the accent for the days, the text colours for words.
//
// Words, never numbers: the vertical axis is the five mood words, the
// horizontal axis is days, and nothing is scored, averaged or ranked.
// Check-ins are optional, so a day with no check-in — or a check-in
// with no mood picked ("Not sure yet") — is a gap: no dot, and the
// river breaks there. A gap never reads as a low mood.
//
// The chart is drawn from the member's own check-ins only (what the
// device keeps: twelve weeks, S3a), and only the member sees it. What
// Mira may read of those check-ins is the S7 journey-privacy switch
// for the mood chart: closing it withdraws the check-ins from her
// index, while the chart here keeps showing them to the member.
//
// Accessibility: the picture is static (no animation, so reduced
// motion has nothing to turn off), it carries a screen-reader summary
// in words — which mood words appear, and which seasons hold gaps —
// and the same words show under the chart for anyone who would rather
// read than look. It uses the OS text scale, and only token colours.

import 'dart:math' as math;

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';

import 'calendar.dart';
import 'vault.dart';

/// The window the chart reads: twelve weeks.
const moodChartDays = 84;

/// Three weeks a season, four seasons across the twelve.
const moodChartSeasonDays = 21;

/// The seasons, oldest first.
const moodChartSeasonCount = 4;

/// The first day of the window ending on [today].
DateTime moodChartWindowStart(DateTime today) => addCalendarDays(today, -(moodChartDays - 1));

/// Which season a day falls in: 0 is the oldest three weeks, 3 the
/// three weeks ending today. A day outside the window reads as -1.
int seasonIndexFor(DateTime day, DateTime today) {
  final start = moodChartWindowStart(today);
  final back = calendarDaysBetween(start, day);
  if (back < 0 || back >= moodChartDays) return -1;
  return back ~/ moodChartSeasonDays;
}

DateTime? _parseDay(String key) {
  final p = key.split('-');
  if (p.length != 3) return null;
  final y = int.tryParse(p[0]);
  final m = int.tryParse(p[1]);
  final d = int.tryParse(p[2]);
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

/// The mood on each day of the window, oldest first: the mood word's
/// number (1 to 5), or null where the day is a gap — no check-in, or a
/// check-in with no mood picked. Check-ins outside the window are not
/// read.
List<int?> moodsInWindow(List<Checkin> checkins, DateTime today) {
  final start = moodChartWindowStart(today);
  final moods = List<int?>.filled(moodChartDays, null);
  for (final c in checkins) {
    final d = _parseDay(c.day);
    if (d == null) continue;
    final i = calendarDaysBetween(start, d);
    if (i < 0 || i >= moodChartDays) continue;
    moods[i] = c.mood;
  }
  return moods;
}

/// The mood words that appear in the window, in the scale's order
/// (Heavy to Bright) — the order of the scale, not a ranking.
List<int> moodsPresent(List<Checkin> checkins, DateTime today) {
  final present = <int>{};
  for (final m in moodsInWindow(checkins, today)) {
    if (m != null) present.add(m);
  }
  return present.toList()..sort();
}

/// The seasons that hold at least one gap day, oldest first.
List<int> gapSeasons(List<Checkin> checkins, DateTime today) {
  final moods = moodsInWindow(checkins, today);
  final gaps = <int>{};
  for (var i = 0; i < moodChartDays; i++) {
    if (moods[i] == null) gaps.add(i ~/ moodChartSeasonDays);
  }
  return gaps.toList()..sort();
}

/// The twelve-week mood river in Story.
class MoodChartCard extends StatelessWidget {
  const MoodChartCard({super.key, required this.vault});
  final Vault vault;

  @override
  Widget build(BuildContext context) {
    final checkins = vault.history;
    final today = vault.now;
    final t = WellnessTokens.of(context);
    if (checkins.isEmpty) {
      return Card(
        key: const ValueKey('mood-chart-empty'),
        child: Padding(
          padding: const EdgeInsets.all(WellnessSpace.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.t(WellnessStory.chartTitle),
                style: wellnessDisplay(size: 20, color: t.text1),
              ),
              const SizedBox(height: WellnessSpace.sm),
              Text(
                context.t(WellnessStory.chartEmpty),
                style: TextStyle(color: t.text2, height: 1.6),
              ),
            ],
          ),
        ),
      );
    }
    final moods = moodsInWindow(checkins, today);
    final present = moodsPresent(checkins, today);
    final gaps = gapSeasons(checkins, today);
    final summary = [
      if (present.isEmpty)
        context.t(WellnessStory.summaryNoWords)
      else
        context.tf(WellnessStory.summaryWords, {
          'words': [
            for (final m in present) context.t(WellnessToday.moodWords[m - 1]).toLowerCase(),
          ].join(', '),
        }),
      if (gaps.isEmpty)
        context.t(WellnessStory.summaryNoGaps)
      else
        context.tf(WellnessStory.summaryGaps, {
          'seasons': [for (final s in gaps) context.t(WellnessStory.seasons[s])].join(', '),
        }),
    ].join(' ');
    return Card(
      key: const ValueKey('mood-chart'),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(WellnessStory.chartTitle),
              style: wellnessDisplay(size: 20, color: t.text1),
            ),
            const SizedBox(height: WellnessSpace.xs),
            Text(
              context.t(WellnessStory.chartCaption),
              style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.label, height: 1.5),
            ),
            const SizedBox(height: WellnessSpace.md),
            LayoutBuilder(
              builder: (context, box) {
                // The gutter fits the widest mood word at the member's
                // text size (French and large text need more than the
                // design's 76), up to two fifths of the card; the rows
                // grow with the text too.
                final words = [for (final w in WellnessToday.moodWords) context.t(w)];
                final scaler = MediaQuery.textScalerOf(context);
                var widest = 0.0;
                var tallest = 0.0;
                for (final w in words) {
                  final tp = TextPainter(
                    text: TextSpan(text: w, style: _MoodRiverPainter.wordStyle(t)),
                    textDirection: Directionality.of(context),
                    textScaler: scaler,
                    maxLines: 1,
                  )..layout();
                  widest = math.max(widest, tp.width);
                  tallest = math.max(tallest, tp.height);
                  tp.dispose();
                }
                final gutter = math.min(
                  math.max(
                    _MoodRiverPainter.minGutter,
                    (widest + _MoodRiverPainter.gap).ceilToDouble(),
                  ),
                  (box.maxWidth * 0.4).floorToDouble(),
                );
                final rowHeight = math.max(
                  _MoodRiverPainter.minRowHeight,
                  (tallest + 14).ceilToDouble(),
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: gutter),
                        for (final s in WellnessStory.seasons)
                          Expanded(
                            child: Text(
                              context.t(s),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: t.text1,
                                fontSize: WellnessTypeScale.label,
                                fontWeight: FontWeight.w600,
                                height: 1.4,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: WellnessSpace.xs),
                    Semantics(
                      label: summary,
                      child: ExcludeSemantics(
                        child: SizedBox(
                          height: rowHeight * 5,
                          width: double.infinity,
                          child: CustomPaint(
                            painter: _MoodRiverPainter(
                              tokens: t,
                              moods: moods,
                              words: words,
                              textScaler: scaler,
                              gutter: gutter,
                              rowHeight: rowHeight,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: WellnessSpace.md),
            ExcludeSemantics(
              child: Text(
                summary,
                key: const ValueKey('mood-chart-summary'),
                style: TextStyle(color: t.text2, height: 1.6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The river itself: season bands, the five mood words down the side,
/// a gold line joining one day's mood to the next, and an accent dot
/// for each day with a mood. Gaps draw nothing, so the line breaks
/// there. Static paint — no animation to turn off.
class _MoodRiverPainter extends CustomPainter {
  _MoodRiverPainter({
    required this.tokens,
    required this.moods,
    required this.words,
    required this.textScaler,
    required this.gutter,
    required this.rowHeight,
  });

  /// The design's gutter and row height, at the default text size; both
  /// grow when the words need more.
  static const minGutter = 76.0;
  static const minRowHeight = 34.0;

  /// Between the words and the river.
  static const gap = 12.0;

  /// The mood words' style, measured and painted alike.
  static TextStyle wordStyle(WellnessTokens tokens) => TextStyle(
    fontSize: WellnessTypeScale.label,
    fontWeight: FontWeight.w600,
    color: tokens.text1,
  );

  final WellnessTokens tokens;
  final List<int?> moods;
  final List<String> words;
  final TextScaler textScaler;
  final double gutter;
  final double rowHeight;

  double get height => rowHeight * 5;

  double _y(int mood) => height - (mood - 0.5) * rowHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final dataLeft = gutter;
    final dataWidth = size.width - gutter;
    final dayWidth = dataWidth / moodChartDays;
    double x(int i) => dataLeft + (i + 0.5) * dayWidth;

    // Season bands: the even seasons carry a soft tint, so the four
    // seasons read as bands, with a hairline where one ends.
    final band = Paint()..color = tokens.signalSoft.withValues(alpha: 0.45);
    final divider = Paint()
      ..color = tokens.line
      ..strokeWidth = 1;
    for (var s = 0; s < moodChartSeasonCount; s++) {
      final x0 = dataLeft + s * moodChartSeasonDays * dayWidth;
      final x1 = dataLeft + (s + 1) * moodChartSeasonDays * dayWidth;
      if (s.isEven) canvas.drawRect(Rect.fromLTRB(x0, 0, x1, height), band);
      if (s > 0) canvas.drawLine(Offset(x0, 0), Offset(x0, height), divider);
    }

    // A hairline through each mood row, so a dot reads against its word.
    final rowLine = Paint()
      ..color = tokens.line.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (var m = 1; m <= 5; m++) {
      final y = _y(m);
      canvas.drawLine(Offset(dataLeft, y), Offset(size.width, y), rowLine);
    }

    // The mood words down the side, Bright at the top.
    for (var m = 1; m <= 5; m++) {
      final tp = TextPainter(
        text: TextSpan(text: words[m - 1], style: wordStyle(tokens)),
        textAlign: TextAlign.right,
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: gutter - gap);
      tp.paint(canvas, Offset(0, _y(m) - tp.height / 2));
      tp.dispose();
    }

    // The river: gold between one day's mood and the next, breaking
    // wherever a day is a gap.
    final river = Paint()
      ..color = tokens.gold
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    var penDown = false;
    for (var i = 0; i < moodChartDays; i++) {
      final m = moods[i];
      if (m == null) {
        penDown = false;
        continue;
      }
      final p = Offset(x(i), _y(m));
      if (penDown) {
        path.lineTo(p.dx, p.dy);
      } else {
        path.moveTo(p.dx, p.dy);
        penDown = true;
      }
    }
    canvas.drawPath(path, river);

    // One accent dot for each day with a mood.
    final dot = Paint()..color = tokens.signal;
    for (var i = 0; i < moodChartDays; i++) {
      final m = moods[i];
      if (m == null) continue;
      canvas.drawCircle(Offset(x(i), _y(m)), 3.5, dot);
    }
  }

  @override
  bool shouldRepaint(_MoodRiverPainter old) =>
      old.tokens != tokens ||
      old.moods != moods ||
      old.words != words ||
      old.textScaler != textScaler ||
      old.gutter != gutter ||
      old.rowHeight != rowHeight;
}
