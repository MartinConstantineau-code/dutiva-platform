part of '../../invest.dart';

/// Tally's suggestions (ADR-0034): what it prepares from the portfolio on
/// the device, in Invest's words. Tally never places a trade: a sale is a
/// draft order, which the holder reviews, approves and makes at their
/// broker; every suggestion waits for the holder. The levels, the
/// suggestions card and the log are the shared `AgentText`; `{assistant}`
/// is Tally. [FR self-authored]
abstract final class InvestAgent {
  // `invest.answer_checks`: {n} questions on {symbol}'s check-up.
  static const answerChecksOne = Msg(
    'A question on {symbol}’s check-up is waiting for your answer. Answer it now?',
    'Une question du suivi de {symbol} attend votre réponse. Y répondre maintenant ?',
  );
  static const answerChecksMany = Msg(
    '{n} questions on {symbol}’s check-up are waiting for your answers. Answer them now?',
    '{n} questions du suivi de {symbol} attendent vos réponses. Y répondre maintenant ?',
  );
  static const answerChecksDone = Msg(
    'Opened {symbol}’s check-up to answer',
    'A ouvert le suivi de {symbol} pour y répondre',
  );

  // `invest.look_back`: the decision {what}, to look back on since {date}.
  static const lookBack = Msg(
    'How did “{what}” go? It was time to look back on {date}. Answer now?',
    'Comment s’est passé « {what} » ? Il était temps d’y revenir le {date}. Répondre maintenant ?',
  );
  static const lookBackDone = Msg(
    'Opened “{what}” to look back on',
    'A ouvert « {what} » pour y revenir',
  );

  // `invest.cancel_draft`: the draft to {side} {quantity} {symbol}, from {date}.
  static const cancelDraftBuy = Msg(
    'Cancel the draft to buy {quantity} {symbol}? It’s from {date} and ends soon.',
    'Annuler l’achat préparé de {quantity} {symbol} ? Il date du {date} et prend bientôt fin.',
  );
  static const cancelDraftSell = Msg(
    'Cancel the draft to sell {quantity} {symbol}? It’s from {date} and ends soon.',
    'Annuler la vente préparée de {quantity} {symbol} ? Elle date du {date} et prend bientôt fin.',
  );
  static const cancelDraftDone = Msg(
    'Cancelled the draft for {quantity} {symbol}',
    'A annulé l’opération préparée pour {quantity} {symbol}',
  );

  // `invest.rebalance_draft`: {symbol} is {share}% against the Charter's
  // {limit}%; a draft sale of {quantity} from {account}, in {mode}.
  static const rebalance = Msg(
    '{symbol} is {share}% of your portfolio, above your Charter’s {limit}%. Prepare a draft to sell {quantity} from {account}? Nothing is sold: you review the draft and make any trade at your broker.',
    '{symbol} représente {share} % de votre portefeuille, au-dessus des {limit} % de votre Charte. Préparer une vente de {quantity} depuis {account} ? Rien n’est vendu : vous révisez l’opération préparée et faites toute opération chez votre courtier.',
  );
  static const rebalanceDone = Msg(
    'Prepared a draft to sell {quantity} {symbol}, waiting in Trades',
    'A préparé une vente de {quantity} {symbol}, en attente dans Opérations',
  );
  static const practice = Msg(' (practice)', ' (simulée)');

  // `chat.keep_memory` and `chat.watch`: what Tally offered in a
  // conversation on this device, {value}, waiting here too.
  static const keepMemory = Msg(
    'From a conversation: keep “{value}” in memory?',
    'D’une conversation : garder « {value} » en mémoire ?',
  );
  static const keepMemoryDone = Msg('Kept “{value}” in memory', 'A gardé « {value} » en mémoire');
  static const watch = Msg(
    'From a conversation: add {value} to your watchlist?',
    'D’une conversation : ajouter {value} à votre liste de suivi ?',
  );
  static const watchDone = Msg(
    'Opened the watchlist to add {value}',
    'A ouvert la liste de suivi pour ajouter {value}',
  );

  /// Under the settings: what Tally looks at.
  static const what = Msg(
    'Tally looks at check-up questions waiting for you, decisions to look back on, drafts about to end, and your Charter’s limits on a single holding, on this device. It never places a trade, and every suggestion waits for you.',
    'Tally regarde les questions de bilan qui vous attendent, les décisions sur lesquelles revenir, les opérations préparées sur le point de prendre fin et les limites de votre Charte pour un seul placement, sur cet appareil. Il ne fait jamais d’opération, et chaque suggestion attend votre accord.',
  );
}
