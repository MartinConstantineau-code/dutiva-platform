part of '../../sentinel.dart';

/// The core's refusals (`InvalidSentinel` codes), in words.
abstract final class SentinelRules {
  static const codes = {
    'bad_kind': Msg('Pick a kind.', 'Choisissez un type.'), // [FR self-authored]
    'bad_identifier': Msg(
      'That isn’t an address Sentinel can keep. Check the example under the field.',
      'Ce n’est pas une adresse que Sentinel peut garder. Voyez l’exemple sous le champ.',
    ), // [FR self-authored]
    'identifier_fixed': Msg(
      'An asset’s address is fixed once registered. Add a new asset instead.',
      'L’adresse d’un actif est fixée une fois inscrite. Ajoutez plutôt un nouvel actif.',
    ), // [FR self-authored]
    'kind_fixed': Msg(
      'A check keeps its kind. Add a new check instead.',
      'Une vérification garde son type. Ajoutez-en plutôt une nouvelle.',
    ), // [FR self-authored]
    'duplicate': Msg(
      'That’s already in the list.',
      'C’est déjà dans la liste.',
    ), // [FR self-authored]
    'bad_criticality': Msg(
      'Pick how much it matters.',
      'Choisissez son importance.',
    ), // [FR self-authored]
    'bad_stack': Msg(
      'Each line needs an ecosystem and a name, like npm next 15.0.0.',
      'Chaque ligne exige un écosystème et un nom, comme npm next 15.0.0.',
    ), // [FR self-authored]
    'bad_policy': Msg(
      'That probe policy isn’t allowed. An internal asset is never probed.',
      'Cette politique de sondage n’est pas permise. Un actif interne n’est jamais sondé.',
    ), // [FR self-authored]
    'bad_port': Msg(
      'A port is a number from 1 to 65535.',
      'Un port est un nombre de 1 à 65535.',
    ), // [FR self-authored]
    'too_many_ports': Msg('At most 64 ports.', '64 ports au plus.'), // [FR self-authored]
    'bad_tag': Msg(
      'Up to 20 tags of 40 characters.',
      'Jusqu’à 20 étiquettes de 40 caractères.',
    ), // [FR self-authored]
    'bad_cadence': Msg('Pick how often.', 'Choisissez la fréquence.'), // [FR self-authored]
    'bad_severity': Msg('Pick a severity.', 'Choisissez une gravité.'), // [FR self-authored]
    'bad_scope': Msg(
      'Pick assets or kinds this check looks at.',
      'Choisissez les actifs ou les types que cette vérification examine.',
    ), // [FR self-authored]
    'bad_params': Msg(
      'Check the settings for this kind of check.',
      'Vérifiez les réglages de ce type de vérification.',
    ), // [FR self-authored]
    'blank_title': Msg('A name is needed.', 'Un nom est requis.'), // [FR self-authored]
    'blank_value': Msg('Say what to watch.', 'Indiquez quoi surveiller.'), // [FR self-authored]
    'blank_reason': Msg('A reason is needed.', 'Une raison est requise.'), // [FR self-authored]
    'blank_name': Msg('A name is needed.', 'Un nom est requis.'), // [FR self-authored]
    'too_long': Msg('That’s too long.', 'C’est trop long.'), // [FR self-authored]
    'bad_status': Msg(
      'That move isn’t allowed from where it is.',
      'Ce changement n’est pas permis à cette étape.',
    ), // [FR self-authored]
    'resolved': Msg(
      'Only its check can reopen a resolved finding, if the problem comes back.',
      'Seule sa vérification peut rouvrir un constat résolu, si le problème revient.',
    ), // [FR self-authored]
    'revoked': Msg('Already revoked.', 'Déjà révoquée.'), // [FR self-authored]
    'bad_expiry': Msg(
      'Pick a date within the allowed window.',
      'Choisissez une date dans la période permise.',
    ), // [FR self-authored]
    'bad_claim': Msg('Pick what’s true.', 'Choisissez ce qui est vrai.'), // [FR self-authored]
    'no_subject': Msg('Say what it’s about.', 'Indiquez de quoi il s’agit.'), // [FR self-authored]
    'bad_framework': Msg('Pick a framework.', 'Choisissez un référentiel.'), // [FR self-authored]
    'bad_method': Msg(
      'That way of proving doesn’t fit this kind of asset.',
      'Cette façon de prouver ne convient pas à ce type d’actif.',
    ), // [FR self-authored]
    'verified': Msg('Already verified.', 'Déjà vérifié.'), // [FR self-authored]
    'archived': Msg(
      'Bring it back from the archive first.',
      'Rétablissez-le d’abord de l’archive.',
    ), // [FR self-authored]
    'no_challenge': Msg(
      'Start a verification first.',
      'Commencez d’abord une vérification.',
    ), // [FR self-authored]
    'empty_file': Msg('The file is empty.', 'Le fichier est vide.'), // [FR self-authored]
    'file_too_large': Msg(
      'The file is larger than 5 MB.',
      'Le fichier dépasse 5 Mo.',
    ), // [FR self-authored]
    'bad_format': Msg(
      'That isn’t an nmap XML report.',
      'Ce n’est pas un rapport nmap XML.',
    ), // [FR self-authored]
    'unreadable_file': Msg(
      'The file couldn’t be read.',
      'Le fichier n’a pas pu être lu.',
    ), // [FR self-authored]
    'bad_email': Msg('Enter a valid email.', 'Entrez un courriel valide.'), // [FR self-authored]
    'bad_role': Msg('Pick a role.', 'Choisissez un rôle.'), // [FR self-authored]
    'bad_date': Msg(
      'Enter a date like 2026-12-01.',
      'Entrez une date comme 2026-12-01.',
    ), // [FR self-authored]
    'admin_only': Msg(
      'Only an owner or admin can do that.',
      'Seul un propriétaire ou un administrateur peut faire cela.',
    ), // [FR self-authored]
    'not_allowed': Msg(
      'Your role doesn’t allow that.',
      'Votre rôle ne le permet pas.',
    ), // [FR self-authored]
    'name_mismatch': Msg(
      'Type the organization’s name exactly.',
      'Tapez exactement le nom de l’organisation.',
    ), // [FR self-authored]
    'organization_deletion': Msg(
      'Deletion is pending. Export what you need; an owner can cancel it first.',
      'La suppression est en attente. Exportez ce dont vous avez besoin; une personne propriétaire peut d’abord l’annuler.',
    ), // [FR self-authored]
    'not_requested': Msg(
      'No deletion was asked.',
      'Aucune suppression n’a été demandée.',
    ), // [FR self-authored]
    'last_owner': Msg(
      'An organization keeps at least one owner. Name another owner first.',
      'Une organisation garde au moins un propriétaire. Nommez-en d’abord un autre.',
    ), // [FR self-authored]
    'not_found': Msg('That’s no longer here.', 'Cela n’est plus ici.'), // [FR self-authored]
    'not_conflicted': Msg(
      'That conflict was already resolved.',
      'Ce conflit a déjà été résolu.',
    ), // [FR self-authored]
    'no_organization': Msg(
      'Name your organization first.',
      'Nommez d’abord votre organisation.',
    ), // [FR self-authored]
    'bad_managed_status': Msg(
      'The server sent managed-protection state Sentinel can’t read. Try again later.',
      'Le serveur a envoyé un état de protection gérée que Sentinel ne peut pas lire. Réessayez plus tard.',
    ), // [FR self-authored]
    'managed_state_changed': Msg(
      'That managed-protection state already changed. Check it again.',
      'Cet état de protection gérée a déjà changé. Vérifiez-le de nouveau.',
    ), // [FR self-authored]
    'bad_managed_plan_page': Msg(
      'The server sent managed-plan evidence Sentinel can’t read. Try again later.',
      'Le serveur a envoyé des preuves de plan géré que Sentinel ne peut pas lire. Réessayez plus tard.',
    ), // [FR self-authored]
    'bad_managed_audit_export': Msg(
      'The server sent managed-audit evidence Sentinel can’t verify. Nothing was saved.',
      'Le serveur a envoyé des preuves d’audit géré que Sentinel ne peut pas vérifier. Rien n’a été enregistré.',
    ), // [FR self-authored]
    'rate_limited': Msg(
      'Too soon. Try again in a few minutes.',
      'Trop tôt. Réessayez dans quelques minutes.',
    ), // [FR self-authored]
  };
}
