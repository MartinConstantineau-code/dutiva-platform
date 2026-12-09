// Today: the money check-in first (ADR-0013), then the portfolio's value
// and trend, the one next step, what changed overnight and the headlines
// about what the holder owns. Finite: the list ends.

import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart' show InvestTrades;
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'assistant.dart';
import 'book.dart';
import 'charter_screen.dart' show DropCard;
import 'calls_screen.dart';
import 'checkups_screen.dart' show HeldByStateCard;
import 'headlines.dart';
import 'portfolio_view.dart';
import 'settings.dart';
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

  /// Whether the question had already been shown when Today opened — the
  /// snapshot keeps this session's first full showing from folding itself.
  bool? _agentSeenAtOpen;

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
            // Tally's help (ADR-0034): asked once there is a
            // portfolio, never in drop mode; then what it prepared.
            if (!book.preview &&
                book.accounts.isNotEmpty &&
                book.charter?.state != 'stress' &&
                book.agent?.chosen == false) ...[
              if (_agentOpen || !(_agentSeenAtOpen ??= PrefsScope.of(context).agentQuestionSeen))
                _AgentQuestionOnce(host: book, look: investLook(book))
              else
                _AgentQuestionFolded(
                  look: investLook(book),
                  onOpen: () => setState(() => _agentOpen = true),
                ),
              const SizedBox(height: Space.md),
            ],
            // Attention before information: the one next step and what
            // Tally prepared lead, the numbers follow.
            _NextStep(book: book, waiting: book.waiting, openTally: widget.openTally),
            if (book.proposals.isNotEmpty) ...[
              const SizedBox(height: Space.md),
              AgentSuggestions(host: book, look: investLook(book)),
              const SizedBox(height: Space.md),
            ],
            TodayWorth(book: book),
            CallsTodayCard(book: book),
            HeldByStateCard(book: book, openCheckups: widget.openCheckups),
            OvernightCard(book: book),
            // Hidden on an anxious day and in drop mode (the core's).
            HeadlinesCard(book: book, openPlan: widget.openPlan),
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
  const _NextStep({required this.book, required this.waiting, required this.openTally});
  final Book book;
  final int waiting;
  final VoidCallback openTally;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final trades = book.trades;
    final tradesWaiting = book.tradesWaiting;
    return Card(
      margin: const EdgeInsets.only(bottom: Space.lg),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.panel),
        side: BorderSide(color: waiting > 0 || tradesWaiting > 0 ? t.warn : t.line),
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

/// The first-use question in full — and the showing remembered, so later
/// visits fold it instead of letting it crowd every Today.
class _AgentQuestionOnce extends StatefulWidget {
  const _AgentQuestionOnce({required this.host, required this.look});
  final AssistantHost host;
  final AssistantLook look;

  @override
  State<_AgentQuestionOnce> createState() => _AgentQuestionOnceState();
}

class _AgentQuestionOnceState extends State<_AgentQuestionOnce> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) PrefsScope.of(context).setAgentQuestionSeen();
    });
  }

  @override
  Widget build(BuildContext context) => AgentQuestion(host: widget.host, look: widget.look);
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
