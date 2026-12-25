part of '../../ops.dart';

/// The core's refusals (`InvalidOps`, `ops.rs` and its modules), in words.
/// Every code the core names has its sentence here; the app test checks
/// the list against the wiki's.
abstract final class OpsRules {
  static const codes = {
    'blank_name': Msg('A name is needed.', 'Un nom est requis.'), // [FR self-authored]
    'blank_title': Msg('A title is needed.', 'Un titre est requis.'), // [FR self-authored]
    'too_long': Msg('That’s too long.', 'C’est trop long.'), // [FR self-authored]
    'bad_kind': Msg(
      'Choose one of the kinds offered.',
      'Choisissez un des types proposés.',
    ), // [FR self-authored]
    'bad_type': Msg(
      'Choose one of the types offered.',
      'Choisissez un des types proposés.',
    ), // [FR self-authored]
    'bad_status': Msg(
      'It can’t move to that status from its current one.',
      'Ce passage d’un statut à l’autre n’est pas permis.',
    ), // [FR self-authored]
    'bad_stage': Msg(
      'Choose one of the stages offered.',
      'Choisissez une des étapes proposées.',
    ), // [FR self-authored]
    'terminal_stage': Msg(
      // [FR self-authored]
      'It’s closed and stays as it is. Start a new one instead.',
      'C’est clos et cela reste ainsi. Créez-en plutôt un nouveau.',
    ),
    'bad_reason': Msg(
      'Add a reason only when the opportunity is lost.',
      'Ajoutez une raison seulement quand l’occasion est perdue.',
    ), // [FR self-authored]
    'bad_channel': Msg(
      'Choose one of the channels offered.',
      'Choisissez un des moyens proposés.',
    ), // [FR self-authored]
    'bad_direction': Msg(
      'Choose received or sent.',
      'Choisissez reçue ou envoyée.',
    ), // [FR self-authored]
    'bad_priority': Msg(
      'Choose one of the priorities offered.',
      'Choisissez une des priorités proposées.',
    ), // [FR self-authored]
    'bad_source': Msg(
      'Some details about where this came from are missing.',
      'Il manque des renseignements sur l’origine.',
    ), // [FR self-authored]
    'bad_recurrence': Msg(
      // [FR self-authored]
      'Repeating needs a whole number of days, weeks, months or years, and an end after it starts.',
      'La répétition exige un nombre entier de jours, de semaines, de mois ou d’années, et une fin après le début.',
    ),
    'bad_position': Msg(
      'That step isn’t in the plan.',
      'Cette étape n’est pas dans le plan.',
    ), // [FR self-authored]
    'bad_offset': Msg(
      'Enter a number of days from 0 to 3650.',
      'Entrez un nombre de jours de 0 à 3650.',
    ), // [FR self-authored]
    'no_steps': Msg(
      'A plan needs at least one step to start.',
      'Un plan exige au moins une étape pour commencer.',
    ), // [FR self-authored]
    'bad_subject': Msg(
      'That record can’t be sent for approval.',
      'Ce dossier ne peut pas être soumis à une approbation.',
    ), // [FR self-authored]
    'approval_needs_manager': Msg(
      // [FR self-authored]
      'Only a manager, an admin or an owner decides an approval.',
      'Seul un gestionnaire, un administrateur ou un propriétaire décide d’une approbation.',
    ),
    'approval_not_own': Msg(
      // [FR self-authored]
      'You asked for this approval, so someone else decides it.',
      'Vous avez demandé cette approbation : quelqu’un d’autre en décide.',
    ),
    'approval_decided': Msg(
      'It has already been decided.',
      'Une décision a déjà été prise.',
    ), // [FR self-authored]
    'bad_folder': Msg(
      'A folder starts with / (like /contracts).',
      'Un dossier commence par / (comme /contrats).',
    ), // [FR self-authored]
    'bad_tag': Msg(
      'A tag is a short word or two.',
      'Une étiquette est un mot ou deux.',
    ), // [FR self-authored]
    'no_version': Msg(
      'A document is in force only once it has a version.',
      'Un document n’est en vigueur qu’une fois qu’il a une version.',
    ), // [FR self-authored]
    'bad_entity': Msg(
      'That kind of record can’t be linked.',
      'Ce type de dossier ne peut pas être lié.',
    ), // [FR self-authored]
    'immutable': Msg(
      'This record is final and can’t be changed.',
      'Ce dossier est définitif et ne peut pas être modifié.',
    ), // [FR self-authored]
    'duplicate': Msg('That’s already recorded.', 'C’est déjà consigné.'), // [FR self-authored]
    'bad_merge': Msg(
      'Choose another contact, not this one or a merged one.',
      'Choisissez un autre contact, ni celui-ci ni un contact fusionné.',
    ), // [FR self-authored]
    'bad_email': Msg('Enter a valid email.', 'Entrez un courriel valide.'), // [FR self-authored]
    'bad_member': Msg(
      'Choose someone on the team.',
      'Choisissez un membre de l’équipe.',
    ), // [FR self-authored]
    'bad_date': Msg('Choose a valid date.', 'Choisissez une date valide.'), // [FR self-authored]
    'ends_before_start': Msg(
      'It ends before it starts.',
      'La fin est avant le début.',
    ), // [FR self-authored]
    'bad_amount': Msg(
      // [FR self-authored]
      'Enter an amount like 1500 or 1500.50, with the sign it allows.',
      'Entrez un montant comme 1500 ou 1500,50, avec le signe permis.',
    ),
    'bad_currency': Msg(
      'Enter a three-letter currency, like CAD.',
      'Entrez une devise de trois lettres, comme CAD.',
    ), // [FR self-authored]
    'wrong_currency': Msg(
      'It must be in the same currency as its account or commitment.',
      'Il doit être dans la même devise que son compte ou son engagement.',
    ), // [FR self-authored]
    'currency_fixed': Msg(
      'The currency is set once amounts are recorded against it.',
      'La devise est fixée dès que des montants y sont consignés.',
    ), // [FR self-authored]
    'over_committed': Msg(
      'That’s more than the amount committed.',
      'Cela dépasse le montant engagé.',
    ), // [FR self-authored]
    'bad_percent': Msg(
      'Enter a share from 0 to 100.',
      'Entrez une part de 0 à 100.',
    ), // [FR self-authored]
    'bad_number': Msg(
      'Enter a number with at most four decimals.',
      'Entrez un nombre d’au plus quatre décimales.',
    ), // [FR self-authored]
    'entity_cycle': Msg(
      'An entity can’t hold itself, even through others.',
      'Une entité ne peut pas se détenir elle-même, même par d’autres.',
    ), // [FR self-authored]
    'already_filed': Msg(
      'It’s already recorded as filed.',
      'Elle est déjà consignée comme déposée.',
    ), // [FR self-authored]
    'bad_role': Msg(
      'Choose one of the roles offered.',
      'Choisissez un des rôles proposés.',
    ), // [FR self-authored]
    'bad_modules': Msg(
      'Give a consultant at least one module. Only consultants have modules.',
      'Donnez au moins un module à une personne consultante. Seules les personnes consultantes ont des modules.',
    ), // [FR self-authored]
    'bad_expiry': Msg(
      'Choose a day still to come.',
      'Choisissez un jour à venir.',
    ), // [FR self-authored]
    'no_company': Msg(
      'Choose the company first.',
      'Choisissez d’abord l’entreprise.',
    ), // [FR self-authored]
    'no_plan': Msg(
      'That plan isn’t on this device.',
      'Ce plan n’est pas sur cet appareil.',
    ), // [FR self-authored]
    'no_entity': Msg(
      'Choose the entity first.',
      'Choisissez d’abord l’entité.',
    ), // [FR self-authored]
    'no_party': Msg(
      'Choose the party first.',
      'Choisissez d’abord la partie.',
    ), // [FR self-authored]
    'no_account': Msg(
      'Choose the account first.',
      'Choisissez d’abord le compte.',
    ), // [FR self-authored]
    'no_commitment': Msg(
      'Choose the commitment first.',
      'Choisissez d’abord l’engagement.',
    ), // [FR self-authored]
    'sync_conflict': Msg(
      'Dutiva has a newer version of this record.',
      'Dutiva a une version plus récente de ce dossier.',
    ), // [FR self-authored]
    'key_conflict': Msg(
      'Dutiva has a different record under this identity.',
      'Dutiva a un dossier différent sous cette identité.',
    ), // [FR self-authored]
    'not_conflicted': Msg(
      'That conflict was already resolved.',
      'Ce conflit est déjà résolu.',
    ), // [FR self-authored]
    'not_allowed': Msg(
      'Your role doesn’t allow that here.',
      'Votre rôle ne le permet pas ici.',
    ), // [FR self-authored]
    'not_found': Msg(
      'It’s no longer on this device.',
      'Ce n’est plus sur cet appareil.',
    ), // [FR self-authored]
    'no_organization': Msg(
      'Choose an organization first.',
      'Choisissez d’abord une organisation.',
    ), // [FR self-authored]
    'bad_organization': Msg(
      'That organization isn’t yours.',
      'Cette organisation n’est pas la vôtre.',
    ), // [FR self-authored]
    'not_a_member': Msg(
      'You’re not a member of that organization.',
      'Vous n’êtes pas membre de cette organisation.',
    ), // [FR self-authored]
    'last_owner': Msg(
      // [FR self-authored]
      'It needs at least one owner: make someone else owner first.',
      'Elle doit garder au moins un propriétaire : nommez d’abord quelqu’un d’autre.',
    ),
    'not_signed_in': Msg(
      'Sign in again, then try again.',
      'Reconnectez-vous, puis réessayez.',
    ), // [FR self-authored]
    'not_ops': Msg(
      'This device holds another Dutiva app’s records.',
      'Cet appareil contient les dossiers d’une autre application Dutiva.',
    ), // [FR self-authored]
    'already_member': Msg(
      'They’re already on the team.',
      'Cette personne fait déjà partie de l’équipe.',
    ), // [FR self-authored]
    'already_invited': Msg(
      'An invitation to that address is already waiting.',
      'Une invitation à cette adresse attend déjà.',
    ), // [FR self-authored]
    'bad_country': Msg(
      'Enter the country’s two letters, like CA.',
      'Entrez les deux lettres du pays, comme CA.',
    ), // [FR self-authored]
    'bad_locale': Msg(
      'Choose English or French.',
      'Choisissez l’anglais ou le français.',
    ), // [FR self-authored]
    'bad_value': Msg(
      'The server refused a value in it. Check the fields and try again.',
      'Le serveur a refusé une valeur. Vérifiez les champs et réessayez.',
    ), // [FR self-authored]
    'workflow_paused': Msg(
      'It’s paused: set it to run first.',
      'Il est en pause : réglez-le d’abord pour qu’il s’exécute.',
    ), // [FR self-authored]
    'wrong_name': Msg(
      'Type the organization’s name exactly as it is.',
      'Tapez le nom de l’organisation exactement tel qu’il est.',
    ), // [FR self-authored]
    'already_closing': Msg(
      'It’s already closing.',
      'Elle est déjà en cours de fermeture.',
    ), // [FR self-authored]
    'not_closing': Msg(
      'It isn’t closing.',
      'Elle n’est pas en cours de fermeture.',
    ), // [FR self-authored]
    'too_late': Msg(
      'It’s too late: the organization has been deleted.',
      'Il est trop tard : l’organisation a été supprimée.',
    ), // [FR self-authored]
    'bad_scope': Msg(
      'Choose the whole organization or one of its modules.',
      'Choisissez toute l’organisation ou l’un de ses modules.',
    ), // [FR self-authored]
    'filing_status_by_sweep': Msg(
      // [FR self-authored]
      'Its status follows its due date. Record it as filed, or take that mark back.',
      'Son statut suit son échéance. Consignez son dépôt, ou retirez cette mention.',
    ),
  };
}
