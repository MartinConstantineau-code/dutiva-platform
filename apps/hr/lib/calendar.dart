// The calendar (ADR-0020, decision 1), as the web's: the due dates of open
// cases and tasks, a month at a time. Which items count is the core's
// (`hr_deadlines`); this screen only lays them out: a month grid on a wide
// window, the month's list everywhere (a phone gets the list alone, as the
// web's does). Offline, from the device's copy.

import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'compliance.dart' show TaskForm, today;
import 'core_port.dart';
import 'records.dart' show CaseScreen;
import 'screens.dart';
import 'sections.dart';
import 'hr_places.dart';
import 'workspace.dart';

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key, required this.workspace, this.today});
  final Workspace workspace;

  /// Today, for a test; the device's day otherwise.
  final DateTime? today;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late final DateTime _today = widget.today ?? DateTime.now();
  late DateTime _month = DateTime(_today.year, _today.month);
  List<HrDeadline> _all = const [];

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_read);
    _read();
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_read);
    super.dispose();
  }

  Future<void> _read() async {
    final all = await widget.workspace.core.deadlines();
    if (mounted) setState(() => _all = all);
  }

  void _move(int months) {
    Feel.selection();
    setState(() => _month = DateTime(_month.year, _month.month + months));
  }

  Future<void> _open(HrDeadline d) async {
    final w = widget.workspace;
    if (d.kind == 'case') {
      final c = w.cases.where((c) => c.id == d.id).firstOrNull;
      await Navigator.of(context).push(
        c == null
            ? MaterialPageRoute<void>(
                builder: (_) => CaseScreen(workspace: w, caseId: d.id),
              )
            : caseRoute(w, c),
      );
      return;
    }
    final task = w.tasks.where((t) => t.id == d.id).firstOrNull;
    if (task == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TaskForm(workspace: w, task: task),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final fr = context.isFrench;
    final prefix = _iso(_month).substring(0, 7);
    final month = _all.where((d) => d.date.startsWith(prefix)).toList();
    final byDay = <int, List<HrDeadline>>{};
    for (final d in month) {
      byDay.putIfAbsent(int.parse(d.date.substring(8, 10)), () => []).add(d);
    }
    final thisMonth = _month.year == _today.year && _month.month == _today.month;
    final deadlines = HrCard(
      title: context.t(HrCalendar.deadlines),
      children: [
        if (month.isEmpty) Quiet(context.t(HrCalendar.none)),
        if (month.isNotEmpty)
          Builder(
            builder: (context) {
              // Every item here is open: one due before today is overdue,
              // as the Tasks list says it.
              Widget row(HrDeadline d) => ListTile(
                key: ValueKey('deadline-${d.kind}-${d.id}'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  d.kind == 'case' ? LucideIcons.briefcase : LucideIcons.squareCheck,
                  color: t.text2,
                ),
                title: Text(d.title),
                subtitle: Text(
                  [
                    if (d.date.compareTo(today(_today)) < 0) context.t(HrCompliance.overdue),
                    formatDay(d.date, french: fr),
                    context.t(d.kind == 'case' ? HrCalendar.caseKind : HrCalendar.taskKind),
                  ].join(' · '),
                  style: d.date.compareTo(today(_today)) < 0 ? TextStyle(color: t.neg) : null,
                ),
                trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                onTap: () => _open(d),
              );
              final overdue = [
                for (final d in month)
                  if (d.date.compareTo(today(_today)) < 0) d,
              ];
              final upcoming = [
                for (final d in month)
                  if (d.date.compareTo(today(_today)) >= 0) d,
              ];
              Widget capped(List<HrDeadline> items, String key) => CappedList(
                count: items.length,
                cap: 3,
                toggleKey: key,
                row: (i) => row(items[i]),
                showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${items.length}'}),
                showFewerLabel: context.t(HrCommon.showFewer),
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (overdue.isNotEmpty)
                    Disclosure(
                      title: context.t(HrCompliance.overdue),
                      count: overdue.length,
                      toggleKey: 'calendar-overdue',
                      open: true,
                      child: capped(overdue, 'calendar-overdue-cap'),
                    ),
                  if (upcoming.isNotEmpty)
                    Disclosure(
                      title: context.t(HrCommon.openNow),
                      count: upcoming.length,
                      toggleKey: 'calendar-upcoming',
                      open: true,
                      child: capped(upcoming, 'calendar-upcoming-cap'),
                    ),
                ],
              );
            },
          ),
      ],
    );
    // On a wide window the month and its deadlines side by side.
    return DutivaPage(
      title: context.t(HrCalendar.title),
      width: PageWidth.working,
      padding: const EdgeInsets.all(Space.lg),
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  formatMonth(_iso(_month), french: fr),
                  key: const ValueKey('calendar-month'),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
            ),
            if (!thisMonth)
              TextButton(
                key: const ValueKey('calendar-today'),
                onPressed: () => setState(() {
                  Feel.selection();
                  _month = DateTime(_today.year, _today.month);
                }),
                child: Text(context.t(HrCalendar.today)),
              ),
            IconButton(
              key: const ValueKey('calendar-previous'),
              tooltip: context.t(HrCalendar.previous),
              icon: const Icon(LucideIcons.chevronLeft),
              onPressed: () => _move(-1),
            ),
            IconButton(
              key: const ValueKey('calendar-next'),
              tooltip: context.t(HrCalendar.next),
              icon: const Icon(LucideIcons.chevronRight),
              onPressed: () => _move(1),
            ),
          ],
        ),
        Quiet(context.t(HrCalendar.source)),
        const SizedBox(height: Space.md),
        LayoutBuilder(
          builder: (context, box) {
            final grid = box.maxWidth >= 600
                ? _Grid(
                    month: _month,
                    byDay: byDay,
                    today: thisMonth ? _today.day : null,
                    onOpen: _open,
                  )
                : null;
            return SideBySide(main: [?grid], aside: [deadlines]);
          },
        ),
      ],
    );
  }
}

/// The month as weeks, Sunday first, each day with what falls due on it.
class _Grid extends StatelessWidget {
  const _Grid({
    required this.month,
    required this.byDay,
    required this.today,
    required this.onOpen,
  });
  final DateTime month;
  final Map<int, List<HrDeadline>> byDay;
  final int? today;
  final void Function(HrDeadline) onOpen;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final fr = context.isFrench;
    final lead = DateTime(month.year, month.month).weekday % 7;
    final days = DateTime(month.year, month.month + 1, 0).day;
    final cells = [
      for (var i = 0; i < lead; i++) null,
      for (var d = 1; d <= days; d++) d,
      for (var i = 0; i < (7 - (lead + days) % 7) % 7; i++) null,
    ];
    final small = Theme.of(context).textTheme.labelSmall;
    Widget cell(int? day) {
      if (day == null) return const SizedBox.shrink();
      final items = byDay[day] ?? const [];
      final date = formatDay(_iso(DateTime(month.year, month.month, day)), french: fr);
      return Semantics(
        label: items.isEmpty
            ? date
            : context.tf(HrCalendar.dayItems, {'date': date, 'count': '${items.length}'}),
        child: Container(
          key: ValueKey('calendar-day-$day'),
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.all(Space.xs),
          decoration: BoxDecoration(
            border: Border.all(color: day == today ? t.signal : t.line),
            borderRadius: BorderRadius.circular(Space.sm),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Text(
                  '$day',
                  style: small?.copyWith(
                    color: day == today ? t.signal : t.text2,
                    fontWeight: day == today ? FontWeight.w700 : null,
                  ),
                ),
              ),
              for (final d in items.take(2))
                InkWell(
                  onTap: () => onOpen(d),
                  child: Row(
                    children: [
                      // The kind as a mark beside the words, never as the
                      // words' colour.
                      Container(
                        width: 6,
                        height: 6,
                        margin: const EdgeInsetsDirectional.only(end: 4),
                        decoration: BoxDecoration(
                          color: d.kind == 'case' ? t.info : t.warn,
                          shape: BoxShape.circle,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          d.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: small?.copyWith(color: t.text1),
                        ),
                      ),
                    ],
                  ),
                ),
              if (items.length > 2)
                ExcludeSemantics(
                  child: Text('+${items.length - 2}', style: small?.copyWith(color: t.text3)),
                ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Table(
        children: [
          TableRow(
            children: [
              for (final w in HrCalendar.weekdays)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.xs),
                  child: Text(context.t(w), textAlign: TextAlign.center, style: small),
                ),
            ],
          ),
          for (var i = 0; i < cells.length; i += 7)
            TableRow(
              children: [
                for (final day in cells.sublist(i, i + 7))
                  Padding(padding: const EdgeInsets.all(2), child: cell(day)),
              ],
            ),
        ],
      ),
    );
  }
}
