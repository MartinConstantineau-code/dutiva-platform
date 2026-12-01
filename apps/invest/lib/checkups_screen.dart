// Check-ups: why the holder owns each holding (phase 2 of
// docs/plans/invest-native.md). One card per check-up with the server's
// status, the reason in words, and its business checks to answer; then
// goals, topics, alerts and the holder's alert rules. Every status is the
// server's; the core says which to show and when each question comes
// back. An unanswered check never reads as fine (D15), and "Not sure yet"
// is a fine answer. Answers need a connection: they are never queued.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'book.dart';
import 'checkup_forms.dart';
import 'failures.dart';
import 'headlines.dart';
import 'strings.dart';

/// `YYYY-MM-DD` of an RFC 3339 time, on the device's calendar.
String _dayOf(String iso) {
  final t = DateTime.tryParse(iso)?.toLocal();
  if (t == null) return iso;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)}';
}

String _day(BuildContext context, String iso) => formatDay(_dayOf(iso), french: context.isFrench);

/// The sentence under a check-up's status (the web's `thesisReason`).
String checkupReason(BuildContext context, Checkup c) {
  final r = c.reason;
  final n = {'n': '${r.waiting}'};
  final q = {'q': r.question ?? ''};
  final base = switch (r.kind) {
    'waiting' =>
      r.waiting == 1 ? context.t(InvestCheckups.gapsOne) : context.tf(InvestCheckups.gapsMany, n),
    'ok_waiting' =>
      r.waiting == 1 ? context.t(InvestCheckups.okButOne) : context.tf(InvestCheckups.okButMany, n),
    'reached' => context.tf(switch ((r.bucket, r.answer)) {
      ('break', 'no') => InvestCheckups.reachedBreakNo,
      ('break', _) => InvestCheckups.reachedBreakUnsure,
      (_, 'no') => InvestCheckups.reachedDriftNo,
      _ => InvestCheckups.reachedDriftUnsure,
    }, q),
    'healing' =>
      r.healLeft <= 1
          ? context.t(InvestCheckups.healingOne)
          : context.tf(InvestCheckups.healingMany, {'n': '${r.healLeft}'}),
    _ => context.t(switch (c.shown) {
      'healthy' => InvestCommon.verdictOk,
      'awaiting' => InvestCommon.verdictAwaiting,
      _ => InvestCommon.verdictNotChecked,
    }),
  };
  final by = c.decideBy;
  if (by == null) return base;
  return '$base ${context.tf(InvestCheckups.decideBy, {'date': formatDay(by, french: context.isFrench)})}';
}

/// A status in its one fixed colour: a small outlined chip.
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final c = t.status(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: c),
      ),
      child: Text(
        context.t(statusLabel(status)),
        style: TextStyle(color: c, fontSize: TypeScale.label, fontWeight: FontWeight.w600),
      ),
    );
  }
}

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
              for (final c in v.checkups) _CheckupCard(book: book, checkup: c),
              if (v.goals.isNotEmpty) _GoalsCard(book: book, goals: v.goals),
              if (v.topics.isNotEmpty) _TopicsCard(topics: v.topics),
              _AlertsCard(book: book, alerts: v.alerts, rules: v.rules),
            ],
          ],
        );
      },
    );
  }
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

  Future<void> _add(BuildContext context) => _showAddCheck(context, book, checkup);

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final c = checkup;
    final role = InvestCheckups.intent[c.intent];
    final due = c.checks.where((k) => k.due).length;
    return Card(
      key: ValueKey('checkup-${c.id}'),
      margin: const EdgeInsets.only(bottom: Space.lg),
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
              checkupReason(context, c),
              key: ValueKey('reason-${c.id}'),
              style: TextStyle(color: t.text2),
            ),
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
              for (final k in c.checks) _CheckRow(book: book, checkup: c, check: k),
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

/// The form for a new question: a sheet on phones, a dialog when wide.
Future<void> _showAddCheck(BuildContext context, Book book, Checkup checkup) {
  final form = _AddCheckForm(book: book, checkup: checkup);
  if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
    return showDialog(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: form),
      ),
    );
  }
  return showModalBottomSheet(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
      child: SafeArea(top: false, child: SingleChildScrollView(child: form)),
    ),
  );
}

class _AddCheckForm extends StatefulWidget {
  const _AddCheckForm({required this.book, required this.checkup});
  final Book book;
  final Checkup checkup;

  @override
  State<_AddCheckForm> createState() => _AddCheckFormState();
}

class _AddCheckFormState extends State<_AddCheckForm> {
  final _question = TextEditingController();
  String _bucket = 'drift';
  Msg? _error;
  bool _busy = false;

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final q = _question.text.trim();
    if (q.isEmpty || q.characters.length > 200) {
      setState(() => _error = InvestCheckups.questionInvalid);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.book.addCheck(widget.checkup.id, q, _bucket);
      Feel.commit();
      if (mounted) Navigator.pop(context);
    } on Failure catch (f) {
      if (!mounted) return;
      setState(
        () => _error = switch (f.code) {
          'check_question' => InvestCheckups.questionInvalid,
          'check_max' => InvestCheckups.max,
          _ when f.kind == FailureKind.offline => InvestCheckups.offline,
          _ => failureMessage(f),
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${context.t(InvestCheckups.add)} · ${widget.checkup.symbol}',
            style: const TextStyle(fontSize: TypeScale.title, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const ValueKey('check-question'),
            controller: _question,
            maxLength: 200,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: context.t(InvestCheckups.questionLabel),
              hintText: context.t(InvestCheckups.questionHint),
            ),
          ),
          const SizedBox(height: Space.sm),
          Text(context.t(InvestCheckups.kindLabel), style: TextStyle(color: t.text2)),
          const SizedBox(height: Space.sm),
          AdaptiveChoice<String>(
            options: {
              'break': context.t(InvestCheckups.kindBreak),
              'drift': context.t(InvestCheckups.kindDrift),
            },
            selected: _bucket,
            onChanged: _busy ? null : (b) => setState(() => _bucket = b),
          ),
          if (_error case final e?) ...[
            const SizedBox(height: Space.md),
            Text(
              context.tf(e, {'n': '8'}),
              key: const ValueKey('check-error'),
              style: TextStyle(color: t.neg),
            ),
          ],
          const SizedBox(height: Space.lg),
          FilledButton(
            key: const ValueKey('check-save'),
            onPressed: _busy ? null : _save,
            child: Text(context.t(InvestCheckups.save)),
          ),
        ],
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
            for (final g in goals) ...[
              const SizedBox(height: Space.md),
              Wrap(
                spacing: Space.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [StatusChip(g.shown), Text('“${g.title}”')],
              ),
              Text(
                context.t(InvestCheckups.metric[g.metric] ?? Msg(g.metric, g.metric)),
                style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
              ),
              if (_reason(context, g) case final r?) Text(r, style: TextStyle(color: t.text2)),
            ],
            const SizedBox(height: Space.md),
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

class _TopicsCard extends StatelessWidget {
  const _TopicsCard({required this.topics});
  final List<ScanTopic> topics;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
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
            for (final s in topics) ...[
              const SizedBox(height: Space.md),
              Text(s.note ?? context.t(InvestCheckups.theme[s.theme] ?? Msg(s.theme, s.theme))),
              Text(
                [
                  context.t(InvestCheckups.theme[s.theme] ?? Msg(s.theme, s.theme)),
                  context.t(InvestCheckups.direction[s.direction] ?? Msg(s.direction, s.direction)),
                  if (s.symbols.isEmpty)
                    context.t(InvestCheckups.wholePortfolio)
                  else
                    s.symbols.join(', '),
                  if (s.lastReviewedAt case final at?) _day(context, at),
                ].join(' · '),
                style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
              ),
            ],
          ],
        ),
      ),
    );
  }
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
            for (final a in alerts) ...[
              const SizedBox(height: Space.md),
              Row(
                key: ValueKey('alert-${a.id}'),
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          a.text,
                          style: TextStyle(
                            fontWeight: a.status == 'new' ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                        Text(
                          _day(context, a.createdAt),
                          style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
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
            ],
            const SizedBox(height: Space.lg),
            Text(
              context.t(InvestCheckups.rules),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (rules.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: Space.sm),
                child: Text(context.t(InvestCheckups.rulesNone), style: TextStyle(color: t.text2)),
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
    ('awaiting', ['awaiting'], InvestCommon.groupAwaiting),
    ('unscanned', ['unscanned'], InvestCommon.groupNotChecked),
    ('ok', ['healthy'], InvestCommon.groupOnTrack),
  ];

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final v = book.checkupsIn(french: context.isFrench);
    if (v == null || v.held.isEmpty) return const SizedBox.shrink();
    return Card(
      key: const ValueKey('held-by-state'),
      margin: const EdgeInsets.only(bottom: Space.lg),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(InvestCheckups.heldTitle),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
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
                v.waiting == 1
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
    );
  }
}
