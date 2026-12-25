// Ported from the Invest web app (dutiva-canada/invest, commit d5d0d4e),
// src/i18n/errors.ts `CODES`, `GENERIC` and `ALIASES`, except entries
// explicitly marked `[FR self-authored]`.

part of '../../invest.dart';

/// The holder-facing sentence for each stable server error code. Raw server
/// text never reaches the screen.
const investErrors = <String, Msg>{
  'write_failed': Msg(
    'The change couldn’t be saved — try again.',
    'La modification n’a pas pu être enregistrée — réessayez.',
  ),
  'feature_off': Msg(
    'This isn’t available anymore — ask Tally in the chat instead.',
    'Ce n’est plus offert — demandez plutôt à Tally dans la conversation.',
  ),
  'charter_not_ready': Msg(
    'Your Charter has items to finish before it can be signed.',
    'Votre charte a des points à terminer avant de pouvoir être signée.',
  ),
  'charter_name_required': Msg('Type your name to sign.', 'Tapez votre nom pour signer.'),
  'charter_reason_required': Msg(
    'Say in a few words what changed and why.',
    'Dites en quelques mots ce qui a changé et pourquoi.',
  ),
  'charter_waiting': Msg(
    'A change is still waiting. Confirm it or drop it first.',
    'Un changement attend encore. Confirmez-le ou retirez-le d’abord.',
  ),
  'charter_still_waiting': Msg(
    'This change can’t be confirmed until its waiting days are over.',
    'Ce changement ne peut être confirmé qu’à la fin de son délai.',
  ),
  'charter_out_of_plan': Msg(
    'This trade is outside your Charter. Give your reason first.',
    'Cette opération sort de votre charte. Donnez d’abord votre raison.',
  ),
  'charter_reason_short': Msg(
    'Say why in at least 20 words.',
    'Expliquez pourquoi en au moins 20 mots.',
  ),
  'charter_cooling': Msg(
    'This trade is still in its waiting time. Come back on the date shown.',
    'Cette opération est encore en attente. Revenez à la date indiquée.',
  ),
  'charter_review_incomplete': Msg(
    'Answer every test before you sign the review.',
    'Répondez à chaque test avant de signer la revue.',
  ),
  'decision_not_due': Msg(
    'This entry isn’t due for a check-back yet.',
    'Ce n’est pas encore le moment de revenir sur cette décision.',
  ),
  'decision_answered': Msg(
    'You’ve already answered this one.',
    'Vous avez déjà répondu à celle-ci.',
  ),
  'decision_not_found': Msg(
    'That entry isn’t in your log anymore.',
    'Cette décision n’est plus dans votre journal.',
  ),
  'bad_outcome': Msg('Pick one of the three answers.', 'Choisissez l’une des trois réponses.'),
  'charter_nothing_waiting': Msg(
    'Nothing is waiting to be confirmed.',
    'Rien n’attend de confirmation.',
  ),
  'draft_not_found': Msg(
    'There’s no draft to sign. Reopen your Charter and try again.',
    'Il n’y a pas de brouillon à signer. Rouvrez votre charte et réessayez.',
  ),
  'read_failed': Msg(
    'This couldn’t be loaded — try again.',
    'Le contenu n’a pas pu être chargé — réessayez.',
  ),
  'invoke_failed': Msg(
    'The request didn’t go through — try again.',
    'La demande n’a pas abouti — réessayez.',
  ),
  'stream_failed': Msg(
    'The reply was interrupted — try again.',
    'La réponse a été interrompue — réessayez.',
  ),
  'export_failed': Msg(
    'The export couldn’t be built — try again.',
    'L’exportation n’a pas pu être produite — réessayez.',
  ),
  'delete_failed': Msg(
    'The deletion didn’t complete — try again.',
    'La suppression n’a pas abouti — réessayez.',
  ),
  'ledger_write_failed': Msg(
    'The ledger entry couldn’t be recorded — nothing changed.',
    'L’écriture n’a pas pu être inscrite au registre — rien n’a changé.',
  ),
  'not_found': Msg('That item no longer exists.', 'Cet élément n’existe plus.'),
  'aborted': Msg('Stopped.', 'Arrêté.'),
  'network': Msg(
    'No connection to the server — check the network and try again.',
    'Aucune connexion au serveur — vérifiez le réseau et réessayez.',
  ),
  'unconfigured': Msg(
    'The data service isn’t configured for this build.',
    'Le service de données n’est pas configuré pour cette version.',
  ),
  'unauthorized': Msg(
    'Your session has ended — sign in again.',
    'Votre session a pris fin — reconnectez-vous.',
  ),
  'no_access': Msg('You don’t have access to this.', 'Vous n’avez pas accès à cette action.'),
  'not_admin': Msg(
    'Only the owner can do this.',
    'Seul le propriétaire peut effectuer cette action.',
  ),
  'rate_limited': Msg(
    'Too many requests — wait a moment and try again.',
    'Trop de demandes — patientez un instant et réessayez.',
  ),
  'usage_claim_failed': Msg(
    'The usage allowance couldn’t be checked — try again shortly.',
    'L’allocation d’utilisation n’a pas pu être vérifiée — réessayez sous peu.',
  ),
  'model_unavailable': Msg(
    'The assistant is unavailable right now — try again shortly.',
    'L’assistante est indisponible pour le moment — réessayez sous peu.',
  ),
  'order_not_open': Msg(
    'This order is no longer open — it was already executed, cancelled or expired.',
    'Cet ordre n’est plus ouvert — il a déjà été exécuté, annulé ou a expiré.',
  ),
  'order_not_found': Msg('That order no longer exists.', 'Cet ordre n’existe plus.'),
  'execution_failed': Msg(
    'The order couldn’t be executed — nothing was recorded.',
    'L’ordre n’a pas pu être exécuté — rien n’a été inscrit.',
  ),
  'fill_price_required': Msg(
    'Enter a fill price — there’s no current price to use.',
    'Entrez un prix d’exécution — aucun cours actuel n’est disponible.',
  ),
  'invalid_quantity': Msg(
    'Enter a valid quantity above zero.',
    'Entrez une quantité valide supérieure à zéro.', // [FR self-authored]
  ),
  'invalid_price': Msg(
    'Enter a valid price above zero.',
    'Entrez un prix valide supérieur à zéro.', // [FR self-authored]
  ),
  'limit_price_required': Msg(
    'Enter a price limit for this order.',
    'Entrez une limite de prix pour cet ordre.', // [FR self-authored]
  ),
  'realized_export_too_large': Msg(
    'This year has too many rows to export in one file.',
    'Cette année contient trop de lignes pour être exportées dans un seul fichier.', // [FR self-authored]
  ),
  'bad_filled_at': Msg('The fill date isn’t valid.', 'La date d’exécution n’est pas valide.'),
  'no_mark': Msg(
    'No price mark for this symbol yet.',
    'Aucun cours pour ce symbole pour l’instant.',
  ),
  'overdraft': Msg(
    'Not enough cash in the account for this.',
    'Pas assez d’encaisse dans le compte pour cette opération.',
  ),
  'oversell': Msg(
    'That sells more than the account holds.',
    'Cette vente dépasse la quantité détenue.',
  ),
  'sell_nothing_held': Msg('Nothing is held to sell.', 'Aucune position à vendre.'),
  'amount_nonpositive': Msg('Enter an amount above zero.', 'Entrez un montant supérieur à zéro.'),
  'invalid_ratio': Msg(
    'Enter a split ratio above zero.',
    'Entrez un ratio de fractionnement supérieur à zéro.',
  ),
  'qty_required': Msg('Enter a quantity.', 'Entrez une quantité.'),
  'qty_unresolvable': Msg(
    'The quantity couldn’t be worked out — enter it directly.',
    'La quantité n’a pas pu être déterminée — entrez-la directement.',
  ),
  'fx_missing': Msg(
    'No exchange rate is available for this currency yet.',
    'Aucun taux de change n’est disponible pour cette devise.',
  ),
  // [FR self-authored] Native-only missing-rate answer.
  'fx_unavailable': Msg(
    'The exchange rate needed for this trade isn’t available yet.',
    'Le taux de change nécessaire à cette opération n’est pas encore disponible.',
  ),
  // [FR self-authored] Native-only mixed-currency refusal.
  'fill_currency_mismatch': Msg(
    'This trade can’t be recorded because the price currency no longer matches the currency of the recorded cost.',
    'Cette opération ne peut pas être enregistrée parce que la devise du cours ne correspond plus à celle du coût inscrit.',
  ),
  // [FR self-authored] Native-only unknown-currency refusal.
  'fill_currency_unknown': Msg(
    'This trade can’t be recorded because the price currency isn’t known.',
    'Cette opération ne peut pas être enregistrée parce que la devise du cours n’est pas connue.',
  ),
  'account_not_found': Msg('That account no longer exists.', 'Ce compte n’existe plus.'),
  'no_account': Msg('No account to record this in.', 'Aucun compte où l’inscrire.'),
  'no_paper_account': Msg('Add a paper account first.', 'Ajoutez d’abord un compte papier.'),
  'position_not_found': Msg('That position no longer exists.', 'Cette position n’existe plus.'),
  'no_position': Msg('That position no longer exists.', 'Cette position n’existe plus.'),
  'invalid_symbol': Msg('That symbol isn’t recognized.', 'Ce symbole n’est pas reconnu.'),
  'missing_symbol': Msg('Enter a symbol.', 'Entrez un symbole.'),
  'missing_text': Msg('Enter some text first.', 'Entrez d’abord du texte.'),
  'empty_message': Msg('Write a message first.', 'Écrivez d’abord un message.'),
  'thesis_not_found': Msg('That check-up no longer exists.', 'Ce suivi n’existe plus.'),
  'strategy_not_found': Msg('That alert no longer exists.', 'Cette alerte n’existe plus.'),
  'rule_not_found': Msg('That rule no longer exists.', 'Cette règle n’existe plus.'),
  'suggestion_not_found': Msg(
    'That suggestion no longer exists.',
    'Cette suggestion n’existe plus.',
  ),
  'rewrite_reason_required': Msg(
    'That deal-breaker or early warning has been reached. Say why you’re changing it — it’s kept in History.',
    'Cette condition ou ce signal a été atteint. Dites pourquoi vous le changez — c’est gardé dans l’historique.',
  ),
  'check_not_found': Msg('That question no longer exists.', 'Cette question n’existe plus.'),
  'invalid_answer': Msg(
    'That answer isn’t one of the choices.',
    'Cette réponse ne fait pas partie des choix.',
  ),
  'invite_invalid': Msg(
    'That email doesn’t look right. Check it and try again.',
    'Ce courriel semble incorrect. Vérifiez-le et réessayez.',
  ),
  'invite_limited': Msg(
    'We’ve had a lot of requests. Please try again later.',
    'Nous avons reçu beaucoup de demandes. Veuillez réessayer plus tard.',
  ),
  'invite_failed': Msg(
    'Your request didn’t go through. Please try again.',
    'Votre demande n’a pas abouti. Veuillez réessayer.',
  ),
  'rule_already_true': Msg(
    'A deal-breaker or early warning is already true today. Change its level first.',
    'Une condition de rupture ou un signal précoce est déjà vrai aujourd’hui. Changez d’abord son niveau.',
  ),
  'suggestion_transition': Msg(
    'That suggestion was already resolved.',
    'Cette suggestion a déjà été traitée.',
  ),
  'thread_not_found': Msg(
    'That conversation no longer exists.',
    'Cette conversation n’existe plus.',
  ),
  'message_not_found': Msg('That message no longer exists.', 'Ce message n’existe plus.'),
  'thread_failed': Msg(
    'The conversation couldn’t be saved — try again.',
    'La conversation n’a pas pu être enregistrée — réessayez.',
  ),
  'file_failed': Msg('The attachment couldn’t be read.', 'La pièce jointe n’a pas pu être lue.'),
  'already_undone': Msg('That was already undone.', 'Cette action a déjà été annulée.'),
  'not_undoable': Msg('That can’t be undone anymore.', 'Cette action ne peut plus être annulée.'),
  'undo_incomplete': Msg(
    'The undo only partly completed — check your portfolio.',
    'L’annulation n’a abouti qu’en partie — vérifiez le portefeuille.',
  ),
  'too_many_symbols': Msg(
    'Too many symbols for one test scan — keep it to 64 or fewer.',
    'Trop de symboles pour un essai — limitez-vous à 64.',
  ),
  'thesis_eval_failed': Msg(
    'The check-up couldn’t be run again — the next daily check will retry.',
    'Le suivi n’a pas pu être vérifié de nouveau — la prochaine vérification quotidienne réessaiera.',
  ),
  'draft_failed': Msg(
    'Tally couldn’t produce a draft — try again.',
    'Tally n’a pas pu produire de brouillon — réessayez.',
  ),
  'incomplete': Msg('Some required fields are missing.', 'Des champs obligatoires sont manquants.'),
  'duplicate': Msg('That already exists.', 'Cet élément existe déjà.'),
  'code_invalid': Msg(
    'That code is wrong or has expired — request a new one.',
    'Ce code est erroné ou expiré — demandez-en un nouveau.',
  ),
  'invite_only': Msg(
    'This email has no invitation. Access is invite-only.',
    'Ce courriel n’a pas d’invitation. L’accès est sur invitation seulement.',
  ),
  // [FR self-authored] Native-only sync conflict resolution.
  'sync_conflict': Msg(
    'Another change reached the server first. Your unsent change is still on this device.',
    'Un autre changement est arrivé au serveur avant. Votre modification non envoyée est encore sur cet appareil.',
  ),
};

/// When no code matches.
const investGenericError = Msg(
  'Something went wrong — try again.',
  'Une erreur est survenue — réessayez.',
);
