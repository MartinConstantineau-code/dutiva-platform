part of '../../hr.dart';

/// The calendar: the due dates of open cases and tasks. Ported from the
/// web's `calendar.ts`, whose production strings are themselves
/// self-authored in French; the weekday initials are the prototype's.
abstract final class HrCalendar {
  static const title = Msg('Calendar', 'Calendrier'); // [FR self-authored]
  static const previous = Msg('Previous month', 'Mois précédent'); // [FR self-authored]
  static const next = Msg('Next month', 'Mois suivant'); // [FR self-authored]
  static const today = Msg('This month', 'Ce mois-ci'); // [FR self-authored]
  static const deadlines = Msg(
    'Deadlines this month',
    'Échéances ce mois-ci',
  ); // [FR self-authored]
  static const none = Msg(
    'No deadlines this month.',
    'Aucune échéance ce mois-ci.',
  ); // [FR self-authored]
  static const source = Msg(
    // [FR self-authored]
    'Due dates from your open cases and tasks.',
    'Échéances tirées de vos dossiers et tâches ouverts.',
  );
  static const caseKind = Msg('Case', 'Dossier'); // [FR self-authored]
  static const taskKind = Msg('Task', 'Tâche'); // [FR self-authored]

  /// Sunday first, as the web's grid.
  static const weekdays = [
    Msg('SUN', 'DIM'),
    Msg('MON', 'LUN'),
    Msg('TUE', 'MAR'),
    Msg('WED', 'MER'),
    Msg('THU', 'JEU'),
    Msg('FRI', 'VEN'),
    Msg('SAT', 'SAM'),
  ];

  /// A day's items, for a screen reader on the grid.
  static const dayItems = Msg(
    // [FR self-authored]
    '{date}: {count} due',
    '{date} : {count} à échéance',
  );
}

/// A copy of any document, as the web's document studio exports it.
abstract final class HrDocCopy {
  static const title = Msg('Export a copy', 'Exporter une copie'); // [FR self-authored]
  static const note = Msg(
    // [FR self-authored]
    'The current version as text. Each copy shows who exported it and when, with an export ID. Dutiva doesn’t keep the copy.',
    'La version actuelle, en texte. Chaque copie indique qui l’a exportée et quand, avec un identifiant d’exportation. Dutiva ne garde pas la copie.',
  );
  static const word = Msg('Word (.docx)', 'Word (.docx)'); // [FR self-authored]
  static const pdf = Msg('PDF', 'PDF'); // [FR self-authored]
}

/// Leaving an organization (its own membership; ADR-0020, decision 9).
abstract final class HrLeave {
  static const link = Msg('Leave the organization', 'Quitter l’organisation'); // [FR self-authored]
  static const confirmTitle = Msg('Leave {name}?', 'Quitter {name}?'); // [FR self-authored]
  static const confirmBody = Msg(
    // [FR self-authored]
    'You’ll no longer see its records, and its copy leaves this device. An admin can invite you again.',
    'Vous ne verrez plus ses dossiers, et sa copie quitte cet appareil. Un administrateur peut vous inviter de nouveau.',
  );
  static const confirm = Msg('Leave', 'Quitter'); // [FR self-authored]
  static const cancel = Msg('Stay', 'Rester'); // [FR self-authored]
  static const lastOwner = Msg(
    // [FR self-authored]
    'You’re its only owner. Make another member an owner in Team and access first, or delete the organization.',
    'Personne d’autre n’en est propriétaire. Nommez d’abord un autre membre propriétaire dans Équipe et accès, ou supprimez l’organisation.',
  );
  static const offline = Msg(
    // [FR self-authored]
    'You’re offline. Connect to leave the organization.',
    'Vous êtes hors ligne. Connectez-vous pour quitter l’organisation.',
  );
  static const failed = Msg(
    'That didn’t go through. Try again.',
    'Cela n’a pas fonctionné. Réessayez.',
  ); // [FR self-authored]
}
