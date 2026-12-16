// Ported from the Invest web app (dutiva-canada/invest): Tally's words
// (src/surfaces/tally/messages.ts) and the review inbox's labels
// (SUGGESTION_LABEL). The crisis words are the server's fixed reply
// (supabase/functions/_shared/crisisReply.ts), the same in both places.
// Authored French from the web app unless marked [FR self-authored].

part of '../../invest.dart';

/// What Tally's tab says: conversations, the composer, the review inbox,
/// and a crisis turn's fixed words.
abstract final class InvestTally {
  /// Holder-facing sentences for the stable warning codes a Tally reply can
  /// carry. The code's detail after `:` stays diagnostic; the sentence never
  /// shows the raw code. [FR self-authored]
  static const warnings = <String, Msg>{
    'action_incomplete': Msg(
      'Tally couldn’t finish every proposal in this reply.',
      'Tally n’a pas pu terminer chaque proposition de cette réponse.',
    ),
    'advice_like_language': Msg(
      'Part of this reply may sound like investment advice.',
      'Une partie de cette réponse peut ressembler à un conseil de placement.',
    ),
    'action_deduped': Msg(
      'Tally removed a duplicate proposal from this reply.',
      'Tally a retiré une proposition en double de cette réponse.',
    ),
    'attachment_store_failed': Msg(
      'The attachment couldn’t be saved.',
      'La pièce jointe n’a pas pu être enregistrée.',
    ),
    'attachment_too_large': Msg(
      'The attachment is too large to read.',
      'La pièce jointe est trop volumineuse pour être lue.',
    ),
    'attachment_unsupported': Msg(
      'That kind of attachment can’t be read here.',
      'Ce type de pièce jointe ne peut pas être lu ici.',
    ),
    'clause_flagged': Msg(
      'One Charter clause needs your review before it applies.',
      'Une clause de la charte demande votre révision avant de s’appliquer.',
    ),
    'clause_refused': Msg(
      'One Charter clause wasn’t applied.',
      'Une clause de la charte n’a pas été appliquée.',
    ),
    'draft_failed': Msg(
      'Tally couldn’t prepare one of the drafts.',
      'Tally n’a pas pu préparer l’un des brouillons.',
    ),
    'drafts_filed': Msg(
      'New drafts are waiting in your review inbox.',
      'De nouveaux brouillons attendent dans votre boîte de révision.',
    ),
    'drafts_queued': Msg(
      'Tally is preparing the drafts from this reply.',
      'Tally prépare les brouillons de cette réponse.',
    ),
    'echo_reply': Msg(
      'This reply may repeat your question instead of answering it.',
      'Cette réponse peut répéter votre question au lieu d’y répondre.',
    ),
    'invalid_symbol': Msg(
      'Tally mentioned a symbol that couldn’t be checked.',
      'Tally a mentionné un symbole qui n’a pas pu être vérifié.',
    ),
    'language_pollution': Msg(
      'Part of this reply may be in the wrong language.',
      'Une partie de cette réponse peut être dans la mauvaise langue.',
    ),
    'projection': Msg(
      'A what-if figure in this reply couldn’t be verified.',
      'Un chiffre hypothétique de cette réponse n’a pas pu être vérifié.',
    ),
    'suggestion_superseded': Msg(
      'A newer proposal replaced one of these drafts.',
      'Une proposition plus récente a remplacé l’un de ces brouillons.',
    ),
    'symbol_confusion': Msg(
      'A proposal may confuse two similarly named symbols.',
      'Une proposition peut confondre deux symboles au nom semblable.',
    ),
    'too_many_attachments': Msg(
      'Only the first attachment was read.',
      'Seule la première pièce jointe a été lue.',
    ),
    'unsolicited_draft': Msg(
      'Tally proposed a change you didn’t ask for; nothing changes unless you accept it.',
      'Tally a proposé un changement non demandé; rien ne change sans votre acceptation.',
    ),
    'unverified_number': Msg(
      'A figure in this reply couldn’t be verified against your portfolio.',
      'Un chiffre de cette réponse n’a pas pu être vérifié avec votre portefeuille.',
    ),
    'unverified_source': Msg(
      'Tally cited a source she couldn’t verify.',
      'Tally a cité une source qu’elle n’a pas pu vérifier.',
    ),
    'vision_empty': Msg(
      'No positions could be read from the attachment.',
      'Aucune position n’a pu être lue dans la pièce jointe.',
    ),
    'vision_extraction_failed': Msg(
      'The attachment couldn’t be read.',
      'La pièce jointe n’a pas pu être lue.',
    ),
    'vision_no_route': Msg(
      'No vision model is available to read the attachment.',
      'Aucun modèle visuel n’est disponible pour lire la pièce jointe.',
    ),
    'vision_rows_dropped': Msg(
      'Some rows in the attachment couldn’t be read.',
      'Certaines lignes de la pièce jointe n’ont pas pu être lues.',
    ),
  };

  /// When a reply carries a warning this version doesn't know.
  static const genericWarning = Msg(
    'Tally flagged part of this reply for review.',
    'Tally a signalé une partie de cette réponse à réviser.',
  );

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
  static const closedChat = Msg('Closed', 'Fermée'); // [FR self-authored]
  static const thinking = Msg(
    'Tally is reading your portfolio…',
    'Tally lit votre portefeuille…',
  ); // [FR self-authored]
  static const sendFailed = Msg(
    'The reply didn’t go through. Check your connection and try again.',
    'La réponse n’est pas passée. Vérifiez votre connexion et réessayez.',
  );
  static const sendMaybe = Msg(
    'It may have reached Tally. It shows here after the next sync; send it again only if it doesn’t.',
    'Elle a peut-être rejoint Tally. Elle s’affiche ici après la prochaine synchronisation; renvoyez-la seulement si elle n’y est pas.',
  ); // [FR self-authored]
  static const sendFailedModel = Msg(
    'Tally can’t connect right now — try again soon.',
    'Tally n’arrive pas à se connecter — réessayez dans un moment.',
  );
  static const proposed = Msg('proposed', 'proposé');
  static const proposedHint = Msg(
    'Proposed — nothing changes until you accept it in the inbox',
    'Proposé — rien ne change tant que vous ne l’acceptez pas dans la boîte',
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
    'idea': Msg('Research idea', 'Idée de recherche'), // [FR self-authored]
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
    'Thank you for telling me. I’m a tool for your portfolio, so I’m not the right help for this, and you deserve to talk with a person right now.',
    'Merci de me l’avoir dit. Je suis un outil pour votre portefeuille : je ne suis pas la bonne aide pour ceci, et vous méritez de parler à une personne tout de suite.',
  ); // [FR self-authored]
  static const crisisSelf = Msg(
    'If you’re thinking about hurting yourself, please call or text 9‑8‑8. Someone answers, it’s free, any time. If you’re in immediate danger, call 911.',
    'Si vous pensez à vous faire du mal, appelez ou textez le 9‑8‑8. Quelqu’un répond, c’est gratuit, à toute heure. En danger immédiat, appelez le 911.',
  ); // [FR self-authored]
  static const crisisOthers = Msg(
    'If someone could be hurt right now, call 911. To talk to someone right away, 9‑8‑8 answers any time (call or text).',
    'Si quelqu’un risque d’être blessé maintenant, appelez le 911. Pour parler à quelqu’un tout de suite, le 9‑8‑8 répond à toute heure (appel ou texto).',
  ); // [FR self-authored]
  static const crisisAfter = Msg(
    'Your portfolio will be here whenever you want to come back to it.',
    'Votre portefeuille sera là quand vous voudrez y revenir.',
  ); // [FR self-authored]
  static const crisisNotSent = Msg(
    'This message stayed on this device. It wasn’t sent to Tally.',
    'Ce message est resté sur cet appareil. Il n’a pas été envoyé à Tally.',
  ); // [FR self-authored]
  static const call988 = Msg('Call 9‑8‑8', 'Appeler le 9‑8‑8'); // [FR self-authored]
  static const text988 = Msg('Text 9‑8‑8', 'Texter le 9‑8‑8'); // [FR self-authored]
  static const call911 = Msg('Call 911', 'Appeler le 911'); // [FR self-authored]
  static const extractionRowCost = Msg(
    '{symbol} — {quantity} units · cost {cost}',
    '{symbol} — {quantity} unités · coût {cost}',
  ); // [FR self-authored]
  static const extractionRowNoCost = Msg(
    '{symbol} — {quantity} units · cost not read — priced when accepted',
    '{symbol} — {quantity} unités · coût non lu — évalué à l’acceptation',
  ); // [FR self-authored]
  static const extractionMore = Msg('{n} more rows', '{n} autres lignes'); // [FR self-authored]
}
