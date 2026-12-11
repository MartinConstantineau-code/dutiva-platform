// Today: the money check-in first (ADR-0013), then the portfolio's value
// and trend, the one next step, what changed overnight and the headlines
// about what the holder owns. Finite: the list ends.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_bridge/invest.dart' show BusinessCheck, Checkup, Checkups, Failure;
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart' show InvestCheckups, InvestTrades;
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'assistant.dart';
import 'book.dart';
import 'charter_screen.dart' show DropCard;
import 'calls_screen.dart';
import 'checkups_screen.dart' show HeldByStateCard;
import 'failures.dart';
import 'headlines.dart';
import 'portfolio_view.dart';
import 'sections.dart';
import 'strings.dart';
import 'update_notice.dart';
import 'trades_screen.dart' show openTrades, tradesSummary;

class TodayScreen extends StatefulWidget {
  const TodayScreen({
    super.key,
    required this.book,
    required this.openTally,
    required this.openCheckups,
    required this.openPlan,
  });
  final Book book;

  /// Switches to the Check-ups tab.
  final VoidCallback openCheckups;

  /// Switches to the Tally tab.
  final VoidCallback openTally;

  /// Switches to Your plan.
  final VoidCallback openPlan;

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  /// The holder asked to change today's answer: the question shows again.
  bool _changing = false;

  /// Tally's folded first-use question was tapped open.
  bool _agentOpen = false;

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
        final access = AccessScope.of(context);
        final focus = access.focusMode;
        final showQuestions =
            !book.preview && book.accounts.isNotEmpty && book.charter?.state != 'stress';
        final questionView = showQuestions ? book.checkupsIn(french: context.isFrench) : null;
        final checksBacklog = questionView == null ? 0 : dueBusinessChecks(questionView).length;
        final checksWaiting = questionView == null ? 0 : todayBusinessChecks(questionView).length;
        final referenceCards = <Widget>[
          TodayWorth(book: book),
          CallsTodayCard(book: book),
          HeldByStateCard(book: book, openCheckups: widget.openCheckups),
          OvernightCard(book: book),
          // Hidden on an anxious day and in drop mode (the core's).
          HeadlinesCard(book: book, openPlan: widget.openPlan),
        ];
        return DutivaPage(
          title: context.t(S.todayTab),
          padding: const EdgeInsets.all(Space.lg),
          children: [
            const UpdateNotice(),
            if (book.preview)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.md),
                child: Text(context.t(S.previewBanner), style: TextStyle(color: t.text2)),
              ),
            // Drop mode: the holder's plan first, before any number.
            DropCard(book: book),
            if (ask)
              _CheckIn(onFeel: _feel)
            else if (feeling != null)
              _Answered(
                feeling: feeling,
                canShow: book.amountsHidden && feeling == 'anxious',
                onShow: book.showAmountsToday,
                onChange: () => setState(() => _changing = true),
              ),
            // Tally's help (ADR-0034): the once-only choice stays folded
            // until the holder opens it, never in drop mode; then what it prepared.
            if (!focus &&
                !book.preview &&
                book.accounts.isNotEmpty &&
                book.charter?.state != 'stress' &&
                book.agent?.chosen == false) ...[
              if (_agentOpen)
                AgentQuestion(host: book, look: investLook(book))
              else
                _AgentQuestionFolded(
                  look: investLook(book),
                  onOpen: () => setState(() => _agentOpen = true),
                ),
              const SizedBox(height: Space.md),
            ],
            // Attention before information: the one next step and what
            // Tally prepared lead, the numbers follow.
            _NextStep(
              book: book,
              waiting: book.waiting,
              checksWaiting: checksWaiting,
              checksBacklog: checksBacklog,
              openTally: widget.openTally,
            ),
            if (showQuestions) TodayQuestions(book: book),
            if (book.proposals.isNotEmpty) ...[
              const SizedBox(height: Space.md),
              AgentSuggestions(host: book, look: investLook(book)),
              const SizedBox(height: Space.md),
            ],
            if (!focus)
              ...referenceCards
            else
              Disclosure(
                key: const ValueKey('today-reference'),
                toggleKey: 'today-reference-toggle',
                title: context.t(S.referenceTitle),
                child: Column(children: referenceCards),
              ),
            const SizedBox(height: Space.lg),
            Text(
              context.t(S.disclaimer),
              style: TextStyle(color: t.text3, fontSize: TypeScale.label),
            ),
          ],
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

class _NextStep extends StatelessWidget {
  const _NextStep({
    required this.book,
    required this.waiting,
    required this.checksWaiting,
    required this.checksBacklog,
    required this.openTally,
  });
  final Book book;
  final int waiting;
  final int checksWaiting;
  final int checksBacklog;
  final VoidCallback openTally;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final hideCounts = AccessScope.of(context).hideCounts;
    final trades = book.trades;
    final tradesWaiting = book.tradesWaiting;
    return Card(
      margin: const EdgeInsets.only(bottom: Space.lg),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.panel),
        side: BorderSide(
          color: waiting > 0 || tradesWaiting > 0 || checksWaiting > 0 ? t.warn : t.line,
        ),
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
            // A trade waiting for the holder's OK comes first (D9).
            if (trades != null && tradesWaiting > 0) ...[
              Text(tradesSummary(context, trades), key: const ValueKey('today-trades')),
              const SizedBox(height: Space.md),
              FilledButton.icon(
                onPressed: () => openTrades(context, book),
                icon: const Icon(LucideIcons.arrowLeftRight, size: 18),
                label: Text(context.t(InvestTrades.review)),
              ),
            ] else if (waiting > 0) ...[
              Text(
                hideCounts
                    ? context.t(S.nextStepWaitingSome)
                    : waiting == 1
                    ? context.t(S.nextStepWaitingOne)
                    : context.tf(S.nextStepWaiting, {'n': '$waiting'}),
              ),
              const SizedBox(height: Space.md),
              FilledButton.icon(
                onPressed: openTally,
                icon: const Icon(LucideIcons.messageCircle, size: 18),
                label: Text(context.t(S.openTally)),
              ),
            ] else if (checksWaiting > 0) ...[
              Text(
                hideCounts
                    ? context.t(S.nextStepChecksSome)
                    : checksWaiting == 1
                    ? context.t(S.nextStepChecksOne)
                    : context.tf(S.nextStepChecksMany, {'n': '$checksWaiting'}),
                key: const ValueKey('today-next-step-checks'),
              ),
            ] else if (checksBacklog > 0) ...[
              Text(context.t(S.nextStepDoneToday), key: const ValueKey('today-next-step-done')),
              const SizedBox(height: Space.xs),
              Text(
                context.t(S.nextStepRestTomorrow),
                style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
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

/// Today's budget for business checks. More stay in Check-ups; Today
/// stays finite.
const questionsPerDay = 3;

/// Every due check across the portfolio, oldest first; ISO day strings
/// sort lexically, and the undated (they never leave the queue) go last.
List<(Checkup, BusinessCheck)> dueBusinessChecks(Checkups view) {
  final entries = [
    for (final c in view.checkups)
      for (final k in c.checks.where((k) => k.due)) (c, k),
  ];
  entries.sort((a, b) {
    final byDay = a.$2.dueAt.compareTo(b.$2.dueAt);
    if (byDay != 0) return byDay;
    return a.$1.symbol.compareTo(b.$1.symbol);
  });
  return entries;
}

bool _sameLocalDay(String iso, DateTime now) {
  final at = DateTime.tryParse(iso)?.toLocal();
  return at != null && at.year == now.year && at.month == now.month && at.day == now.day;
}

/// Distinct checks already answered on [now]'s local day.
int answeredChecksToday(Checkups view, DateTime now) {
  final ids = <String>{};
  for (final c in view.checkups) {
    for (final k in c.checks) {
      final at = k.answeredAt;
      if (at != null && _sameLocalDay(at, now)) ids.add(k.id);
    }
  }
  return ids.length;
}

/// The due checks still inside today's budget, oldest first. The full
/// queue stays in Check-ups; Today never asks the whole mountain.
List<(Checkup, BusinessCheck)> todayBusinessChecks(Checkups view, {DateTime? now, int? budget}) {
  final at = now ?? DateTime.now();
  final left = (budget ?? questionsPerDay) - answeredChecksToday(view, at);
  if (left <= 0) return const [];
  return dueBusinessChecks(view).take(left).toList();
}

/// Today's questions: one due business check at a time, oldest first,
/// inside a small finite daily budget. Answering one surfaces the next;
/// after the budget, the card says the day is done instead of moving the
/// mountain.
class TodayQuestions extends StatefulWidget {
  const TodayQuestions({super.key, required this.book});
  final Book book;

  @override
  State<TodayQuestions> createState() => _TodayQuestionsState();
}

class _TodayQuestionsState extends State<TodayQuestions> {
  bool _busy = false;

  Future<void> _answer(Checkup c, BusinessCheck k, String answer) async {
    Feel.selection();
    setState(() => _busy = true);
    try {
      await widget.book.answerCheck(c.id, k.id, answer);
    } on Failure catch (f) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.t(failureMessage(f)))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final hideCounts = AccessScope.of(context).hideCounts;
    final view = widget.book.checkupsIn(french: context.isFrench);
    if (view == null) return const SizedBox.shrink();
    final due = dueBusinessChecks(view);
    if (due.isEmpty) return const SizedBox.shrink();
    final now = DateTime.now();
    final answered = answeredChecksToday(view, now);
    final paced = todayBusinessChecks(view, now: now);
    var totalToday = answered + due.length;
    if (totalToday > questionsPerDay) totalToday = questionsPerDay;
    final later = due.length - paced.length;
    return Card(
      key: const ValueKey('today-questions'),
      margin: const EdgeInsets.only(bottom: Space.lg),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.panel),
        side: BorderSide(color: t.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(S.questionsKicker).toUpperCase(),
              style: TextStyle(
                color: t.signal,
                fontSize: TypeScale.label,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
            if (paced.isEmpty) ...[
              const SizedBox(height: Space.sm),
              Text(context.t(S.questionsDoneToday), key: const ValueKey('today-questions-done')),
            ] else ...[
              if (totalToday > 1) ...[
                const SizedBox(height: Space.xs),
                Text(
                  hideCounts
                      ? context.t(S.questionsProgressWords)
                      : context.tf(S.questionsProgress, {
                          'n': '${answered + 1}',
                          'total': '$totalToday',
                        }),
                  key: const ValueKey('today-questions-progress'),
                  style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                ),
              ],
              if (later > 0) ...[
                const SizedBox(height: Space.xs),
                Text(
                  hideCounts
                      ? context.t(S.questionsLaterWords)
                      : context.tf(S.questionsLater, {'n': '$later'}),
                  key: const ValueKey('today-questions-later'),
                  style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                ),
              ],
              const SizedBox(height: Space.md),
              _questionRow(context, paced.first),
            ],
          ],
        ),
      ),
    );
  }

  Widget _questionRow(BuildContext context, (Checkup, BusinessCheck) entry) {
    final t = DutivaTokens.of(context);
    final (c, k) = entry;
    return Column(
      key: ValueKey('today-question-${k.id}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          c.symbol,
          style: TextStyle(color: t.text3, fontSize: TypeScale.label, letterSpacing: 0.4),
        ),
        const SizedBox(height: Space.xs),
        Text(k.question, key: ValueKey('today-question-text-${k.id}')),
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
                key: ValueKey('today-answer-${k.id}-$answer'),
                onPressed: _busy ? null : () => _answer(c, k, answer),
                child: Text(context.t(label)),
              ),
          ],
        ),
      ],
    );
  }
}

/// The folded first-use question: one quiet line, a tap opens the choices.
class _AgentQuestionFolded extends StatelessWidget {
  const _AgentQuestionFolded({required this.look, required this.onOpen});
  final AssistantLook look;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Card(
      key: const ValueKey('agent-question-folded'),
      margin: EdgeInsets.zero,
      elevation: 0,
      color: t.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.panel)),
      child: InkWell(
        key: const ValueKey('agent-question-open'),
        borderRadius: BorderRadius.circular(Radii.panel),
        onTap: () {
          Feel.selection();
          onOpen();
        },
        child: Padding(
          padding: const EdgeInsets.all(Space.md),
          child: Row(
            children: [
              Icon(LucideIcons.sparkles, size: 16, color: t.text2),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  look.fill(context, AgentText.question),
                  style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
                ),
              ),
              Text(context.t(S.agentChoose), style: TextStyle(color: t.signal)),
            ],
          ),
        ),
      ),
    );
  }
}
