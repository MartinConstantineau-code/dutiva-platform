// Check-ups: why the holder owns each holding. The top is the web's D42
// triage — one next step, state cards as filters, fixed collapsible groups,
// search and compact rows — adapted to the native shell. Opening a row
// keeps the detailed card with the server's status, the reason in words,
// its structure, questions, history and news; goals, topics, alerts and
// alert rules follow. Every status is the server's; the core says which to
// show and when each question comes back. An unanswered check never reads
// as fine (D15), and "Not sure yet" is a fine answer. Answers need a
// connection: they are never queued.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'book.dart';
import 'sections.dart';
import 'checkup_forms.dart';
import 'checkups_triage.dart';
import 'failures.dart';
import 'headlines.dart';
import 'status_chip.dart';
import 'strings.dart';
import 'thesis_text.dart';

/// `YYYY-MM-DD` of an RFC 3339 time, on the device's calendar.
String _dayOf(String iso) {
  final t = DateTime.tryParse(iso)?.toLocal();
  if (t == null) return iso;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)}';
}

String _day(BuildContext context, String iso) => formatDay(_dayOf(iso), french: context.isFrench);

class CheckupsScreen extends StatelessWidget {
  const CheckupsScreen({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final t = DutivaTokens.of(context);
        final v = book.checkupsIn(french: context.isFrench);
        return DutivaPage(
          title: context.t(S.checkupsTab),
          listKey: const ValueKey('checkups-list'),
          width: PageWidth.working,
          padding: const EdgeInsets.all(Space.lg),
          children: [
            Text(context.t(InvestCheckups.intro), style: TextStyle(color: t.text2)),
            const SizedBox(height: Space.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.tonalIcon(
                key: const ValueKey('checkup-write'),
                onPressed: () => showInvestForm<void>(
                  context,
                  CheckupForm(book: book, without: [...?v?.held.where((h) => h.checkupId == null)]),
                ),
                icon: const Icon(LucideIcons.penLine, size: 16),
                label: Text(context.t(InvestCheckups.write)),
              ),
            ),
            const SizedBox(height: Space.lg),
            // The whole tab in one line first: what needs a look, what
            // waits, what runs — the counts, not the scroll, say how the
            // portfolio stands.
            if (v != null)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.md),
                child: Text(
                  _summary(context, v),
                  key: const ValueKey('checkups-summary'),
                  style: TextStyle(color: t.text2, fontWeight: FontWeight.w600),
                ),
              ),
            if (v == null || v.checkups.isEmpty)
              Card(
                margin: const EdgeInsets.only(bottom: Space.lg),
                child: Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: Text(
                    context.t(InvestCheckups.none),
                    key: const ValueKey('checkups-none'),
                    style: TextStyle(color: t.text2),
                  ),
                ),
              ),
            if (v != null) ...[
              if (v.checkups.isNotEmpty) ...[
                CheckupsTriage(
                  book: book,
                  view: v,
                  detail: (c) => _CheckupCard(book: book, checkup: c),
                ),
                const SizedBox(height: Space.lg),
              ],
              if (v.held.any((h) => h.checkupId == null))
                Card(
                  key: const ValueKey('checkups-uncovered'),
                  margin: const EdgeInsets.only(bottom: Space.lg),
                  child: Padding(
                    padding: const EdgeInsets.all(Space.lg),
                    child: Wrap(
                      spacing: Space.md,
                      runSpacing: Space.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          context.tf(
                            v.held.where((h) => h.checkupId == null).length == 1
                                ? InvestCheckups.uncoveredOne
                                : InvestCheckups.uncovered,
                            {'n': '${v.held.where((h) => h.checkupId == null).length}'},
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('checkup-write-uncovered'),
                          onPressed: () => showInvestForm<void>(
                            context,
                            CheckupForm(
                              book: book,
                              without: [...v.held.where((h) => h.checkupId == null)],
                            ),
                          ),
                          child: Text(context.t(InvestCheckups.write)),
                        ),
                      ],
                    ),
                  ),
                ),
              // Reference material starts closed, its count in the header;
              // it opens on its own when something inside needs the holder.
              Disclosure(
                key: const ValueKey('goals-section'),
                toggleKey: 'goals-toggle',
                title: context.t(InvestCheckups.goals),
                count: scanCount(context, v.goals.length),
                open: v.goals.any((g) => g.shown == 'missed' || g.shown == 'behind'),
                child: _GoalsCard(book: book, goals: v.goals),
              ),
              Disclosure(
                key: const ValueKey('topics-section'),
                toggleKey: 'topics-toggle',
                title: context.t(InvestCheckups.topics),
                count: scanCount(context, v.topics.length),
                open: v.topics.any((t) => _staleTopic(t)),
                child: _TopicsCard(
                  book: book,
                  topics: v.topics,
                  holdings: [for (final h in v.held) h.symbol],
                ),
              ),
              _AlertsCard(book: book, alerts: v.alerts, rules: v.rules),
            ],
          ],
        );
      },
    );
  }
}

/// The tab's one-line summary: what needs a look, what waits, what runs.
String _summary(BuildContext context, Checkups v) {
  final needsLook = v.held.where((h) => h.state == 'broken' || h.state == 'drifting').length;
  final rulesOn = v.rules.where((r) => r.enabled).length;
  final parts = <String>[
    if (needsLook > 0)
      context.tf(plural(needsLook, S.sumNeedsLookOne, S.sumNeedsLook), {'n': '$needsLook'}),
    if (v.alerts.isNotEmpty)
      context.tf(plural(v.alerts.length, S.sumAlertsOne, S.sumAlerts), {'n': '${v.alerts.length}'}),
    if (rulesOn > 0) context.tf(plural(rulesOn, S.sumRulesOne, S.sumRules), {'n': '$rulesOn'}),
  ];
  return parts.isEmpty ? context.t(S.summaryCalm) : parts.join(' · ');
}

/// A topic never reviewed, or not looked at in 45 days, needs the holder.
bool _staleTopic(ScanTopic t) {
  final at = t.lastReviewedAt;
  if (at == null) return true;
  final then = DateTime.tryParse(at);
  if (then == null) return false;
  return DateTime.now().difference(then).inDays > _staleDays;
}

/// Says why an online write failed: offline gets its own calm line.
void _explain(BuildContext context, Failure f) {
  final msg = f.kind == FailureKind.offline ? InvestCheckups.offline : failureMessage(f);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.t(msg))));
}

class _CheckupCard extends StatelessWidget {
  const _CheckupCard({required this.book, required this.checkup});
  final Book book;
  final Checkup checkup;

  Future<void> _add(BuildContext context) =>
      showInvestForm<void>(context, CheckForm(book: book, checkup: checkup));

  /// The line under the status: what's left before it can be checked,
  /// while it isn't ready; the server's reason otherwise.
  String _reason(BuildContext context) {
    final c = checkup;
    return checkupTriageReason(context, c);
  }

  Widget _fact(BuildContext context, Msg label, String? value) {
    final t = DutivaTokens.of(context);
    final shown = context.tf(InvestThesis.fact, {
      'label': context.t(label),
      'value': value ?? context.t(InvestThesis.notSet),
    });
    return Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: Text(
        shown,
        style: TextStyle(color: value == null ? t.text3 : t.text2, fontSize: TypeScale.bodySmall),
      ),
    );
  }

  Widget _findings(BuildContext context, Msg title, List<ThesisFinding> list, String key) {
    final t = DutivaTokens.of(context);
    return Padding(
      key: ValueKey('$key-${checkup.id}'),
      padding: const EdgeInsets.only(top: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.t(title), style: const TextStyle(fontWeight: FontWeight.w600)),
          for (final f in list)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Text('• ${findingText(context, f)}', style: TextStyle(color: t.text2)),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final c = checkup;
    final role = InvestCheckups.intent[c.intent];
    final due = c.checks.where((k) => k.due).length;
    final kind = InvestThesis.archetype[c.archetype];
    final errors = c.findings.where((f) => f.error).toList();
    final warnings = c.findings.where((f) => !f.error).toList();
    return Card(
      key: ValueKey('checkup-${c.id}'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusChip(c.shown),
                Text(
                  c.symbol,
                  style: const TextStyle(fontSize: TypeScale.title, fontWeight: FontWeight.w600),
                ),
                if (role != null)
                  Text(
                    context.tf(InvestCheckups.role, {'role': context.t(role)}),
                    style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                  ),
                if (!c.held)
                  Text(
                    context.t(InvestCheckups.notHeld),
                    style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                  ),
              ],
            ),
            const SizedBox(height: Space.sm),
            Text('“${c.thesis}”', style: TextStyle(color: t.text1, height: 1.5)),
            const SizedBox(height: Space.sm),
            Text(
              _reason(context),
              key: ValueKey('reason-${c.id}'),
              style: TextStyle(color: t.text2),
            ),
            const SizedBox(height: Space.sm),
            _fact(context, InvestThesis.kindOfBet, kind == null ? null : context.t(kind)),
            _fact(
              context,
              InvestThesis.drawdown,
              c.drawdownMin != null && c.drawdownMax != null
                  ? drawdownText(context, c.drawdownMin!, c.drawdownMax!)
                  : null,
            ),
            _fact(context, InvestThesis.nextReview, reviewText(context, c)),
            _fact(context, InvestThesis.notBettingOn, c.notBettingOn),
            if (c.drivers.isNotEmpty) ...[
              const SizedBox(height: Space.md),
              Text(
                context.t(InvestThesis.drivers),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              for (final d in c.drivers)
                Padding(
                  key: ValueKey('driver-${d.id}'),
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('• ${d.text}'),
                      Text(
                        [
                          context.t(
                            InvestThesis.category[d.category] ?? Msg(d.category, d.category),
                          ),
                          if (d.checkpointDate case final day?)
                            context.tf(InvestThesis.checkBy, {
                              'date': formatDay(day, french: context.isFrench),
                            }),
                        ].join(' · '),
                        style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                      ),
                    ],
                  ),
                ),
            ],
            if (errors.isNotEmpty) _findings(context, InvestThesis.toFinish, errors, 'to-finish'),
            if (warnings.isNotEmpty)
              _findings(context, InvestThesis.suggestions, warnings, 'worth-fixing'),
            if (c.checks.isNotEmpty) ...[
              const SizedBox(height: Space.md),
              Text(
                context.t(InvestCheckups.checks),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(
                due == 0
                    ? context.t(InvestCheckups.allAnswered)
                    : context.tf(InvestCheckups.waitingCount, {
                        'n': '$due',
                        'total': '${c.checks.length}',
                      }),
                style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
              ),
              // Paced, never a wall: what waits comes first, three at a
              // time — answering one uncovers the next, and the rest of
              // the list is one tap away instead of a scroll of questions.
              Builder(
                builder: (context) {
                  final ordered = [...c.checks]
                    ..sort((a, b) => (b.due ? 1 : 0).compareTo(a.due ? 1 : 0));
                  return CappedList(
                    key: ValueKey('checks-cap-${c.id}'),
                    count: ordered.length,
                    cap: 3,
                    showAllLabel: () => cappedShowAll(context, ordered.length),
                    showFewerLabel: context.t(InvestCommon.showFewer),
                    row: (i) => _CheckRow(book: book, checkup: c, check: ordered[i]),
                  );
                },
              ),
              if (c.checks.any((k) => k.due))
                Padding(
                  padding: const EdgeInsets.only(top: Space.sm),
                  child: Text(
                    context.t(InvestCheckups.unsureNote),
                    style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                  ),
                ),
            ],
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              children: [
                TextButton.icon(
                  key: ValueKey('add-check-${c.id}'),
                  onPressed: c.checks.length >= 8 ? null : () => _add(context),
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: Text(context.t(InvestCheckups.add)),
                ),
                TextButton.icon(
                  key: ValueKey('edit-checkup-${c.id}'),
                  onPressed: () =>
                      showInvestForm<void>(context, CheckupForm(book: book, existing: c)),
                  icon: const Icon(LucideIcons.pencil, size: 16),
                  label: Text(context.t(InvestCheckups.edit)),
                ),
                TextButton.icon(
                  key: ValueKey('history-${c.id}'),
                  onPressed: () =>
                      showInvestForm<void>(context, CheckupHistory(book: book, checkup: c)),
                  icon: const Icon(LucideIcons.history, size: 16),
                  label: Text(context.t(InvestThesis.history)),
                ),
                TextButton.icon(
                  key: ValueKey('news-${c.id}'),
                  onPressed: () => showHoldingNews(context, book, c.symbol),
                  icon: const Icon(LucideIcons.newspaper, size: 16),
                  label: Text(context.t(InvestNews.tab)),
                ),
              ],
            ),
            if (c.checks.length >= 8)
              Text(
                context.tf(InvestCheckups.max, {'n': '8'}),
                style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
              ),
          ],
        ),
      ),
    );
  }
}

class _CheckRow extends StatefulWidget {
  const _CheckRow({required this.book, required this.checkup, required this.check});
  final Book book;
  final Checkup checkup;
  final BusinessCheck check;

  @override
  State<_CheckRow> createState() => _CheckRowState();
}

class _CheckRowState extends State<_CheckRow> {
  bool _busy = false;

  BusinessCheck get k => widget.check;

  Future<void> _answer(String answer) async {
    setState(() => _busy = true);
    try {
      await widget.book.answerCheck(widget.checkup.id, k.id, answer);
      Feel.commit();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.t(InvestCheckups.answerSaved))));
      }
    } on Failure catch (f) {
      if (mounted) _explain(context, f);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    final ok = await confirm(
      context,
      title: context.t(InvestCheckups.removeAsk),
      body: k.question,
      confirmLabel: context.t(InvestCheckups.remove),
      cancelLabel: context.t(InvestCheckups.cancel),
      destructive: true,
    );
    if (!ok || !mounted) return;
    String? reason;
    while (mounted) {
      try {
        await widget.book.removeCheck(widget.checkup.id, k.id, reason: reason);
        Feel.warning();
        return;
      } on Failure catch (f) {
        if (!mounted) return;
        // A reached one: removing it is a rewrite, and its reason is kept.
        if (f.kind == FailureKind.rejected && f.code == 'rewrite_reason_required') {
          reason = await askRewriteReason(context, confirm: InvestCheckups.remove);
          if (reason == null) return;
          continue;
        }
        _explain(context, f);
        return;
      }
    }
  }

  String _status(BuildContext context) {
    final a = k.answer;
    if (k.firedAs != null) return context.t(InvestCheckups.reached);
    if (a == null) return context.t(InvestCheckups.notYet);
    final word = context.t(InvestCheckups.answerWord[a] ?? Msg(a, a));
    if (k.due) return context.tf(InvestCheckups.dueAgain, {'a': word});
    return context.tf(InvestCheckups.lastNext, {
      'a': word,
      'day': _day(context, k.answeredAt ?? ''),
      'date': _day(context, k.dueAt),
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final reached = k.firedAs != null;
    return Padding(
      key: ValueKey('check-${k.id}'),
      padding: const EdgeInsets.only(top: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.t(
                        k.bucket == 'break' ? InvestCheckups.tagBreak : InvestCheckups.tagDrift,
                      ),
                      style: TextStyle(color: t.text3, fontSize: TypeScale.label),
                    ),
                    Text(k.question),
                    if (triggerDetail(context, k) case final d when d.isNotEmpty)
                      Text(
                        d,
                        key: ValueKey('check-detail-${k.id}'),
                        style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
                      ),
                    Text(
                      _status(context),
                      style: TextStyle(
                        color: reached
                            ? t.status(k.firedAs == 'break' ? 'broken' : 'drifting')
                            : t.text3,
                        fontSize: TypeScale.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey('edit-check-${k.id}'),
                tooltip: context.t(InvestThesis.editCheck),
                onPressed: _busy
                    ? null
                    : () => showInvestForm<void>(
                        context,
                        CheckForm(book: widget.book, checkup: widget.checkup, existing: k),
                      ),
                icon: Icon(LucideIcons.pencil, size: 18, color: t.text3),
              ),
              IconButton(
                key: ValueKey('remove-${k.id}'),
                tooltip: context.t(InvestCheckups.remove),
                onPressed: _busy ? null : _remove,
                icon: Icon(LucideIcons.x, size: 18, color: t.text3),
              ),
            ],
          ),
          if (k.due) ...[
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final (answer, label) in [
                  ('yes', InvestCheckups.ansYes),
                  ('no', InvestCheckups.ansNo),
                  ('unsure', InvestCheckups.ansUnsure),
                ])
                  OutlinedButton(
                    key: ValueKey('answer-${k.id}-$answer'),
                    onPressed: _busy ? null : () => _answer(answer),
                    child: Text(context.t(label)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// `HH:mm` / `HH h mm` of an RFC 3339 time, on the device's clock.
String _time(BuildContext context, String iso) {
  final t = DateTime.tryParse(iso)?.toLocal();
  if (t == null) return '';
  final h = t.hour.toString().padLeft(2, '0');
  final m = t.minute.toString().padLeft(2, '0');
  return context.isFrench ? '$h h $m' : '$h:$m';
}

/// A check-up's history, newest first, under the holder's own days: what
/// was added, edited (and what moved in its checks and drivers), each
/// answer, each status the daily check gave it, and why it was
/// rewritten. A status change or an answer is marked; a routine edit
/// stays quiet. Read-only: the log can't be rewritten.
class CheckupHistory extends StatefulWidget {
  const CheckupHistory({super.key, required this.book, required this.checkup});
  final Book book;
  final Checkup checkup;

  @override
  State<CheckupHistory> createState() => _CheckupHistoryState();
}

class _CheckupHistoryState extends State<CheckupHistory> {
  Future<List<CheckupHistoryEntry>>? _entries;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _entries ??= widget.book.checkupHistory(widget.checkup.id, context.isFrench ? 'fr' : 'en');
  }

  String _headline(BuildContext context, CheckupHistoryEntry e) {
    String kind(String k) => context.t(InvestThesis.histKind[k] ?? Msg(k, k));
    switch (e.kind) {
      case 'filed':
        final role = InvestCheckups.intent[e.intent];
        return role == null
            ? kind('filed')
            : context.tf(InvestThesis.histFiledAs, {'role': context.t(role)});
      case 'answered':
        final a = InvestCheckups.answerWord[e.answer];
        return a == null
            ? kind('answered')
            : context.tf(InvestThesis.histAnsweredA, {'a': context.t(a)});
      case 'edited' || 'rewritten':
        final fields = <String>{
          for (final f in e.fields)
            context.t(InvestThesis.histField[f] ?? InvestThesis.histFieldOther),
        };
        final base = fields.isEmpty ? kind(e.kind) : '${kind(e.kind)} ${fields.join(', ')}';
        return e.saves > 1
            ? '$base · ${context.tf(InvestThesis.histSaves, {'n': '${e.saves}'})}'
            : base;
      default:
        return kind(e.kind);
    }
  }

  List<String> _lines(BuildContext context, CheckupHistoryEntry e) {
    String part(List<String> list, Msg one, Msg many) => list.isEmpty
        ? ''
        : list.length == 1
        ? context.tf(one, {'name': list.single})
        : context.tf(many, {'n': '${list.length}'});
    return [
      if (e.kind == 'answered' && e.question != null) e.question!,
      for (final d in e.diffs)
        [
          part(d.added, InvestThesis.histAddedOne, InvestThesis.histAddedMany),
          part(d.removed, InvestThesis.histRemovedOne, InvestThesis.histRemovedMany),
          part(d.changed, InvestThesis.histChangedOne, InvestThesis.histChangedMany),
        ].where((x) => x.isNotEmpty).join(' · '),
      if (e.kind == 'rewritten' && e.reason != null)
        context.tf(InvestThesis.histWhy, {'reason': e.reason!}),
      if (e.statusTo case final to?)
        '${context.t(statusLabel(e.statusFrom ?? 'unscanned'))} → ${context.t(statusLabel(to))}',
    ].where((x) => x.isNotEmpty).toList();
  }

  Widget _row(BuildContext context, CheckupHistoryEntry e) {
    final t = DutivaTokens.of(context);
    final key = e.answer ?? e.statusTo ?? '';
    final dot = switch (key) {
      'yes' || 'healthy' => t.status('healthy'),
      'no' || 'unsure' || 'drifting' => t.status('drifting'),
      'broken' => t.status('broken'),
      _ => t.text3,
    };
    return Padding(
      key: ValueKey('history-${e.id}'),
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(
              _time(context, e.createdAt),
              style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6, right: Space.sm),
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: e.marked ? dot : Colors.transparent,
                border: Border.all(color: e.marked ? dot : t.line),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _headline(context, e),
                  style: TextStyle(
                    color: e.marked ? t.text1 : t.text2,
                    fontWeight: e.marked ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                for (final l in _lines(context, e))
                  Text(
                    l,
                    style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.lg),
      child: FutureBuilder<List<CheckupHistoryEntry>>(
        future: _entries,
        builder: (context, snap) {
          final note = switch (snap) {
            AsyncSnapshot(hasError: true) => InvestThesis.histError,
            AsyncSnapshot(hasData: false) => InvestThesis.histLoading,
            AsyncSnapshot(data: final d?) when d.isEmpty => InvestThesis.histEmpty,
            _ => null,
          };
          final days = <(String, List<CheckupHistoryEntry>)>[];
          for (final e in snap.data ?? const <CheckupHistoryEntry>[]) {
            final day = _dayOf(e.createdAt);
            if (days.isNotEmpty && days.last.$1 == day) {
              days.last.$2.add(e);
            } else {
              days.add((day, [e]));
            }
          }
          return Column(
            key: const ValueKey('checkup-history'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.tf(InvestThesis.historyTitle, {'symbol': widget.checkup.symbol}),
                style: const TextStyle(fontSize: TypeScale.title, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: Space.md),
              if (note != null)
                Text(context.t(note), style: TextStyle(color: snap.hasError ? t.neg : t.text3)),
              for (final (day, entries) in days) ...[
                Padding(
                  padding: const EdgeInsets.only(top: Space.sm, bottom: Space.xs),
                  child: Text(
                    formatDay(day, french: context.isFrench),
                    style: TextStyle(color: t.text2, fontWeight: FontWeight.w600),
                  ),
                ),
                for (final e in entries) _row(context, e),
              ],
              const SizedBox(height: Space.md),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  key: const ValueKey('history-close'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(context.t(InvestThesis.histClose)),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _GoalsCard extends StatelessWidget {
  const _GoalsCard({required this.book, required this.goals});
  final Book book;
  final List<InvestGoal> goals;

  String _num(BuildContext context, InvestGoal g, String n) => switch (g.metric) {
    'book_value' => formatMoney(n, 'CAD', french: context.isFrench),
    'position_count' => n,
    _ => formatPct(n, french: context.isFrench),
  };

  String? _reason(BuildContext context, InvestGoal g) {
    final observed = g.observed;
    if (g.shown == 'unscanned' || observed == null) return null;
    // On an anxious day the portfolio's value hides; shares stay.
    if (g.metric == 'book_value' && book.amountsHidden) return null;
    final now = _num(context, g, observed);
    final x = _num(context, g, g.target);
    final target = context.tf(g.op == 'gte' ? InvestCheckups.atLeast : InvestCheckups.atMost, {
      'x': x,
    });
    final by = g.deadline == null ? null : formatDay(g.deadline!, french: context.isFrench);
    final args = {'now': now, 'target': target, 'x': x, 'by': by ?? ''};
    final up = g.op == 'gte';
    return context.tf(switch (g.shown) {
      'achieved' => InvestCheckups.goalAchieved,
      'missed' => InvestCheckups.goalMissed,
      'behind' when by != null =>
        up ? InvestCheckups.goalBehindUpBy : InvestCheckups.goalBehindDownBy,
      'behind' => up ? InvestCheckups.goalBehindUp : InvestCheckups.goalBehindDown,
      _ when by != null => InvestCheckups.goalNowBy,
      _ => InvestCheckups.goalNow,
    }, args);
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Card(
      key: const ValueKey('goals'),
      margin: const EdgeInsets.only(bottom: Space.lg),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(InvestCheckups.goals),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (goals.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: Space.sm),
                child: Text(context.t(InvestThesis.goalsNone), style: TextStyle(color: t.text2)),
              ),
            for (final g in goals)
              InkWell(
                key: ValueKey('goal-${g.id}'),
                onTap: () => showInvestForm<void>(context, GoalForm(book: book, existing: g)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: Space.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [StatusChip(g.shown), Text('“${g.title}”')],
                      ),
                      Text(
                        context.t(InvestCheckups.metric[g.metric] ?? Msg(g.metric, g.metric)),
                        style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                      ),
                      if (_reason(context, g) case final r?)
                        Text(r, style: TextStyle(color: t.text2)),
                    ],
                  ),
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('goal-add'),
                onPressed: () => showInvestForm<void>(context, GoalForm(book: book)),
                icon: const Icon(LucideIcons.plus, size: 16),
                label: Text(context.t(InvestThesis.goalAdd)),
              ),
            ),
            Text(
              context.t(InvestCheckups.goalsNote),
              style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
            ),
          ],
        ),
      ),
    );
  }
}

/// A topic not looked at in this many days says so.
const _staleDays = 45;

class _TopicsCard extends StatefulWidget {
  const _TopicsCard({required this.book, required this.topics, required this.holdings});
  final Book book;
  final List<ScanTopic> topics;
  final List<String> holdings;

  @override
  State<_TopicsCard> createState() => _TopicsCardState();
}

class _TopicsCardState extends State<_TopicsCard> {
  final _busy = <String>{};

  bool _stale(ScanTopic s) {
    final at = DateTime.tryParse(s.lastReviewedAt ?? '');
    return at == null || DateTime.now().difference(at).inDays > _staleDays;
  }

  Future<void> _looked(ScanTopic s) async {
    final messenger = ScaffoldMessenger.of(context);
    final done = context.t(InvestThesis.topicLookedDone);
    setState(() => _busy.add(s.id));
    try {
      await widget.book.reviewTopic(s.id);
      Feel.selection();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(done)));
    } on Failure catch (f) {
      if (mounted) {
        final msg = f.kind == FailureKind.offline ? InvestCheckups.writeOffline : failureMessage(f);
        messenger.showSnackBar(SnackBar(content: Text(context.t(msg))));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(s.id));
    }
  }

  void _open(BuildContext context, [ScanTopic? s]) => showInvestForm<void>(
    context,
    TopicForm(book: widget.book, holdings: widget.holdings, existing: s),
  );

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final topics = widget.topics;
    final stale = topics.where(_stale).length;
    return Card(
      key: const ValueKey('topics'),
      margin: const EdgeInsets.only(bottom: Space.lg),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(InvestCheckups.topics),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(
              context.t(InvestThesis.topicsPurpose),
              style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
            ),
            if (topics.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: Space.sm),
                child: Text(context.t(InvestThesis.topicsNone), style: TextStyle(color: t.text2)),
              ),
            if (stale > 0)
              Padding(
                padding: const EdgeInsets.only(top: Space.sm),
                child: Text(
                  context.tf(stale == 1 ? InvestThesis.topicStaleOne : InvestThesis.topicStale, {
                    'n': '$stale',
                  }),
                  key: const ValueKey('topics-stale'),
                  style: TextStyle(color: t.status('drifting')),
                ),
              ),
            for (final s in topics)
              InkWell(
                key: ValueKey('topic-${s.id}'),
                onTap: () => _open(context, s),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.sm),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.note ??
                                  context.t(InvestCheckups.theme[s.theme] ?? Msg(s.theme, s.theme)),
                            ),
                            Text(
                              [
                                context.t(InvestCheckups.theme[s.theme] ?? Msg(s.theme, s.theme)),
                                context.t(
                                  InvestCheckups.direction[s.direction] ??
                                      Msg(s.direction, s.direction),
                                ),
                                if (s.symbols.isEmpty)
                                  context.t(InvestCheckups.wholePortfolio)
                                else
                                  s.symbols.join(', '),
                                if (s.lastReviewedAt case final at?)
                                  context.tf(InvestThesis.topicLastLooked, {
                                    'day': _day(context, at),
                                  }),
                              ].join(' · '),
                              style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                            ),
                          ],
                        ),
                      ),
                      if (_stale(s))
                        TextButton(
                          key: ValueKey('topic-looked-${s.id}'),
                          onPressed: _busy.contains(s.id) ? null : () => _looked(s),
                          child: Text(context.t(InvestThesis.topicLooked)),
                        ),
                    ],
                  ),
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('topic-add'),
                onPressed: () => _open(context),
                icon: const Icon(LucideIcons.plus, size: 16),
                label: Text(context.t(InvestThesis.topicAdd)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One shared alert condition and the positions that fired it. A heavy
/// week files the same sentence once per position ("my gain or loss since
/// I bought is below…" eight times over); the roll-up reads the condition
/// once and lists the positions under it, so ten alerts scan as two.
class _AlertGroup {
  const _AlertGroup({required this.condition, required this.members});
  final String condition;
  final List<InvestAlert> members;
}

/// Groups [alerts] by their condition sentence: the text after the
/// symbol's dash, up to the observed-value sentence ("Today it's…",
/// « Aujourd'hui… »). An alert that matches neither part keeps its whole
/// text as the key and stands alone — grouping never invents structure.
List<_AlertGroup> _groupAlerts(List<InvestAlert> alerts) {
  String key(InvestAlert a) {
    var body = a.text;
    final symbol = a.symbol;
    if (symbol != null && body.startsWith('$symbol — ')) {
      body = body.substring(symbol.length + 3);
    }
    for (final marker in const [' Today it', ' Aujourd']) {
      final at = body.indexOf(marker);
      if (at > 0) return body.substring(0, at + 1).trim();
    }
    return body.trim();
  }

  final groups = <String, List<InvestAlert>>{};
  for (final a in alerts) {
    groups.putIfAbsent(key(a), () => []).add(a);
  }
  return [for (final e in groups.entries) _AlertGroup(condition: e.key, members: e.value)];
}

/// The position's own line inside a roll-up: the symbol and what was
/// observed, without repeating the condition.
String _alertMemberLine(InvestAlert a) {
  var body = a.text;
  final symbol = a.symbol;
  if (symbol != null && body.startsWith('$symbol — ')) {
    body = body.substring(symbol.length + 3);
  }
  for (final marker in const [' Today it', ' Aujourd']) {
    final at = body.indexOf(marker);
    if (at > 0) {
      final observed = body.substring(at).trim();
      return symbol != null ? '$symbol — $observed' : observed;
    }
  }
  return a.text;
}

class _AlertsCard extends StatelessWidget {
  const _AlertsCard({required this.book, required this.alerts, required this.rules});
  final Book book;
  final List<InvestAlert> alerts;
  final List<AlertRule> rules;

  Future<void> _triage(BuildContext context, String id, String status) async {
    try {
      await book.setAlertStatus(id, status);
      Feel.selection();
    } on Failure catch (f) {
      if (context.mounted) _explain(context, f);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Card(
      key: const ValueKey('alerts'),
      margin: const EdgeInsets.only(bottom: Space.lg),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(InvestCheckups.alerts),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (alerts.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: Space.sm),
                child: Text(context.t(InvestCheckups.alertsNone), style: TextStyle(color: t.text2)),
              ),
            // Bounded: the newest few, the rest behind a count — a heavy
            // week of alerts never buries the rules below.
            Builder(
              builder: (context) {
                final groups = _groupAlerts(alerts);
                return CappedList(
                  key: const ValueKey('alerts-cap'),
                  count: groups.length,
                  cap: 3,
                  showAllLabel: () => cappedShowAll(context, groups.length),
                  showFewerLabel: context.t(InvestCommon.showFewer),
                  row: (i) {
                    final group = groups[i];
                    return Padding(
                      padding: const EdgeInsets.only(top: Space.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (group.members.length > 1)
                            Padding(
                              padding: const EdgeInsets.only(bottom: Space.xs),
                              child: Text(
                                group.condition,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                          for (final a in group.members)
                            Padding(
                              padding: const EdgeInsets.only(top: Space.xs),
                              child: Row(
                                key: ValueKey('alert-${a.id}'),
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          group.members.length > 1 ? _alertMemberLine(a) : a.text,
                                          style: TextStyle(
                                            fontWeight: a.status == 'new'
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                          ),
                                        ),
                                        Text(
                                          _day(context, a.createdAt),
                                          style: TextStyle(
                                            color: t.text3,
                                            fontSize: TypeScale.bodySmall,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (a.status == 'new')
                                    TextButton(
                                      key: ValueKey('alert-seen-${a.id}'),
                                      onPressed: () => _triage(context, a.id, 'acknowledged'),
                                      child: Text(context.t(InvestCheckups.seen)),
                                    ),
                                  TextButton(
                                    key: ValueKey('alert-dismiss-${a.id}'),
                                    onPressed: () => _triage(context, a.id, 'dismissed'),
                                    child: Text(context.t(InvestCheckups.dismiss)),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
            const SizedBox(height: Space.lg),
            // The rules are the machine room: there when the holder wants
            // them, closed when nothing needs them — a run that failed
            // opens the section on its own.
            Disclosure(
              key: const ValueKey('rules-section'),
              toggleKey: 'rules-toggle',
              title: context.t(InvestCheckups.rules),
              count: scanCount(context, rules.length),
              open: rules.any((r) => r.lastRunStatus != null && r.lastRunStatus != 'ok'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (rules.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.sm),
                      child: Text(
                        context.t(InvestCheckups.rulesNone),
                        style: TextStyle(color: t.text2),
                      ),
                    ),
                  for (final r in rules) _RuleRow(book: book, rule: r),
                  const SizedBox(height: Space.sm),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: const ValueKey('rule-add'),
                      onPressed: () => showInvestForm<void>(context, RuleForm(book: book)),
                      icon: const Icon(LucideIcons.plus, size: 16),
                      label: Text(context.t(InvestCheckups.ruleAdd)),
                    ),
                  ),
                  Text(
                    context.t(InvestCheckups.rulesNote),
                    style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One alert rule: what it watches for, when it last ran, a switch to
/// turn it on or off, and the way to change it.
class _RuleRow extends StatefulWidget {
  const _RuleRow({required this.book, required this.rule});
  final Book book;
  final AlertRule rule;

  @override
  State<_RuleRow> createState() => _RuleRowState();
}

class _RuleRowState extends State<_RuleRow> {
  bool _busy = false;

  Future<void> _toggle(bool on) async {
    setState(() => _busy = true);
    try {
      await widget.book.setRuleEnabled(widget.rule.id, on);
      Feel.selection();
    } on Failure catch (f) {
      if (mounted) {
        final msg = f.kind == FailureKind.offline ? InvestCheckups.writeOffline : failureMessage(f);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.t(msg))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final r = widget.rule;
    final when = r.conditions.map((c) => c.title).where((x) => x.isNotEmpty).join(' · ');
    return InkWell(
      key: ValueKey('rule-${r.id}'),
      onTap: () => showInvestForm<void>(context, RuleForm(book: widget.book, existing: r)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.sm),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.name),
                  if (when.isNotEmpty) Text(when, style: TextStyle(color: t.text2)),
                  Text(
                    [
                      if (r.enabled)
                        context.t(InvestCheckups.cadence[r.cadence] ?? Msg(r.cadence, r.cadence))
                      else
                        context.t(InvestCheckups.ruleOff),
                      if (r.lastRunAt case final at?)
                        context.tf(InvestCheckups.ruleLastRun, {'day': _day(context, at)})
                      else
                        context.t(InvestCheckups.ruleNeverRan),
                      if (r.lastRunStatus case final s? when s != 'ok') context.t(statusLabel(s)),
                    ].join(' · '),
                    style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                  ),
                ],
              ),
            ),
            Switch.adaptive(
              key: ValueKey('rule-switch-${r.id}'),
              value: r.enabled,
              onChanged: _busy ? null : _toggle,
            ),
          ],
        ),
      ),
    );
  }
}

/// Today: every holding by its check-up's state, what needs a look
/// first; and how many questions wait, with the way to them.
class HeldByStateCard extends StatelessWidget {
  const HeldByStateCard({super.key, required this.book, required this.openCheckups});
  final Book book;
  final VoidCallback openCheckups;

  static const _groups = [
    ('look', ['broken', 'drifting'], InvestCommon.groupNeedsLook),
    ('finish', ['not_ready'], InvestCommon.groupToFinish),
    ('awaiting', ['awaiting'], InvestCommon.groupAwaiting),
    ('unscanned', ['unscanned'], InvestCommon.groupNotChecked),
    ('ok', ['healthy'], InvestCommon.groupOnTrack),
  ];

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final hideCounts = AccessScope.of(context).hideCounts;
    final v = book.checkupsIn(french: context.isFrench);
    if (v == null || v.held.isEmpty) return const SizedBox.shrink();
    final needsLook = v.held.any(
      (h) => h.state == 'broken' || h.state == 'drifting' || h.state == 'not_ready',
    );
    return Card(
      key: const ValueKey('held-by-state'),
      margin: const EdgeInsets.only(bottom: Space.lg),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        // Reference starts closed behind one counted line; it opens on its
        // own only when a holding needs a look or finishing. The detailed
        // scan itself stays in Check-ups.
        child: Disclosure(
          key: const ValueKey('held-by-state-disclosure'),
          toggleKey: 'held-by-state-toggle',
          title: context.t(InvestCheckups.heldTitle),
          count: scanCount(context, v.held.length),
          open: needsLook,
          child: Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (key, states, label) in _groups)
                  if (v.held.where((h) => states.contains(h.state)).toList() case final hs
                      when hs.isNotEmpty) ...[
                    const SizedBox(height: Space.md),
                    Text(
                      context.t(label),
                      key: ValueKey('held-$key'),
                      style: TextStyle(color: t.status(states.first), fontWeight: FontWeight.w600),
                    ),
                    Text(
                      hs
                          .map(
                            (h) => h.checkupId == null
                                ? '${h.symbol} (${context.t(InvestCheckups.noCheckup)})'
                                : h.symbol,
                          )
                          .join(', '),
                      style: TextStyle(color: t.text2),
                    ),
                  ],
                if (v.waiting > 0) ...[
                  const SizedBox(height: Space.md),
                  Text(
                    hideCounts
                        ? context.t(S.checksWaitingSome)
                        : v.waiting == 1
                        ? context.t(InvestCheckups.attnOne)
                        : context.tf(InvestCheckups.attnMany, {'n': '${v.waiting}'}),
                    key: const ValueKey('checks-waiting'),
                  ),
                ],
                const SizedBox(height: Space.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    key: const ValueKey('open-checkups'),
                    onPressed: openCheckups,
                    child: Text(context.t(InvestCheckups.openCheckups)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
