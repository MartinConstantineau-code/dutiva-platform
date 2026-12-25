part of '../../careers.dart';

/// The core's refusals (`InvalidCareers`, `careers.rs`) in words.
abstract final class CareersRules {
  static const codes = <String, Msg>{
    'blank_name': Msg('Add your name.', 'Ajoutez votre nom.'), // [FR self-authored]
    'bad_email': Msg('Enter a valid email.', 'Entrez un courriel valide.'), // [FR self-authored]
    'bad_url': Msg(
      // [FR self-authored]
      'A web address starts with https://.',
      'Une adresse Web commence par https://.',
    ),
    'bad_work_authorization': Msg(
      // [FR self-authored]
      'Choose your work authorization.',
      'Choisissez votre autorisation de travail.',
    ),
    'too_long': Msg('That’s too long.', 'C’est trop long.'), // [FR self-authored]
    'no_profile': Msg(
      'Complete your profile before applying.',
      'Complétez votre profil avant de postuler.',
    ),
    'no_posting': Msg('This position is no longer available.', 'Ce poste n’est plus disponible.'),
    'posting_closed': Msg(
      'This position is no longer available.',
      'Ce poste n’est plus disponible.',
    ),
    'already_applied': Msg(
      'You’ve already applied to this role.',
      'Vous avez déjà postulé à ce poste.',
    ),
    'blank_resume': Msg('Add your résumé first', 'Ajoutez d’abord votre CV'),
    'blank_job': Msg(
      // [FR self-authored]
      'Paste the job’s title and description first.',
      'Collez d’abord le titre et la description du poste.',
    ),
    'not_found': Msg(
      // [FR self-authored]
      'That’s no longer here.',
      'Cet élément n’est plus là.',
    ),
    'application_closed': Msg(
      // [FR self-authored]
      'This application can no longer be changed.',
      'Cette candidature ne peut plus être modifiée.',
    ),
    'unsupported_file': Msg(
      // [FR self-authored]
      'Choose a PDF, Word or text file.',
      'Choisissez un fichier PDF, Word ou texte.',
    ),
    'file_too_large': Msg(
      // [FR self-authored]
      'That file is larger than 10 MB.',
      'Ce fichier dépasse 10 Mo.',
    ),
    'unreadable_file': Msg(
      // [FR self-authored]
      'That file couldn’t be read. Paste your résumé instead.',
      'Ce fichier n’a pas pu être lu. Collez plutôt votre CV.',
    ),
    'bad_autonomy': Msg(
      // [FR self-authored]
      'Choose how the agent applies.',
      'Choisissez comment l’agent postule.',
    ),
    'bad_board': Msg(
      // [FR self-authored]
      'Name a board as greenhouse:name or lever:name.',
      'Nommez un site sous la forme greenhouse:nom ou lever:nom.',
    ),
    'bad_number': Msg(
      // [FR self-authored]
      'Use a number in the range shown.',
      'Utilisez un nombre dans la plage indiquée.',
    ),
    'last_owner': Msg(
      // [FR self-authored]
      'You are the last active owner of an open organization. Name another owner or close it first.',
      'Vous êtes le dernier propriétaire actif d’une organisation ouverte. Nommez un autre propriétaire ou fermez-la d’abord.',
    ),
    'not_conflicted': Msg(
      // [FR self-authored]
      'That conflict was already resolved.',
      'Ce conflit a déjà été résolu.',
    ),
    'unknown_tool': Msg(
      'Something went wrong. Please try again.',
      'Une erreur s’est produite. Veuillez réessayer.',
    ),
  };
}
