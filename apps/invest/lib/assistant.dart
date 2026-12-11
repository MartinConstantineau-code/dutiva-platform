// Tally's suggestions (ADR-0034), in Invest's words. The screens are the
// shared ones (`dutiva_assistant`); every rule is the core's (`agent.rs`,
// `trades.rs`): what Tally looks at on the device (check-up questions
// waiting, decisions to look back on, drafts ending, the Charter's limit
// on one holding), that a sale is only ever a draft the holder reviews and
// makes at their broker, and that each suggestion waits for them.

import 'package:dutiva_assistant/dutiva_assistant.dart';
import 'package:dutiva_bridge/invest.dart' show AgentProposal, Failure;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:material_ui/material_ui.dart';

import 'book.dart';
import 'charter_screen.dart' show openCharter;
import 'checkups_screen.dart' show CheckupsScreen;
import 'failures.dart';
import 'strings.dart';
import 'trades_screen.dart' show openTrades, showWatchForm;

export 'package:dutiva_assistant/dutiva_assistant.dart'
    show AgentQuestion, AgentSettingsSection, AgentSuggestions, AssistantHost, AssistantLook;

/// A suggestion in Invest's words: what Tally would do, or what it did.
String investProposalWords(BuildContext context, AgentProposal p, {bool done = false}) {
  String arg(int i) => i < p.args.length ? p.args[i] : '';
  return switch (p.action) {
    'invest.answer_checks' => context.tf(
      done
          ? InvestAgent.answerChecksDone
          : arg(1) == '1'
          ? InvestAgent.answerChecksOne
          : InvestAgent.answerChecksMany,
      {'symbol': arg(0), 'n': arg(1)},
    ),
    'invest.look_back' => context.tf(done ? InvestAgent.lookBackDone : InvestAgent.lookBack, {
      'what': arg(0),
      'date': arg(1),
    }),
    'invest.cancel_draft' => context.tf(
      done
          ? InvestAgent.cancelDraftDone
          : arg(0) == 'sell'
          ? InvestAgent.cancelDraftSell
          : InvestAgent.cancelDraftBuy,
      {'quantity': arg(1), 'symbol': arg(2), 'date': arg(3)},
    ),
    'invest.rebalance_draft' => context.tf(
      done ? InvestAgent.rebalanceDone : InvestAgent.rebalance,
      {
        'symbol': arg(0),
        'quantity': arg(1),
        'share': arg(2),
        'limit': arg(3),
        'account': arg(4) + (arg(5) == 'paper' ? context.t(InvestAgent.practice) : ''),
      },
    ),
    'chat.keep_memory' => context.tf(done ? InvestAgent.keepMemoryDone : InvestAgent.keepMemory, {
      'value': arg(0),
    }),
    'chat.watch' => context.tf(done ? InvestAgent.watchDone : InvestAgent.watch, {'value': arg(0)}),
    _ => context.t(investGenericError),
  };
}

/// Invest's words for the shared screens. Nothing Tally prepares runs
/// without asking, so there is no switch for it; an approved reminder or
/// draft opens where the holder finishes it.
AssistantLook investLook(Book book) => AssistantLook(
  name: InvestCommon.tally,
  words: investProposalWords,
  failure: (e) => e is Failure ? failureMessage(e) : investGenericError,
  questionBody: S.agentQuestionBodyInvest,
  onDone: (context, p) => switch (p.action) {
    'invest.answer_checks' => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => CheckupsScreen(book: book))),
    'invest.look_back' => openCharter(context, book),
    'invest.rebalance_draft' => openTrades(context, book),
    // Kept in the conversation; the watchlist is the holder's to fill in.
    'chat.watch' => showWatchForm(context, book, symbol: p.args.firstOrNull ?? ''),
    _ => null,
  },
);
