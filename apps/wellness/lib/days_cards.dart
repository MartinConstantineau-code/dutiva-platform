// Today, further down (the web's GlanceCard and StreamSection): "Your
// week, gently", the last seven days as weather (a soft pool of light for
// each day with a check-in, deeper on brighter days) and one honest line
// about showing up, with the averages behind Details; then "Your days",
// the days before today, newest first. Only what was done is counted.
// The numbers come from the core.
//
// Not native yet: the web's journal entries in Your days, and its Sunday
// letter.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/material.dart';

import 'vault.dart';

String _tenths(BuildContext context, int t) {
  final s = (t / 10).toStringAsFixed(1);
  return context.isFrench ? s.replaceAll('.', ',') : s;
}

Msg _count((Msg, Msg) forms, int n) => n == 1 ? forms.$1 : forms.$2;

DateTime _day(String key) {
  final p = key.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

class GlanceCard extends StatefulWidget {
  const GlanceCard({super.key, required this.vault});
  final Vault vault;

  @override
  State<GlanceCard> createState() => _GlanceCardState();
}

class _GlanceCardState extends State<GlanceCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final g = widget.vault.glance;
    if (g == null) return const SizedBox.shrink();
    final t = WellnessTokens.of(context);
    final loc = MaterialLocalizations.of(context);
    final small = TextStyle(color: t.text2, height: 1.6);
    final pieces = [
      if (g.checkins > 0)
        context.tf(_count(WellnessToday.glanceCheckins, g.checkins), {'n': '${g.checkins}'}),
      if (g.keeps > 0) context.tf(_count(WellnessToday.glanceKeeps, g.keeps), {'n': '${g.keeps}'}),
    ];
    final line = g.empty
        ? context.t(WellnessToday.glanceEmpty)
        : pieces.isEmpty
        ? context.t(WellnessToday.glanceDetailsHint)
        : context.tf(WellnessToday.glanceLead, {'pieces': pieces.join(', ')});
    final low = widget.vault.hasModes && g.lowDays > 0
        ? context.tf(
            g.lowKept == g.lowDays ? WellnessToday.lowGlanceEach : WellnessToday.lowGlance,
            {'n': '${g.lowDays}'},
          )
        : null;
    return Card(
      key: const ValueKey('glance'),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.t(WellnessToday.glanceTitle),
                    style: wellnessDisplay(size: 20, color: t.text),
                  ),
                ),
                if (!g.empty)
                  TextButton(
                    key: const ValueKey('glance-details'),
                    onPressed: () => setState(() => _open = !_open),
                    child: Text(
                      context.t(_open ? WellnessToday.glanceCollapse : WellnessToday.glanceExpand),
                    ),
                  ),
              ],
            ),
            if (!g.empty) ...[
              const SizedBox(height: WellnessSpace.md),
              Row(
                children: [
                  for (final (i, d) in g.week.indexed)
                    Expanded(
                      child: Semantics(
                        label: d.mood == null
                            ? context.tf(WellnessToday.weekAriaNone, {
                                'day': loc.formatFullDate(_day(d.day)),
                              })
                            : context.tf(WellnessToday.weekAriaMood, {
                                'day': loc.formatFullDate(_day(d.day)),
                                'word': context
                                    .t(WellnessToday.moodWords[d.mood! - 1])
                                    .toLowerCase(),
                              }),
                        child: ExcludeSemantics(
                          child: Column(
                            children: [
                              SizedBox(
                                width: 40,
                                height: 40,
                                child: Center(
                                  child: d.mood == null
                                      ? Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            color: t.borderStrong.withValues(alpha: 0.4),
                                            shape: BoxShape.circle,
                                          ),
                                        )
                                      : Transform.scale(
                                          scale: 0.62 + d.mood! * 0.076,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: t.accent.withValues(
                                                alpha: 0.22 + d.mood! * 0.13,
                                              ),
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ),
                                ),
                              ),
                              const SizedBox(height: WellnessSpace.xs),
                              Text(
                                loc.narrowWeekdays[_day(d.day).weekday % 7],
                                style: TextStyle(
                                  color: i == 6 ? t.text : t.text3,
                                  fontSize: WellnessTypeScale.label,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: WellnessSpace.md),
            Text(line, key: const ValueKey('glance-line'), style: small),
            if (low != null)
              Text(
                low,
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label, height: 1.6),
              ),
            if (_open && !g.empty) ...[
              const Divider(height: WellnessSpace.xl),
              if (g.checkins > 0)
                _Stat(label: context.t(WellnessToday.glanceCheckinsStat), value: '${g.checkins}'),
              if (g.moodAvgTenths case final m?)
                _Stat(
                  label: context.tf(WellnessToday.glanceMoodStat, {'v': _tenths(context, m)}),
                  dots: m,
                ),
              if (g.energyAvgTenths case final e?)
                _Stat(
                  label: context.tf(WellnessToday.glanceEnergyStat, {'v': _tenths(context, e)}),
                  dots: e,
                ),
              for (final h in g.habitKeeps)
                _Stat(
                  label: h.name,
                  value: context.tf(_count(WellnessToday.glanceHabitKept, h.days), {
                    'n': '${h.days}',
                  }),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, this.value = '', this.dots});
  final String label;
  final String value;

  /// An average in tenths, shown on the five-dot scale members know.
  final int? dots;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: WellnessSpace.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(color: t.text2)),
          ),
          if (dots case final d?)
            for (var v = 1; v <= 5; v++)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: v <= (d / 10).round() ? t.accent : t.border,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          if (value.isNotEmpty)
            Text(
              value,
              style: TextStyle(color: t.text, fontWeight: FontWeight.w500),
            ),
        ],
      ),
    );
  }
}

/// "Your days": the days before today with a check-in or a habit kept.
class YourDays extends StatelessWidget {
  const YourDays({super.key, required this.vault});
  final Vault vault;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final loc = MaterialLocalizations.of(context);
    final days = vault.days;
    final yesterday = vault.now.subtract(const Duration(days: 1));
    String label(String key) {
      final d = _day(key);
      if (d.year == yesterday.year && d.month == yesterday.month && d.day == yesterday.day) {
        return context.t(WellnessToday.daysYesterday);
      }
      return loc.formatFullDate(d);
    }

    return Column(
      key: const ValueKey('your-days'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.t(WellnessToday.daysTitle), style: wellnessDisplay(size: 24, color: t.text)),
        const SizedBox(height: WellnessSpace.sm),
        if (days.isEmpty)
          Text(context.t(WellnessToday.daysEmpty), style: TextStyle(color: t.text2))
        else
          for (final d in days)
            Card(
              key: ValueKey('day-${d.day}'),
              child: Padding(
                padding: const EdgeInsets.all(WellnessSpace.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label(d.day),
                      style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                    ),
                    if (d.mood != null || d.energy != null)
                      Padding(
                        padding: const EdgeInsets.only(top: WellnessSpace.xs),
                        child: Text(
                          [
                            if (d.mood case final m?)
                              '${context.t(WellnessToday.moodLabel)}: ${context.t(WellnessToday.moodWords[m - 1])}',
                            if (d.energy case final e?)
                              '${context.t(WellnessToday.energyLabel)}: ${context.t(WellnessToday.energyWords[e - 1])}',
                          ].join(' · '),
                          style: TextStyle(color: t.text, fontWeight: FontWeight.w500),
                        ),
                      ),
                    if (d.note case final n?)
                      Padding(
                        padding: const EdgeInsets.only(top: WellnessSpace.xs),
                        child: Text(n, style: TextStyle(color: t.text2, height: 1.55)),
                      ),
                    if (d.kept.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: WellnessSpace.xs),
                        child: Text(
                          d.kept.join(' · '),
                          style: TextStyle(
                            color: t.accentStrong,
                            fontSize: WellnessTypeScale.label,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        if (days.length >= vault.dayCount)
          TextButton(
            key: const ValueKey('earlier-days'),
            onPressed: vault.moreDays,
            child: Text(context.t(WellnessToday.daysEarlier)),
          ),
      ],
    );
  }
}
