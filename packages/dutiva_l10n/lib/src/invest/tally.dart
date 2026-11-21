// Ported from the Invest web app (dutiva-canada/invest): Tally's words
// (src/surfaces/tally/messages.ts) and the review inbox's labels
// (SUGGESTION_LABEL). The crisis words are the server's fixed reply
// (supabase/functions/_shared/crisisReply.ts), the same in both places.
// Authored French from the web app unless marked [FR self-authored].

part of '../../invest.dart';

/// What Tally's tab says: conversations, the composer, the review inbox,
/// and a crisis turn's fixed words.
abstract final class InvestTally {
  static const placeholder = Msg(
    'Ask about your portfolio, an alert, or why you own a stock…',
    'Une question sur votre portefeuille, une alerte ou un titre que vous détenez…',
  );
  static const send = Msg('Send', 'Envoyer');
  static const emptyChat = Msg(
    'Tally knows your portfolio. Ask her anything. She suggests, you decide.',
    'Tally connaît votre portefeuille. Posez-lui vos questions. Elle propose, vous décidez.',
  );
  static const conversations = Msg('Conversations', 'Conversations'); // [FR self-authored]
  static const newChat = Msg('New conversation', 'Nouvelle conversation'); // [FR self-authored]
  static const untitled = Msg('Conversation', 'Conversation'); // [FR self-authored]
  static const closedChat = Msg('closed', 'fermée'); // [FR self-authored]
  static const thinking = Msg(
    'Tally is reading your portfolio…',
    'Tally lit votre portefeuille…',
  ); // [FR self-authored]
  static const sendFailed = Msg(
    'The reply didn\'t go through. Check your connection and try again.',
    'La réponse n\'est pas passée. Vérifiez votre connexion et réessayez.',
  );
  static const sendMaybe = Msg(
    'It may have reached Tally. It shows here after the next sync; send it again only if it doesn\'t.',
    'Elle a peut-être rejoint Tally. Elle s\'affiche ici après la prochaine synchronisation; renvoyez-la seulement si elle n\'y est pas.',
  ); // [FR self-authored]
  static const sendFailedModel = Msg(
    'Tally can\'t connect right now — try again soon.',
    'Tally n\'arrive pas à se connecter — réessayez dans un moment.',
  );
  static const proposed = Msg('proposed', 'proposé');
  static const proposedHint = Msg(
    'Proposed — nothing changes until you accept it in the inbox',
    'Proposé — rien ne change tant que vous ne l\'acceptez pas dans la boîte',
  );
  static const undo = Msg('Undo', 'Annuler');
  static const undone = Msg('Undone', 'Annulé');
  static const helpful = Msg('Helpful', 'Utile');
  static const incorrect = Msg('Wrong', 'Erroné');
  static const unclear = Msg('Unclear', 'Pas clair'); // [FR self-authored]
  static const risky = Msg('Risky', 'Risqué'); // [FR self-authored]
  static const thanks = Msg(
    'Thanks. Tally learns from it.',
    'Merci. Tally en tient compte.',
  ); // [FR self-authored]

  // ── the review inbox ───────────────────────────────────────────────
  static const inbox = Msg('Review inbox', 'Boîte de révision');
  static const inboxEmpty = Msg(
    'The daily check and Tally put drafts here for you to review.',
    'La vérification quotidienne et Tally déposent ici des brouillons à réviser.',
  );
  static const accept = Msg('Accept', 'Accepter');
  static const accepted = Msg('Accepted', 'Accepté');
  static const dismiss = Msg('Dismiss', 'Écarter');
  static const dismissed = Msg('Dismissed', 'Écartée'); // [FR self-authored]
  static const inboxCount = Msg(
    '{n} waiting for your review',
    '{n} en attente de révision',
  ); // [FR self-authored]
  static const kinds = {
    'strategy': Msg('Alert', 'Alerte'),
    'rule_add': Msg('Rule', 'Règle'),
    'scope_add': Msg('Holdings it watches', 'Titres surveillés'),
    'rule_tune': Msg('Rule change', 'Ajustement'),
    'thesis': Msg('Why I own it', 'Pourquoi je le détiens'),
    'goal': Msg('Goal', 'Objectif'),
    'scan': Msg('Topic', 'Sujet suivi'),
    'swot': Msg('Strengths & risks', 'Forces et risques'),
    'profile': Msg('Profile', 'Profil'),
    'memory': Msg('Memory', 'Mémo'),
    'recurring': Msg('Recurring', 'Récurrent'),
    'stress_scenario': Msg('What-if test', 'Scénario hypothétique'),
    'order_cross': Msg('Opposite trades', 'Opérations opposées'),
    'exit_proposal': Msg('Exit', 'Sortie'),
    'extraction': Msg('Read from a file', 'Lu dans un fichier'),
    'watchlist': Msg('Watchlist', 'Liste de surveillance'),
    'cash': Msg('Cash', 'Encaisse'),
    'order': Msg('Trade', 'Opération'),
    'charter_clause': Msg('Charter clause', 'Clause de la charte'), // [FR self-authored]
  };

  // ── a crisis turn (never sent to a model) ──────────────────────────
  static const crisisLead = Msg(
    'Thank you for telling me. I\'m a tool for your portfolio, so I\'m not the right help for this, and you deserve to talk with a person right now.',
    'Merci de me l\'avoir dit. Je suis un outil pour votre portefeuille : je ne suis pas la bonne aide pour ceci, et vous méritez de parler à une personne tout de suite.',
  ); // [FR self-authored]
  static const crisisSelf = Msg(
    'If you\'re thinking about hurting yourself, please call or text 9-8-8. Someone answers, it\'s free, any time. If you\'re in immediate danger, call 911.',
    'Si vous pensez à vous faire du mal, appelez ou textez le 9-8-8. Quelqu\'un répond, c\'est gratuit, à toute heure. En danger immédiat, appelez le 911.',
  ); // [FR self-authored]
  static const crisisOthers = Msg(
    'If someone could be hurt right now, call 911. To talk to someone right away, 9-8-8 answers any time (call or text).',
    'Si quelqu\'un risque d\'être blessé maintenant, appelez le 911. Pour parler à quelqu\'un tout de suite, le 9-8-8 répond à toute heure (appel ou texto).',
  ); // [FR self-authored]
  static const crisisAfter = Msg(
    'Your portfolio will be here whenever you want to come back to it.',
    'Votre portefeuille sera là quand vous voudrez y revenir.',
  ); // [FR self-authored]
  static const crisisNotSent = Msg(
    'This message stayed on your phone. It wasn\'t sent to Tally.',
    'Ce message est resté sur votre appareil. Il n\'a pas été envoyé à Tally.',
  ); // [FR self-authored]
  static const call988 = Msg('Call 9-8-8', 'Appeler le 9-8-8'); // [FR self-authored]
  static const text988 = Msg('Text 9-8-8', 'Texter le 9-8-8'); // [FR self-authored]
  static const call911 = Msg('Call 911', 'Appeler le 911'); // [FR self-authored]
}
