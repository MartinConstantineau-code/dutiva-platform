part of '../../hr.dart';

/// An organization's own deletion, by its owner (ADR-0020; self-serve).
/// New in the native app, so every string is self-authored.
abstract final class HrClose {
  static const link = Msg(
    'Delete the organization',
    'Supprimer l’organisation',
  ); // [FR self-authored]
  static const title = Msg(
    'Delete the organization',
    'Supprimer l’organisation',
  ); // [FR self-authored]
  static const intro = Msg(
    // [FR self-authored]
    'Only an owner can do this. Nobody at Dutiva needs to approve it.',
    'Seul un propriétaire peut le faire. Personne chez Dutiva n’a à l’approuver.',
  );
  static const whatHappens = Msg('What happens', 'Ce qui se passe'); // [FR self-authored]
  static const closesNow = Msg(
    // [FR self-authored]
    'The organization closes at once, for every member, on every device.',
    'L’organisation ferme aussitôt, pour chaque membre, sur chaque appareil.',
  );
  static const purgedLater = Msg(
    // [FR self-authored]
    'After 30 days, its records and files are deleted for good. Until then, an owner can keep it.',
    'Après 30 jours, ses dossiers et ses fichiers sont supprimés pour de bon. D’ici là, un propriétaire peut la conserver.',
  );
  static const kept = Msg(
    // [FR self-authored]
    'Payment records stay with the payment processor, as the law requires. Each person’s own sign-in stays theirs.',
    'Les relevés de paiement restent chez le service de paiement, comme la loi l’exige. La connexion de chaque personne lui reste.',
  );
  static const exportFirst = Msg(
    // [FR self-authored]
    'Export the organization’s data first if you want a copy.',
    'Exportez d’abord les données de l’organisation si vous voulez en garder une copie.',
  );
  static const exportLink = Msg('Export the data', 'Exporter les données'); // [FR self-authored]
  static const confirmLabel = Msg(
    // [FR self-authored]
    'To confirm, type the organization’s name: {name}',
    'Pour confirmer, tapez le nom de l’organisation : {name}',
  );
  static const submit = Msg(
    'Delete the organization',
    'Supprimer l’organisation',
  ); // [FR self-authored]

  // The closing organizations an owner can still keep.
  static const closing = Msg(
    // [FR self-authored]
    '{name} is closed and will be deleted for good on {date}.',
    '{name} est fermée et sera supprimée pour de bon le {date}.',
  );
  static const keep = Msg(
    'Keep the organization',
    'Conserver l’organisation',
  ); // [FR self-authored]
  static const keptBack = Msg(
    // [FR self-authored]
    '{name} is open again.',
    '{name} est de nouveau ouverte.',
  );

  // Refusals, by the core's codes.
  static const wrongName = Msg(
    // [FR self-authored]
    'That is not the organization’s name. Type it as shown.',
    'Ce n’est pas le nom de l’organisation. Tapez-le tel qu’il est affiché.',
  );
  static const notOwner = Msg(
    // [FR self-authored]
    'Only an owner of the organization can delete it.',
    'Seul un propriétaire de l’organisation peut la supprimer.',
  );
  static const billingActive = Msg(
    // [FR self-authored]
    'The organization still has a paid plan. Cancel it in Plan and billing first; then you can delete the organization once the plan has ended.',
    'L’organisation a encore un forfait payant. Annulez-le d’abord dans Forfait et facturation; vous pourrez supprimer l’organisation une fois le forfait terminé.',
  );
  static const billingLink = Msg(
    'Open plan and billing',
    'Ouvrir le forfait et la facturation',
  ); // [FR self-authored]
  static const legalHold = Msg(
    // [FR self-authored]
    'Some of the organization’s records are under a legal hold, so it cannot be deleted while the hold lasts.',
    'Certains dossiers de l’organisation sont sous retenue légale; elle ne peut pas être supprimée tant que la retenue dure.',
  );
  static const alreadyAsked = Msg(
    // [FR self-authored]
    'Deletion was already asked for this organization.',
    'La suppression de cette organisation a déjà été demandée.',
  );
  static const tooLate = Msg(
    // [FR self-authored]
    'It is too late to keep this organization: it is being deleted.',
    'Il est trop tard pour conserver cette organisation : elle est en cours de suppression.',
  );
  static const offline = Msg(
    // [FR self-authored]
    'You are offline. Connect to delete or keep the organization.',
    'Vous êtes hors ligne. Connectez-vous pour supprimer ou conserver l’organisation.',
  );
  static const failed = Msg(
    // [FR self-authored]
    'That did not go through. Try again.',
    'Cela n’a pas fonctionné. Réessayez.',
  );
}
