// Today, further down (the web's GlanceCard and StreamSection): "Your
// week, gently", the last seven days as weather (a soft pool of light for
// each day with a check-in, deeper on brighter days) and one honest line
// about showing up, with the averages behind Details; then "Your days":
// a private page to write, the Sunday letter when the member has it on,
// and the days, newest first, each with its check-in, the habits kept and
// the pages written. A page is private until the member lets Mira read
// it; the choice on each page (S2d) is the same two states as a
// check-in's — "Just me" or "Mira may read" — with listeners and
// circles shown as unavailable, never promised. Only what was done is
// counted. The numbers and the rules come from the core.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'calendar.dart';
import 'failures.dart';
import 'mira.dart';
import 'sections.dart';
import 'settings.dart';
import 'strings.dart';
import 'vault.dart';
import 'visibility.dart';
import 'voice.dart';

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

class _GlanceCardState extends State<GlanceCard> with AutomaticKeepAliveClientMixin {
  bool _open = false;

  // Kept while Story scrolls it away, Details open or not.
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final g = widget.vault.glance;
    if (g == null) return const SizedBox.shrink();
    final t = WellnessTokens.of(context);
    final loc = MaterialLocalizations.of(context);
    final small = TextStyle(color: t.text2, height: 1.6);
    // Hide all counts (S5): the numbers become words — the week was
    // checked in, some kindnesses kept — and the averages disappear
    // with them, dots and all.
    final hideCounts = PrefsScope.maybeOf(context)?.hideCounts ?? false;
    final pieces = [
      if (g.checkins > 0)
        hideCounts
            ? context.t(WellnessToday.glanceCheckedIn)
            : context.tf(_count(WellnessToday.glanceCheckins, g.checkins), {'n': '${g.checkins}'}),
      if (g.keeps > 0)
        hideCounts
            ? context.t(WellnessToday.glanceKept)
            : context.tf(_count(WellnessToday.glanceKeeps, g.keeps), {'n': '${g.keeps}'}),
    ];
    final line = g.empty
        ? context.t(WellnessToday.glanceEmpty)
        : pieces.isEmpty
        ? context.t(WellnessToday.glanceDetailsHint)
        : context.tf(WellnessToday.glanceLead, {'pieces': pieces.join(', ')});
    final low = widget.vault.hasModes && g.lowDays > 0
        ? hideCounts
              ? context.t(
                  g.lowKept == g.lowDays
                      ? WellnessToday.glanceLowDaysEach
                      : WellnessToday.glanceLowDays,
                )
              : context.tf(
                  g.lowKept == g.lowDays ? WellnessToday.lowGlanceEach : WellnessToday.lowGlance,
                  {'n': '${g.lowDays}'},
                )
        : null;
    // With counts hidden the details hold only the habit names, so the
    // button goes away when there is nothing worded left to show.
    final details = !hideCounts || g.habitKeeps.isNotEmpty;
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
                    style: wellnessDisplay(size: 20, color: t.text1),
                  ),
                ),
                if (!g.empty && details)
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
                                            color: t.lineStrong.withValues(alpha: 0.4),
                                            shape: BoxShape.circle,
                                          ),
                                        )
                                      : Transform.scale(
                                          scale: 0.62 + d.mood! * 0.076,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: t.signal.withValues(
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
                                  color: i == 6 ? t.text1 : t.text3,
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
            if (_open && !g.empty && details) ...[
              const Divider(height: WellnessSpace.xl),
              if (!hideCounts && g.checkins > 0)
                _Stat(label: context.t(WellnessToday.glanceCheckinsStat), value: '${g.checkins}'),
              if (g.moodAvgTenths case final m? when !hideCounts)
                _Stat(
                  label: context.tf(WellnessToday.glanceMoodStat, {'v': _tenths(context, m)}),
                  dots: m,
                ),
              if (g.energyAvgTenths case final e? when !hideCounts)
                _Stat(
                  label: context.tf(WellnessToday.glanceEnergyStat, {'v': _tenths(context, e)}),
                  dots: e,
                ),
              for (final h in g.habitKeeps)
                hideCounts
                    ? _Stat(label: h.name)
                    : _Stat(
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
                    color: v <= (d / 10).round() ? t.signal : t.line,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          if (value.isNotEmpty)
            Text(
              value,
              style: TextStyle(color: t.text1, fontWeight: FontWeight.w500),
            ),
        ],
      ),
    );
  }
}

/// One row of Story's timeline: a day, and everything the vault holds
/// for it — the check-in and its pages (the core's day card), the record
/// items dated that day, and the memories Mira made that day. A day
/// with only a record item or a memory still gets a row: the core's day
/// list covers check-ins, habits and pages only.
class DayRow {
  const DayRow({required this.day, this.card, this.record = const [], this.memories = const []});

  /// The day, `YYYY-MM-DD`.
  final String day;

  /// The core's card for the day, when it has a check-in, a habit kept
  /// or a page; null for a day that holds only record items or memories.
  final DayCard? card;

  /// The record items dated this day, newest first.
  final List<RecordItem> record;

  /// The confirmed memories made this day, newest first.
  final List<Memory> memories;
}

/// The day a timestamp falls on, in the member's own time: a date
/// (`YYYY-MM-DD`) as given, an RFC 3339 timestamp converted to local
/// time first, so an evening entry reads as that evening's day — the
/// same rule the milestone timeline uses.
String? _dayKey(String? value) {
  final parsed = value == null ? null : DateTime.tryParse(value);
  if (parsed == null) return null;
  final local = parsed.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-${two(local.day)}';
}

/// The timeline's rows, newest first: the core's days, with the record
/// items and the confirmed memories each day gathers joined in, and a
/// row added for a day that holds only those. A record item groups on
/// the date the member gave it, or the day it was written; a memory on
/// the day it was made. Draft memories — Mira's proposals waiting for
/// the member's yes — stay in What Mira knows until they are kept, so
/// they never join a row. Nothing is duplicated: an entry appears only
/// in its day's row, never twice.
List<DayRow> dayRows({
  required List<DayCard> days,
  required List<RecordItem> record,
  required List<Memory> memories,
}) {
  final byDay = <String, DayRow>{};
  for (final d in days) {
    byDay[d.day] = DayRow(day: d.day, card: d);
  }
  final recordByDay = <String, List<RecordItem>>{};
  for (final r in record) {
    final key = _dayKey(r.occurredOn) ?? _dayKey(r.createdAt);
    if (key == null) continue;
    (recordByDay[key] ??= []).add(r);
  }
  final memoriesByDay = <String, List<Memory>>{};
  for (final m in memories) {
    if (!m.confirmed) continue;
    final key = _dayKey(m.createdAt);
    if (key == null) continue;
    (memoriesByDay[key] ??= []).add(m);
  }
  final keys = {...byDay.keys, ...recordByDay.keys, ...memoriesByDay.keys}.toList()
    ..sort((a, b) => b.compareTo(a));
  return [
    for (final key in keys)
      DayRow(
        day: key,
        card: byDay[key]?.card,
        record: recordByDay[key] ?? const [],
        memories: memoriesByDay[key] ?? const [],
      ),
  ];
}

/// A check-in's words, as the day's card shows them: mood and energy,
/// in words, never numbers.
String _checkinWords(BuildContext context, DayCard d) => [
  if (d.mood case final m?)
    '${context.t(WellnessToday.moodLabel)}: ${context.t(WellnessToday.moodWords[m - 1])}',
  if (d.energy case final e?)
    '${context.t(WellnessToday.energyLabel)}: ${context.t(WellnessToday.energyWords[e - 1])}',
].join(' · ');

/// "Your days": a private page to write, the Sunday letter, then today for
/// its pages and each earlier day with a check-in, a habit kept or a page.
class YourDays extends StatefulWidget {
  const YourDays({super.key, required this.vault, this.write});
  final Vault vault;

  /// Opens the page composer and brings it into view (Story's Add).
  final Listenable? write;

  @override
  State<YourDays> createState() => _YourDaysState();
}

class _YourDaysState extends State<YourDays> with AutomaticKeepAliveClientMixin {
  // Kept while Story scrolls it away: a page being written, and the
  // pages being edited, stay; the letter is not asked for again.
  @override
  bool get wantKeepAlive => true;

  final _page = TextEditingController();
  bool _writing = false;
  String? _lang;
  bool? _letterOn;

  /// The composer, to bring into view when Story asks for a page.
  final _composerKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _page.addListener(() => setState(() {}));
    widget.write?.addListener(_writeRequested);
  }

  @override
  void didUpdateWidget(YourDays old) {
    super.didUpdateWidget(old);
    if (old.write != widget.write) {
      old.write?.removeListener(_writeRequested);
      widget.write?.addListener(_writeRequested);
    }
  }

  void _writeRequested() {
    if (!mounted || widget.vault.preview) return;
    setState(() => _writing = true);
    void reveal([int tries = 0]) {
      final c = _composerKey.currentContext;
      if (c == null || !mounted) return;
      final render = c.findRenderObject();
      // Story may jump the lazy list straight here: the element can exist
      // a frame before its render box is laid out. Wait for that frame —
      // ensureVisible itself cannot use a NEEDS-LAYOUT box.
      if (render is RenderBox && render.debugNeedsLayout) {
        if (tries < 30) WidgetsBinding.instance.addPostFrameCallback((_) => reveal(tries + 1));
        return;
      }
      Scrollable.ensureVisible(
        c,
        duration: MediaQuery.disableAnimationsOf(c) ? Duration.zero : WellnessMotion.fast,
        alignment: 0.1,
      );
      // A long lazy list can still be discovering its extent beneath the
      // composer's own jump; ask again for a few frames until it settles.
      if (tries < 30) WidgetsBinding.instance.addPostFrameCallback((_) => reveal(tries + 1));
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => reveal());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The letter, as the web: asked for when Today opens, again when the
    // language or the switch changes.
    final lang = context.isFrench ? 'fr' : 'en';
    final on = PrefsScope.maybeOf(context)?.letter ?? false;
    if (lang != _lang || on != _letterOn) {
      _lang = lang;
      _letterOn = on;
      // After the frame: turning the letter off tells the vault's
      // listeners at once, which must not happen mid-build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.vault.loadLetter(lang, on: on);
      });
    }
  }

  @override
  void dispose() {
    widget.write?.removeListener(_writeRequested);
    _page.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final body = _page.text.trim();
    if (body.isEmpty) return;
    Feel.commit();
    try {
      await widget.vault.addJournalEntry(body);
    } on Failure catch (f) {
      // The page stays in the composer to try again.
      if (mounted) showFailure(context, f);
      return;
    }
    _page.clear();
    if (mounted) setState(() => _writing = false);
  }

  /// "Earlier days": a refusal puts the count back, so the list and the
  /// button still agree, and says what went wrong.
  Future<void> _moreDays() async {
    final vault = widget.vault;
    final before = vault.dayCount;
    try {
      await vault.moreDays();
    } on Failure catch (f) {
      vault.dayCount = before;
      if (mounted) showFailure(context, f);
    }
  }

  /// Whether the day has anything of its own to talk over: a check-in,
  /// a page, a record item, a memory. A day with only habits kept
  /// offers nothing to quote.
  bool _discussable(DayRow row) {
    final c = row.card;
    return (c != null && (c.mood != null || c.energy != null || c.note != null)) ||
        (c != null && c.entries.isNotEmpty) ||
        row.record.isNotEmpty ||
        row.memories.isNotEmpty;
  }

  /// The day's seed for Mira: the day, with the day's own words quoted
  /// — its note first, then a journal line, a record title, a memory,
  /// and finally its mood and energy words. Only the member's own
  /// words, quoted; the seed never sends by itself. Grouping is
  /// display-only: a "Just me" check-in or a private page still shows
  /// here, in the member's own Story, and quoting it in the composer
  /// shares nothing — Mira reads it only if the member sends it.
  String _daySeed(BuildContext context, DayRow row) {
    final loc = MaterialLocalizations.of(context);
    final c = row.card;
    final note = c?.note?.trim();
    final String quote;
    if (note != null && note.isNotEmpty) {
      quote = note;
    } else if (c != null && c.entries.isNotEmpty) {
      quote = c.entries.first.body;
    } else if (row.record.isNotEmpty) {
      quote = row.record.first.title;
    } else if (row.memories.isNotEmpty) {
      quote = row.memories.first.text;
    } else if (c != null) {
      quote = _checkinWords(context, c);
    } else {
      quote = '';
    }
    return context.tf(WellnessMira.discussDaySeed, {
      'day': loc.formatMediumDate(_day(row.day)),
      'quote': seedQuote(quote),
    });
  }

  /// One day as one capped-list row: the day's heading and its cards stay
  /// together, so three rows means three days, not three fragments.
  Widget _dayRow(BuildContext context, DayRow row) {
    final vault = widget.vault;
    final t = WellnessTokens.of(context);
    final loc = MaterialLocalizations.of(context);
    final now = vault.now;
    final yesterday = addCalendarDays(now, -1);
    bool same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
    final d = _day(row.day);
    final text = same(d, now)
        ? context.t(WellnessCommon.today)
        : same(d, yesterday)
        ? context.t(WellnessToday.daysYesterday)
        : loc.formatFullDate(d);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: WellnessSpace.md, bottom: WellnessSpace.xs),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    text,
                    key: ValueKey('day-label-${row.day}'),
                    style: TextStyle(
                      color: t.text3,
                      fontSize: WellnessTypeScale.label,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              // A day with anything of its own can be talked over:
              // its check-in, a page, a record item, a memory. A
              // day with only habits kept offers nothing to quote.
              if (_discussable(row))
                TextButton.icon(
                  key: ValueKey('discuss-${row.day}'),
                  style: TextButton.styleFrom(
                    foregroundColor: t.text2,
                    textStyle: const TextStyle(
                      fontSize: WellnessTypeScale.label,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () => vault.mira.open(_daySeed(context, row)),
                  icon: const Icon(LucideIcons.messagesSquare, size: 14),
                  label: Text(context.t(WellnessMira.discuss)),
                ),
            ],
          ),
        ),
        if (row.card case final c?
            when c.mood != null || c.energy != null || c.note != null || c.kept.isNotEmpty)
          Card(
            key: ValueKey('day-${row.day}'),
            child: Padding(
              padding: const EdgeInsets.all(WellnessSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (c.mood != null || c.energy != null)
                    Text(
                      _checkinWords(context, c),
                      style: TextStyle(color: t.text1, fontWeight: FontWeight.w500),
                    ),
                  if (c.note case final n?)
                    Padding(
                      padding: const EdgeInsets.only(top: WellnessSpace.xs),
                      child: Text(n, style: TextStyle(color: t.text2, height: 1.55)),
                    ),
                  if (c.kept.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: WellnessSpace.xs),
                      child: Text(
                        c.kept.join(' · '),
                        style: TextStyle(color: t.signal, fontSize: WellnessTypeScale.label),
                      ),
                    ),
                ],
              ),
            ),
          ),
        for (final e in row.card?.entries ?? const [])
          _EntryCard(key: ValueKey('entry-${e.id}'), vault: vault, entry: e),
        if (row.record.isNotEmpty) ...[
          _GroupLabel(WellnessStory.daysRecordLabel),
          for (final r in row.record)
            _RecordDayEntry(key: ValueKey('day-record-${r.id}'), vault: vault, item: r),
        ],
        if (row.memories.isNotEmpty) ...[
          _GroupLabel(WellnessMemoryText.whatMiraRemembers),
          for (final m in row.memories)
            _MemoryDayEntry(key: ValueKey('day-memory-${m.id}'), memory: m),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final vault = widget.vault;
    final t = WellnessTokens.of(context);
    final rows = dayRows(days: vault.days, record: vault.record, memories: vault.memories);
    return Column(
      key: const ValueKey('your-days'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.t(WellnessToday.daysTitle), style: wellnessDisplay(size: 24, color: t.text1)),
        const SizedBox(height: WellnessSpace.sm),
        KeyedSubtree(key: _composerKey, child: _composer(context)),
        if (vault.letter case final l?) ...[
          const SizedBox(height: WellnessSpace.md),
          _LetterCard(letter: l),
        ],
        const SizedBox(height: WellnessSpace.md),
        if (rows.isEmpty)
          Text(context.t(WellnessToday.daysEmpty), style: TextStyle(color: t.text2))
        else
          CappedList(
            count: rows.length,
            cap: 3,
            toggleKey: 'your-days-cap',
            row: (i) => _dayRow(context, rows[i]),
            showAllLabel: () => cappedShowAll(context, rows.length),
            showFewerLabel: context.t(S.showFewer),
          ),
        if (vault.days.length >= vault.dayCount)
          TextButton(
            key: const ValueKey('earlier-days'),
            onPressed: _moreDays,
            child: Text(context.t(WellnessToday.daysEarlier)),
          ),
      ],
    );
  }

  /// A quiet invitation until the member wants a page that is not about
  /// today (the web's EntryComposer).
  Widget _composer(BuildContext context) {
    final t = WellnessTokens.of(context);
    if (!_writing) {
      return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: WellnessSpace.md,
        runSpacing: WellnessSpace.xs,
        children: [
          OutlinedButton.icon(
            key: const ValueKey('entry-open'),
            onPressed: widget.vault.preview ? null : () => setState(() => _writing = true),
            icon: Icon(LucideIcons.penLine, size: 16, color: t.signal),
            label: Text(context.t(WellnessToday.entryOpen)),
          ),
          Text(
            context.t(WellnessToday.entryOpenHint),
            style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label, height: 1.5),
          ),
        ],
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('entry-field'),
              controller: _page,
              autofocus: true,
              minLines: 2,
              maxLines: 10,
              maxLength: 20000,
              buildCounter: (_, {required currentLength, required isFocused, required maxLength}) =>
                  null,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: context.t(WellnessToday.entryPlaceholder),
                suffixIcon: micFor(context, _page, id: 'entry-mic'),
              ),
            ),
            const SizedBox(height: WellnessSpace.sm),
            Text(
              context.t(WellnessToday.entryPrivateHint),
              style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
            ),
            const SizedBox(height: WellnessSpace.sm),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: WellnessSpace.sm,
              children: [
                TextButton(
                  onPressed: () => setState(() {
                    _page.clear();
                    _writing = false;
                  }),
                  child: Text(context.t(WellnessCommon.cancel)),
                ),
                FilledButton(
                  key: const ValueKey('entry-add'),
                  onPressed: _page.text.trim().isEmpty ? null : _add,
                  child: Text(context.t(WellnessToday.entryAdd)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The week's letter from Mira, with where it came from.
class _LetterCard extends StatelessWidget {
  const _LetterCard({required this.letter});
  final Letter letter;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Card(
      key: const ValueKey('letter'),
      color: t.signalSoft.withValues(alpha: 0.45),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(LucideIcons.sparkles, size: 14, color: t.signal),
                const SizedBox(width: WellnessSpace.xs),
                Text(
                  context.t(WellnessToday.letterTitle),
                  style: TextStyle(
                    color: t.signal,
                    fontSize: WellnessTypeScale.label,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: WellnessSpace.md),
            Text(letter.body, style: TextStyle(color: t.text1, height: 1.7)),
            const SizedBox(height: WellnessSpace.md),
            Text(
              context.t(WellnessToday.letterNote),
              style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// The page's sync state in member-facing words. The durable server code
/// stays inside the core/binding boundary; it never appears as a raw code.
class _EntrySyncLine extends StatelessWidget {
  const _EntrySyncLine({required this.entry});
  final JournalEntry entry;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final error = entry.syncError;
    final Msg? message;
    final Color color;
    if (error != null) {
      message = switch (error) {
        'sync_conflict' => WellnessToday.syncConflict,
        _ => WellnessToday.syncRefused,
      };
      color = t.neg;
    } else if (entry.pendingSync) {
      message = WellnessToday.syncPending;
      color = t.text3;
    } else {
      message = null;
      color = t.text3;
    }
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: WellnessSpace.xs),
      child: Text(
        context.t(message),
        key: ValueKey('entry-sync-state-${entry.id}'),
        style: TextStyle(color: color, fontSize: WellnessTypeScale.label, height: 1.5),
      ),
    );
  }
}

/// One private page: its words, and whether Mira may read it; edit and
/// delete (asked once, in the platform's dialog).
class _EntryCard extends StatefulWidget {
  const _EntryCard({super.key, required this.vault, required this.entry});
  final Vault vault;
  final JournalEntry entry;

  @override
  State<_EntryCard> createState() => _EntryCardState();
}

class _EntryCardState extends State<_EntryCard> {
  TextEditingController? _draft;

  /// Opens or closes the edit. A closed draft's controller is disposed
  /// once the frame that drops its field is done with it.
  void _setDraft(TextEditingController? next) {
    final old = _draft;
    setState(() => _draft = next);
    if (old != null && !identical(old, next)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  /// A write that may be refused: said in a snack bar. True when it held.
  Future<bool> _write(Future<void> Function() call) async {
    try {
      await call();
      return true;
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
      return false;
    }
  }

  @override
  void dispose() {
    _draft?.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final ok = await confirm(
      context,
      title: context.t(WellnessToday.entryDeleteTitle),
      body: context.t(WellnessToday.entryDeleteBody),
      confirmLabel: context.t(WellnessToday.entryDelete),
      cancelLabel: context.t(WellnessCommon.cancel),
      destructive: true,
    );
    if (!ok) return;
    Feel.warning();
    await _write(() => widget.vault.deleteJournalEntry(widget.entry.id));
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final e = widget.entry;
    final draft = _draft;
    final small = TextButton.styleFrom(
      foregroundColor: t.text2,
      textStyle: const TextStyle(fontSize: WellnessTypeScale.label, fontWeight: FontWeight.w500),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          WellnessSpace.lg,
          WellnessSpace.lg,
          WellnessSpace.lg,
          WellnessSpace.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (draft == null)
              Text(e.body, style: TextStyle(color: t.text1, height: 1.6))
            else ...[
              TextField(
                key: ValueKey('entry-edit-field-${e.id}'),
                controller: draft,
                autofocus: true,
                minLines: 3,
                maxLines: 12,
                textCapitalization: TextCapitalization.sentences,
              ),
              Wrap(
                spacing: WellnessSpace.sm,
                children: [
                  ListenableBuilder(
                    listenable: draft,
                    builder: (context, _) => TextButton(
                      key: ValueKey('entry-update-${e.id}'),
                      onPressed: draft.text.trim().isEmpty
                          ? null
                          : () async {
                              Feel.commit();
                              final ok = await _write(
                                () => widget.vault.editJournalEntry(e.id, draft.text.trim()),
                              );
                              // A refused edit stays open, its words kept.
                              if (ok && mounted) _setDraft(null);
                            },
                      child: Text(context.t(WellnessToday.update)),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _setDraft(null),
                    child: Text(context.t(WellnessCommon.cancel)),
                  ),
                ],
              ),
            ],
            const SizedBox(height: WellnessSpace.sm),
            _EntrySyncLine(entry: e),
            VisibilityChoice(
              miraReads: e.sharedWithMira,
              keyPrefix: 'entry-visibility-${e.id}',
              onChanged: (reads) {
                Feel.selection();
                _write(() => widget.vault.shareJournalEntry(e.id, reads));
              },
            ),
            const SizedBox(height: WellnessSpace.xs),
            Wrap(
              spacing: WellnessSpace.xs,
              children: [
                if (draft == null)
                  TextButton.icon(
                    key: ValueKey('entry-edit-${e.id}'),
                    style: small,
                    onPressed: () => _setDraft(TextEditingController(text: e.body)),
                    icon: const Icon(LucideIcons.pencil, size: 14),
                    label: Text(context.t(WellnessToday.entryEdit)),
                  ),
                TextButton.icon(
                  key: ValueKey('entry-delete-${e.id}'),
                  style: small,
                  onPressed: _delete,
                  icon: const Icon(LucideIcons.trash2, size: 14),
                  label: Text(context.t(WellnessToday.entryDelete)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A small label over one kind of entry in a day's row, so the grouping
/// reads: the check-in, the pages, then the record and what Mira kept.
class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.label);
  final Msg label;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: WellnessSpace.sm, bottom: WellnessSpace.xs),
      child: Text(
        context.t(label),
        style: TextStyle(
          color: t.text3,
          fontSize: WellnessTypeScale.label,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// One record item in its day's row: the kind, the title, its note, and
/// a way to talk it over with Mira. The date is the row's own, so it is
/// not repeated here. The full item — its share switch, its removal —
/// lives in Your record.
class _RecordDayEntry extends StatelessWidget {
  const _RecordDayEntry({super.key, required this.vault, required this.item});
  final Vault vault;
  final RecordItem item;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final kind = WellnessRecord.kinds[item.kind];
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          WellnessSpace.lg,
          WellnessSpace.lg,
          WellnessSpace.lg,
          WellnessSpace.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: WellnessSpace.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  item.title,
                  style: TextStyle(color: t.text1, fontWeight: FontWeight.w600),
                ),
                if (kind != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: t.signalSoft,
                      borderRadius: BorderRadius.circular(WellnessRadii.pill),
                    ),
                    child: Text(
                      context.t(kind),
                      style: TextStyle(
                        color: t.signal,
                        fontSize: WellnessTypeScale.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
            if (item.note case final n?)
              Padding(
                padding: const EdgeInsets.only(top: WellnessSpace.xs),
                child: Text(n, style: TextStyle(color: t.text2, height: 1.5)),
              ),
            const SizedBox(height: WellnessSpace.xs),
            TextButton.icon(
              key: ValueKey('day-record-discuss-${item.id}'),
              style: TextButton.styleFrom(
                foregroundColor: t.text2,
                textStyle: const TextStyle(
                  fontSize: WellnessTypeScale.label,
                  fontWeight: FontWeight.w500,
                ),
              ),
              onPressed: () => vault.mira.open(
                context.tf(WellnessMira.discussRecordSeed, {'quote': recordSeedQuote(item)}),
              ),
              icon: const Icon(LucideIcons.messagesSquare, size: 14),
              label: Text(context.t(WellnessMira.discuss)),
            ),
          ],
        ),
      ),
    );
  }
}

/// One memory Mira made that day, in its day's row: her words, as she
/// keeps them. What she knows in full — proposals waiting, "Still
/// true?", forgetting — lives in What Mira knows.
class _MemoryDayEntry extends StatelessWidget {
  const _MemoryDayEntry({super.key, required this.memory});
  final Memory memory;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(LucideIcons.leaf, size: 16, color: t.signal),
            const SizedBox(width: WellnessSpace.sm),
            Expanded(
              child: Text(memory.text, style: TextStyle(color: t.text1, height: 1.6)),
            ),
          ],
        ),
      ),
    );
  }
}
