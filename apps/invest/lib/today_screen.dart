// Today: the money check-in first (ADR-0013), then the portfolio's cash,
// the one next step, and what comes next. Finite: the list ends.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'amounts.dart';
import 'book.dart';
import 'strings.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key, required this.book, required this.openTally});
  final Book book;

  /// Switches to the Tally tab.
  final VoidCallback openTally;

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  /// The holder asked to change today's answer: the question shows again.
  bool _changing = false;

  Book get book => widget.book;

  Future<void> _feel(String feeling) async {
    Feel.commit();
    await book.setMoneyFeeling(feeling);
    if (mounted) setState(() => _changing = false);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final t = DutivaTokens.of(context);
        final steady = book.steady;
        final ask = _changing || (steady?.ask ?? false);
        final feeling = steady?.feeling;
        return Scaffold(
          appBar: AppBar(title: Text(context.t(S.todayTab))),
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.all(Space.lg),
                  children: [
                    if (book.preview)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.md),
                        child: Text(context.t(S.previewBanner), style: TextStyle(color: t.text2)),
                      ),
                    if (ask)
                      _CheckIn(onFeel: _feel)
                    else if (feeling != null)
                      _Answered(
                        feeling: feeling,
                        canShow: book.amountsHidden && feeling == 'anxious',
                        onShow: book.showAmountsToday,
                        onChange: () => setState(() => _changing = true),
                      ),
                    _Cash(book: book),
                    _NextStep(waiting: book.waiting, openTally: widget.openTally),
                    const SizedBox(height: Space.lg),
                    Text(
                      context.t(S.todayComing),
                      style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                    ),
                    const SizedBox(height: Space.sm),
                    Text(
                      context.t(S.disclaimer),
                      style: TextStyle(color: t.text3, fontSize: TypeScale.label),
                    ),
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

/// A card with the calm wash: the check-in and its answer.
class _CalmCard extends StatelessWidget {
  const _CalmCard({required this.child, this.cardKey});
  final Widget child;
  final Key? cardKey;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Card(
      key: cardKey,
      margin: const EdgeInsets.only(bottom: Space.lg),
      color: t.signalSoft,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.panel),
        side: BorderSide(color: t.line),
      ),
      child: Padding(padding: const EdgeInsets.all(Space.lg), child: child),
    );
  }
}

class _CheckIn extends StatelessWidget {
  const _CheckIn({required this.onFeel});
  final Future<void> Function(String feeling) onFeel;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    Widget choice(String feeling, Msg label) => OutlinedButton(
      key: ValueKey('feel-$feeling'),
      onPressed: () => onFeel(feeling),
      child: Text(context.t(label)),
    );
    return _CalmCard(
      cardKey: const ValueKey('checkin'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.t(S.checkinKicker).toUpperCase(),
            style: TextStyle(
              color: t.signal,
              fontSize: TypeScale.label,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: Space.sm),
          Text(
            context.t(S.checkinQuestion),
            style: const TextStyle(fontSize: TypeScale.title, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: Space.xs),
          Text(
            context.t(S.checkinHint),
            style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
          ),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              choice('settled', S.feelSettled),
              choice('uneasy', S.feelUneasy),
              choice('anxious', S.feelAnxious),
              TextButton(
                key: const ValueKey('feel-skipped'),
                onPressed: () => onFeel('skipped'),
                child: Text(context.t(S.feelSkip)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Answered extends StatelessWidget {
  const _Answered({
    required this.feeling,
    required this.canShow,
    required this.onShow,
    required this.onChange,
  });
  final String feeling;
  final bool canShow;
  final Future<void> Function() onShow;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final reply = switch (feeling) {
      'settled' => S.replySettled,
      'uneasy' => S.replyUneasy,
      'anxious' => S.replyAnxious,
      _ => S.replySkipped,
    };
    return _CalmCard(
      cardKey: const ValueKey('checkin-answered'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.t(reply)),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              if (canShow)
                OutlinedButton(onPressed: onShow, child: Text(context.t(S.showAmountsAnyway))),
              TextButton(onPressed: onChange, child: Text(context.t(S.changeAnswer))),
            ],
          ),
        ],
      ),
    );
  }
}

/// Cash across accounts, per currency: what the core knows today.
class _Cash extends StatelessWidget {
  const _Cash({required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: Space.lg),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.t(S.totalCash), style: TextStyle(color: t.text2)),
            const SizedBox(height: Space.xs),
            if (book.totals.isEmpty)
              Text(context.t(S.noAccounts), style: TextStyle(color: t.text2)),
            for (final total in book.totals)
              Text(
                shownMoney(context, book, total.synced, total.currency),
                style: book.amountsHidden
                    ? TextStyle(color: t.text2, fontStyle: FontStyle.italic)
                    : dataStyle(size: TypeScale.heroSmall, weight: FontWeight.w600),
              ),
            if (book.accounts.isNotEmpty) ...[
              const SizedBox(height: Space.xs),
              Text(
                context.tf(plural(book.accounts.length, S.totalAccountsOne, S.totalAccounts), {
                  'count': '${book.accounts.length}',
                }),
                style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NextStep extends StatelessWidget {
  const _NextStep({required this.waiting, required this.openTally});
  final int waiting;
  final VoidCallback openTally;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.panel),
        side: BorderSide(color: waiting > 0 ? t.warn : t.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(S.nextStepKicker).toUpperCase(),
              style: TextStyle(
                color: t.signal,
                fontSize: TypeScale.label,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: Space.sm),
            if (waiting > 0) ...[
              Text(
                waiting == 1
                    ? context.t(S.nextStepWaitingOne)
                    : context.tf(S.nextStepWaiting, {'n': '$waiting'}),
              ),
              const SizedBox(height: Space.md),
              FilledButton.icon(
                onPressed: openTally,
                icon: const Icon(LucideIcons.messageCircle, size: 18),
                label: Text(context.t(S.openTally)),
              ),
            ] else ...[
              Text(context.t(S.nextStepNone)),
              const SizedBox(height: Space.xs),
              Text(
                context.t(S.caughtUp),
                style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
