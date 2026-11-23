// The Charter (phase 5 of docs/plans/invest-native.md): the holder's own
// plan, the server's read of it, drop mode, the decision log, a risk
// edit's wait and signing a draft. Every state is the server's. In drop
// mode Today opens plan-first (`DropCard`): the holder's own words for
// this drop come before any number. Writing it (phase 8) opens the
// builder (`charter_builder.dart`); signing a draft, confirming or
// withdrawing a waiting edit and answering a decision happen here,
// straight to the server.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'book.dart';
import 'charter_builder.dart';
import 'charter_review.dart';
import 'failures.dart';

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

void _explain(BuildContext context, Failure f) => _say(
  context,
  context.t(f.kind == FailureKind.offline ? InvestCharter.offline : failureMessage(f)),
);

String _pct(BuildContext context, String? p) => formatPct(p ?? '', french: context.isFrench);

String _day(BuildContext context, String iso) {
  final d = iso.length >= 10 ? iso.substring(0, 10) : iso;
  return formatDay(d, french: context.isFrench);
}

Future<void> openCharter(BuildContext context, Book book) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CharterScreen(book: book)));

/// Today in drop mode: the plan first, in the holder's own words.
class DropCard extends StatelessWidget {
  const DropCard({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    final c = book.charter;
    final fired = c?.fired;
    if (c == null || !book.dropMode || fired == null) return const SizedBox.shrink();
    final t = DutivaTokens.of(context);
    return Card(
      key: const ValueKey('drop-card'),
      margin: const EdgeInsets.only(bottom: Space.lg),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.panel),
        side: BorderSide(color: t.signal, width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(InvestCharter.dropKicker),
              style: TextStyle(
                color: t.signal,
                fontSize: TypeScale.label,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: Space.sm),
            Text(
              c.drawdownPct == null || book.amountsHidden
                  ? context.tf(InvestCharter.dropLineNoPct, {
                      'line': _pct(context, fired.drawdownPct),
                    })
                  : context.tf(InvestCharter.dropLine, {
                      'pct': _pct(context, c.drawdownPct),
                      'line': _pct(context, fired.drawdownPct),
                    }),
            ),
            const SizedBox(height: Space.sm),
            Text(
              '“${fired.words}”',
              style: const TextStyle(fontSize: TypeScale.title, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: Space.sm),
            Text(context.t(InvestCharter.dropCalm), style: TextStyle(color: t.text2)),
            const SizedBox(height: Space.md),
            FilledButton.icon(
              onPressed: () => openCharter(context, book),
              icon: const Icon(LucideIcons.scrollText, size: 18),
              label: Text(context.t(InvestCharter.openCharter)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Your plan's way in: the Charter's state in a line.
class CharterCard extends StatelessWidget {
  const CharterCard({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final c = book.charter;
    final state = c?.state ?? 'none';
    final due = c?.due ?? 0;
    return Card(
      key: const ValueKey('charter-card'),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        minTileHeight: 64,
        leading: Icon(LucideIcons.scrollText, color: t.signal),
        title: Text(context.t(InvestCharter.title)),
        subtitle: Text(
          [
            context.t(InvestCharter.states[state] ?? Msg(state, state)),
            if (due > 0) context.tf(InvestCharter.decisionsDue, {'n': '$due'}),
          ].join(' · '),
          style: TextStyle(color: state == 'in_policy' ? t.text2 : t.warn),
        ),
        trailing: Icon(LucideIcons.chevronRight, color: t.text3),
        onTap: () => openCharter(context, book),
      ),
    );
  }
}

class CharterScreen extends StatelessWidget {
  const CharterScreen({super.key, required this.book});
  final Book book;

  Future<void> _do(BuildContext context, Future<void> Function() call, Msg done) async {
    try {
      await call();
      Feel.commit();
      if (context.mounted) _say(context, context.t(done));
    } on Failure catch (f) {
      if (context.mounted) _explain(context, f);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final t = DutivaTokens.of(context);
        final c = book.charter;
        final state = c?.state ?? 'none';
        Widget heading(Msg m) => Padding(
          padding: const EdgeInsets.only(top: Space.xl, bottom: Space.sm),
          child: Text(
            context.t(m),
            style: TextStyle(fontWeight: FontWeight.w600, color: t.text2),
          ),
        );
        return Scaffold(
          appBar: AppBar(title: Text(context.t(InvestCharter.title))),
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: RefreshIndicator.adaptive(
                onRefresh: book.sync,
                child: ListView(
                  key: const ValueKey('charter-list'),
                  padding: const EdgeInsets.all(Space.lg),
                  children: [
                    Text(context.t(InvestCharter.intro), style: TextStyle(color: t.text2)),
                    const SizedBox(height: Space.lg),
                    DropCard(book: book),
                    Text(
                      context.t(InvestCharter.states[state] ?? Msg(state, state)),
                      key: const ValueKey('charter-state'),
                      style: TextStyle(
                        fontSize: TypeScale.title,
                        fontWeight: FontWeight.w600,
                        color: state == 'in_policy' ? t.text1 : t.warn,
                      ),
                    ),
                    if (c != null && c.version != null && c.signedAt != null)
                      Text(
                        context.tf(InvestCharter.signedBy, {
                          'v': '${c.version}',
                          'date': _day(context, c.signedAt!),
                          'name': c.signedName ?? '',
                        }),
                        style: TextStyle(color: t.text2),
                      ),
                    if (c?.stale != null && InvestCharter.stale[c!.stale] != null)
                      Text(context.t(InvestCharter.stale[c.stale]!)),
                    _Write(book: book, run: _do),
                    if (c?.waiting case final w?) _Waiting(book: book, waiting: w, run: _do),
                    if (c?.draftId case final draft? when c!.waiting == null)
                      if (book.draft?.ready ?? true)
                        _SignDraft(book: book, draftId: draft, needsReason: c.needsReason)
                      else
                        Padding(
                          padding: const EdgeInsets.only(top: Space.md),
                          child: Text(
                            context.t(InvestCharterBuilder.signBlocked),
                            key: const ValueKey('charter-sign-blocked'),
                            style: TextStyle(color: t.text2),
                          ),
                        ),
                    if (c != null && c.dropLines.isNotEmpty) ...[
                      heading(InvestCharter.dropLines),
                      for (final l in c.dropLines)
                        Card(
                          child: ListTile(
                            title: Text(
                              context.tf(InvestCharter.dropLineRow, {
                                'pct': _pct(context, l.drawdownPct),
                              }),
                            ),
                            subtitle: Text('“${l.words}”'),
                          ),
                        ),
                      if (c.coolingOffHours case final h?)
                        Text(
                          context.tf(InvestCharter.coolingOff, {'h': '$h'}),
                          style: TextStyle(color: t.text2),
                        ),
                    ],
                    if (c != null && c.rules.isNotEmpty) ...[
                      heading(InvestCharter.rules),
                      Card(
                        child: Column(
                          children: [
                            for (final r in c.rules)
                              ListTile(
                                title: Text(
                                  context.tf(InvestCharter.ruleKeys[r.key] ?? Msg(r.key, r.key), {
                                    'ref': r.subject ?? '',
                                  }),
                                ),
                                subtitle: Text(
                                  r.now == null
                                      ? context.tf(InvestCharter.ruleLimit, {'limit': r.limit})
                                      : context.tf(InvestCharter.ruleNow, {
                                          'now': r.now!,
                                          'limit': r.limit,
                                        }),
                                  style: TextStyle(color: t.text2),
                                ),
                                trailing: Text(
                                  context.t(
                                    InvestCharter.ruleStatus[r.status] ?? Msg(r.status, r.status),
                                  ),
                                  style: TextStyle(color: t.status(r.status)),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (c?.annualReview case final day?) ...[
                      const SizedBox(height: Space.lg),
                      Text(context.tf(InvestCharter.review, {'date': _day(context, day)})),
                      if (c!.reviewDue && c.version != null) ...[
                        Text(
                          context.t(InvestCharterBuilder.reviewDueLine),
                          style: TextStyle(color: t.warn),
                        ),
                        const SizedBox(height: Space.sm),
                        FilledButton.icon(
                          key: const ValueKey('charter-review'),
                          onPressed: () => openCharterReview(context, book),
                          icon: const Icon(LucideIcons.listChecks, size: 18),
                          label: Text(context.t(InvestCharterBuilder.reviewStart)),
                        ),
                      ],
                    ],
                    if (c != null && c.decisions.isNotEmpty) ...[
                      heading(InvestCharter.decisions),
                      for (final d in c.decisions) _Decision(book: book, decision: d, run: _do),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

typedef _Run = Future<void> Function(BuildContext, Future<void> Function(), Msg);

/// Writing it: start a Charter, continue the draft, or change the one in
/// force; a draft can be discarded.
class _Write extends StatelessWidget {
  const _Write({required this.book, required this.run});
  final Book book;
  final _Run run;

  Future<void> _start(BuildContext context) async {
    try {
      await book.startCharterDraft();
      Feel.commit();
      if (context.mounted) await openCharterBuilder(context, book);
    } on Failure catch (f) {
      if (context.mounted) _explain(context, f);
    }
  }

  Future<void> _discard(BuildContext context) async {
    final ok = await confirm(
      context,
      title: context.t(InvestCharterBuilder.discardTitle),
      body: context.t(InvestCharterBuilder.discardBody),
      confirmLabel: context.t(InvestCharterBuilder.discardDraft),
      cancelLabel: context.t(InvestCommon.cancel),
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await run(context, book.discardCharterDraft, InvestCharterBuilder.discarded);
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final draft = book.draft;
    final inForce = book.charter?.version != null;
    if (draft == null) {
      return Padding(
        padding: const EdgeInsets.only(top: Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!inForce) Text(context.t(InvestCharterBuilder.sumNone)),
            const SizedBox(height: Space.sm),
            inForce
                ? OutlinedButton.icon(
                    key: const ValueKey('charter-edit'),
                    onPressed: () => _start(context),
                    icon: const Icon(LucideIcons.pencil, size: 18),
                    label: Text(context.t(InvestCharterBuilder.editCharter)),
                  )
                : FilledButton.icon(
                    key: const ValueKey('charter-write'),
                    onPressed: () => _start(context),
                    icon: const Icon(LucideIcons.pencil, size: 18),
                    label: Text(context.t(InvestCharterBuilder.writeCharter)),
                  ),
          ],
        ),
      );
    }
    final errors = draft.findings.where((f) => f.severity == 'error').length;
    return Card(
      key: const ValueKey('charter-draft'),
      margin: const EdgeInsets.only(top: Space.lg),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              draft.ready
                  ? context.t(InvestCharterBuilder.sumDraftReady)
                  : errors == 1
                  ? context.t(InvestCharterBuilder.sumDraftOne)
                  : context.tf(InvestCharterBuilder.sumDraft, {'n': '$errors'}),
              style: TextStyle(color: t.text1),
            ),
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                FilledButton.icon(
                  key: const ValueKey('charter-continue'),
                  onPressed: () => openCharterBuilder(context, book),
                  icon: const Icon(LucideIcons.pencil, size: 18),
                  label: Text(context.t(InvestCharterBuilder.continueDraft)),
                ),
                TextButton(
                  key: const ValueKey('charter-discard'),
                  onPressed: () => _discard(context),
                  style: TextButton.styleFrom(foregroundColor: t.neg),
                  child: Text(context.t(InvestCharterBuilder.discardDraft)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.book, required this.waiting, required this.run});
  final Book book;
  final CharterWaiting waiting;
  final _Run run;

  @override
  Widget build(BuildContext context) {
    final w = waiting;
    return Card(
      key: const ValueKey('charter-waiting'),
      margin: const EdgeInsets.only(top: Space.lg),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              w.canConfirm
                  ? context.tf(InvestCharter.waitOver, {'v': '${w.version}'})
                  : context.tf(InvestCharter.waiting, {
                      'v': '${w.version}',
                      'date': formatWhen(w.effectiveAt ?? '', french: context.isFrench),
                    }),
            ),
            if (w.reason != null) ...[const SizedBox(height: Space.sm), Text('“${w.reason}”')],
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.sm,
              children: [
                if (w.canConfirm)
                  FilledButton(
                    onPressed: () =>
                        run(context, () => book.confirmCharter(w.id), InvestCharter.saved),
                    child: Text(context.t(InvestCharter.confirm)),
                  ),
                OutlinedButton(
                  onPressed: () =>
                      run(context, () => book.withdrawCharter(w.id), InvestCharter.saved),
                  child: Text(context.t(InvestCharter.withdraw)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SignDraft extends StatefulWidget {
  const _SignDraft({required this.book, required this.draftId, required this.needsReason});
  final Book book;
  final String draftId;
  final bool needsReason;

  @override
  State<_SignDraft> createState() => _SignDraftState();
}

class _SignDraftState extends State<_SignDraft> {
  final _name = TextEditingController();
  final _reason = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
    _reason.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _sign() async {
    setState(() => _busy = true);
    try {
      await widget.book.signCharter(
        widget.draftId,
        _name.text,
        widget.needsReason ? _reason.text : null,
      );
      Feel.commit();
      if (mounted) _say(context, context.t(InvestCharter.signed));
    } on Failure catch (f) {
      if (mounted) _explain(context, f);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final words = widget.book.reasonWords(_reason.text);
    final ok = _name.text.trim().isNotEmpty && (!widget.needsReason || words >= 20) && !_busy;
    return Card(
      key: const ValueKey('charter-sign'),
      margin: const EdgeInsets.only(top: Space.lg),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t(InvestCharter.draftReady)),
            const SizedBox(height: Space.md),
            TextField(
              key: const ValueKey('charter-name'),
              controller: _name,
              decoration: InputDecoration(labelText: context.t(InvestCharter.signName)),
            ),
            if (widget.needsReason) ...[
              const SizedBox(height: Space.sm),
              TextField(
                key: const ValueKey('charter-reason'),
                controller: _reason,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: context.tf(InvestCharter.signReason, {'n': '20'}),
                  helperText: context.tf(InvestTrades.oopCount, {'n': '$words', 'min': '20'}),
                ),
              ),
            ],
            const SizedBox(height: Space.md),
            FilledButton(
              key: const ValueKey('charter-sign-button'),
              onPressed: ok ? _sign : null,
              child: Text(context.t(InvestCharter.sign)),
            ),
          ],
        ),
      ),
    );
  }
}

class _Decision extends StatefulWidget {
  const _Decision({required this.book, required this.decision, required this.run});
  final Book book;
  final CharterDecision decision;
  final _Run run;

  @override
  State<_Decision> createState() => _DecisionState();
}

class _DecisionState extends State<_Decision> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final d = widget.decision;
    return Card(
      key: ValueKey('decision-${d.id}'),
      shape: d.due
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.panel),
              side: BorderSide(color: t.warn),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(d.what, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(
              formatWhen(d.createdAt, french: context.isFrench),
              style: TextStyle(color: t.text3),
            ),
            if (d.why.trim().isNotEmpty)
              Text(context.tf(InvestCharter.decisionWhy, {'why': d.why})),
            if (d.expected != null)
              Text(context.tf(InvestCharter.decisionExpected, {'expected': d.expected!})),
            if (d.outcome != null)
              Text(
                context.t(InvestCharter.outcomes[d.outcome] ?? Msg(d.outcome!, d.outcome!)),
                style: TextStyle(color: t.text2),
              )
            else if (d.due) ...[
              const SizedBox(height: Space.md),
              Text(
                context.t(InvestCharter.decisionAsk),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              TextField(
                controller: _note,
                decoration: InputDecoration(labelText: context.t(InvestCharter.decisionNote)),
              ),
              const SizedBox(height: Space.sm),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final o in const ['as_expected', 'partly', 'not_as_expected'])
                    OutlinedButton(
                      key: ValueKey('outcome-${d.id}-$o'),
                      onPressed: () => widget.run(
                        context,
                        () => widget.book.answerDecision(
                          d.id,
                          o,
                          _note.text.trim().isEmpty ? null : _note.text.trim(),
                        ),
                        InvestCharter.saved,
                      ),
                      child: Text(context.t(InvestCharter.outcomes[o]!)),
                    ),
                ],
              ),
            ] else if (d.checkAt != null)
              Text(
                context.tf(InvestCharter.decisionCheck, {'date': _day(context, d.checkAt!)}),
                style: TextStyle(color: t.text3),
              ),
          ],
        ),
      ),
    );
  }
}
