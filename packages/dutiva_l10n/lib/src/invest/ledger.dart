// Native-only: what Invest's phone, laptop and watch apps say about the
// cash ledger on the device, its sync queue and the build. The web app has
// no such screens, so none of this is ported.
// [FR self-authored]: review before release.
//
// tool/gen_strings.dart writes the watch's subset out as Android and Apple
// string resources; change a string here and regenerate.

part of '../../invest.dart';

/// The device's cash ledger, in every native Invest client.
abstract final class InvestLedger {
  static const cash = Msg('Cash', 'Encaisse');
  static const accountsOne = Msg('{count} account', '{count} compte');
  static const accounts = Msg('{count} accounts', '{count} comptes');
  static const afterPending = Msg(
    '{amount} after {count} pending',
    '{amount} après {count} en attente',
  );
  static const preview = Msg(
    'Preview: sample accounts on this device only. Nothing syncs.',
    'Aperçu : comptes fictifs sur cet appareil seulement. Rien ne se synchronise.',
  );
  static const depositAmount = Msg('Deposit {amount}', 'Déposer {amount}');
  static const withdrawAmount = Msg('Withdraw {amount}', 'Retirer {amount}');
  static const waiting = Msg('Waiting to sync', 'En attente de synchronisation');
  static const cancelEntry = Msg('Cancel entry', 'Annuler le mouvement');
  static const recent = Msg('Recent', 'Récents');
  static const coreVersion = Msg('Dutiva core {version}', 'Noyau Dutiva {version}');

  // Failures the device itself reports. A refusal from the server reads
  // from the ported error catalogue.
  static const errOverdraft = Msg(
    'That is more than the cash in this account, pending entries included.',
    'C’est plus que l’encaisse du compte, mouvements en attente compris.',
  );
  static const errAlreadySent = Msg(
    'This entry may already have reached the server, so it can’t be cancelled here. Once it syncs, record the opposite move to undo it.',
    'Ce mouvement a peut-être déjà atteint le serveur; il ne peut donc pas être annulé ici. Une fois synchronisé, inscrivez le mouvement inverse pour l’annuler.',
  );
  static const errNotRecorded = Msg(
    'Something went wrong. Nothing was recorded.',
    'Une erreur est survenue. Rien n’a été inscrit.',
  );
}
