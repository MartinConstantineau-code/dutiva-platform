// Today, further down (the web's GlanceCard and StreamSection): "Your
// week, gently", the last seven days as weather (a soft pool of light for
// each day with a check-in, deeper on brighter days) and one honest line
// about showing up, with the averages behind Details; then "Your days":
// a private page to write, the Sunday letter when the member has it on,
// and the days, newest first, each with its check-in, the habits kept and
// the pages written. A page is private until the member lets Mira read
// it. Only what was done is counted. The numbers and the rules come from
// the core.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'settings.dart';
import 'vault.dart';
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

class _YourDaysState extends State<YourDays> {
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _composerKey.currentContext;
      if (c == null) return;
      Scrollable.ensureVisible(
        c,
        duration: MediaQuery.disableAnimationsOf(c) ? Duration.zero : WellnessMotion.settle,
        alignment: 0.1,
      );
    });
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
      widget.vault.loadLetter(lang, on: on);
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
    await widget.vault.addJournalEntry(body);
    _page.clear();
    if (mounted) setState(() => _writing = false);
  }

  @override
  Widget build(BuildContext context) {
    final vault = widget.vault;
    final t = WellnessTokens.of(context);
    final loc = MaterialLocalizations.of(context);
    final days = vault.days;
    final now = vault.now;
    final yesterday = now.subtract(const Duration(days: 1));
    bool same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
    String label(String key) {
      final d = _day(key);
      if (same(d, now)) return context.t(WellnessCommon.today);
      if (same(d, yesterday)) return context.t(WellnessToday.daysYesterday);
      return loc.formatFullDate(d);
    }

    return Column(
      key: const ValueKey('your-days'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.t(WellnessToday.daysTitle), style: wellnessDisplay(size: 24, color: t.text)),
        const SizedBox(height: WellnessSpace.sm),
        KeyedSubtree(key: _composerKey, child: _composer(context)),
        if (vault.letter case final l?) ...[
          const SizedBox(height: WellnessSpace.md),
          _LetterCard(letter: l),
        ],
        const SizedBox(height: WellnessSpace.md),
        if (days.isEmpty)
          Text(context.t(WellnessToday.daysEmpty), style: TextStyle(color: t.text2))
        else
          for (final d in days) ...[
            Padding(
              padding: const EdgeInsets.only(top: WellnessSpace.md, bottom: WellnessSpace.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        label(d.day),
                        key: ValueKey('day-label-${d.day}'),
                        style: TextStyle(
                          color: t.text3,
                          fontSize: WellnessTypeScale.label,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  // As the web: a day with a check-in can be talked over.
                  if (d.mood != null || d.energy != null || d.note != null)
                    TextButton.icon(
                      key: ValueKey('discuss-${d.day}'),
                      style: TextButton.styleFrom(
                        foregroundColor: t.text2,
                        visualDensity: VisualDensity.compact,
                        textStyle: const TextStyle(
                          fontSize: WellnessTypeScale.label,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: () => vault.mira.open(
                        context.tf(WellnessMira.discussSeed, {
                          'day': loc.formatMediumDate(_day(d.day)),
                        }),
                      ),
                      icon: const Icon(LucideIcons.messagesSquare, size: 14),
                      label: Text(context.t(WellnessMira.discuss)),
                    ),
                ],
              ),
            ),
            if (d.mood != null || d.energy != null || d.note != null || d.kept.isNotEmpty)
              Card(
                key: ValueKey('day-${d.day}'),
                child: Padding(
                  padding: const EdgeInsets.all(WellnessSpace.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (d.mood != null || d.energy != null)
                        Text(
                          [
                            if (d.mood case final m?)
                              '${context.t(WellnessToday.moodLabel)}: ${context.t(WellnessToday.moodWords[m - 1])}',
                            if (d.energy case final e?)
                              '${context.t(WellnessToday.energyLabel)}: ${context.t(WellnessToday.energyWords[e - 1])}',
                          ].join(' · '),
                          style: TextStyle(color: t.text, fontWeight: FontWeight.w500),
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
            for (final e in d.entries)
              _EntryCard(key: ValueKey('entry-${e.id}'), vault: vault, entry: e),
          ],
        if (days.length >= vault.dayCount)
          TextButton(
            key: const ValueKey('earlier-days'),
            onPressed: vault.moreDays,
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
            icon: Icon(LucideIcons.penLine, size: 16, color: t.accentStrong),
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
      color: t.accentSoft.withValues(alpha: 0.45),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(LucideIcons.sparkles, size: 14, color: t.accentStrong),
                const SizedBox(width: WellnessSpace.xs),
                Text(
                  context.t(WellnessToday.letterTitle),
                  style: TextStyle(
                    color: t.accentStrong,
                    fontSize: WellnessTypeScale.label,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: WellnessSpace.md),
            Text(letter.body, style: TextStyle(color: t.text, height: 1.7)),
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
    await widget.vault.deleteJournalEntry(widget.entry.id);
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final e = widget.entry;
    final draft = _draft;
    final small = TextButton.styleFrom(
      foregroundColor: t.text2,
      textStyle: const TextStyle(fontSize: WellnessTypeScale.label, fontWeight: FontWeight.w500),
      visualDensity: VisualDensity.compact,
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
              Text(e.body, style: TextStyle(color: t.text, height: 1.6))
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
                              await widget.vault.editJournalEntry(e.id, draft.text.trim());
                              if (mounted) setState(() => _draft = null);
                            },
                      child: Text(context.t(WellnessToday.update)),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _draft = null),
                    child: Text(context.t(WellnessCommon.cancel)),
                  ),
                ],
              ),
            ],
            const SizedBox(height: WellnessSpace.xs),
            Wrap(
              spacing: WellnessSpace.xs,
              children: [
                Semantics(
                  toggled: e.sharedWithMira,
                  child: TextButton.icon(
                    key: ValueKey('entry-share-${e.id}'),
                    style: small.copyWith(
                      foregroundColor: WidgetStatePropertyAll(
                        e.sharedWithMira ? t.accentStrong : t.text2,
                      ),
                    ),
                    onPressed: () {
                      Feel.selection();
                      widget.vault.shareJournalEntry(e.id, !e.sharedWithMira);
                    },
                    icon: const Icon(LucideIcons.sparkles, size: 14),
                    label: Text(
                      context.t(
                        e.sharedWithMira ? WellnessToday.entryShared : WellnessToday.entryShare,
                      ),
                    ),
                  ),
                ),
                if (draft == null)
                  TextButton.icon(
                    key: ValueKey('entry-edit-${e.id}'),
                    style: small,
                    onPressed: () => setState(() => _draft = TextEditingController(text: e.body)),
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
