// Ported from the Wellness repo, src/i18n/messages/portal.ts (record_*,
// you_record_*, you_data_*, you_shared_*, you_cloud_*, you_export*,
// you_delete*): Your record and Your data, on You.

part of '../../wellness.dart';

/// Your record: facts the member wants on file, each with its own switch
/// for Mira.
abstract final class WellnessRecord {
  static const title = Msg('Your record', 'Votre dossier'); // you_record_t
  static const intro = Msg(
    'Facts you want on file — a condition, a medication, a provider, a treatment, an event. Yours to keep, change, or remove. Mira sees an item only if you let her read it.',
    'Des faits que vous voulez garder — un problème de santé, un médicament, un professionnel, un traitement, un événement. À vous de les garder, modifier ou retirer. Mira ne lit un élément que si vous l’y autorisez.',
  ); // you_record_d
  static const syncPending = Msg(
    'Waiting to sync',
    'En attente de synchronisation',
  ); // [FR self-authored]
  static const syncConflict = Msg(
    'Dutiva has a newer version of this item. The version here was not erased.',
    'Dutiva a une version plus récente de cet élément. La version présente ici n’a pas été effacée.',
  ); // [FR self-authored]
  static const syncRefused = Msg(
    'Dutiva didn’t accept this version of the item. The version here was not erased.',
    'Dutiva n’a pas accepté cette version de l’élément. La version présente ici n’a pas été effacée.',
  ); // [FR self-authored]
  static const kind = Msg('Kind', 'Type'); // record_kind
  static const kinds = {
    'condition': Msg('Condition', 'Problème de santé'),
    'medication': Msg('Medication', 'Médicament'),
    'provider': Msg('Provider', 'Professionnel'),
    'treatment': Msg('Treatment', 'Traitement'),
    'event': Msg('Event', 'Événement'),
  }; // record_kind_*
  static const name = Msg('Name', 'Nom'); // record_title
  static const namePlaceholder = Msg(
    'e.g. Sertraline 50 mg',
    'ex. Sertraline 50 mg',
  ); // record_title_ph
  static const note = Msg('Note', 'Note'); // record_detail
  static const notePlaceholder = Msg(
    'Optional — anything worth remembering',
    'Facultatif — ce qui vaut la peine d’être retenu',
  ); // record_detail_ph
  static const date = Msg('Date', 'Date'); // record_date
  static const dateAdd = Msg('Add a date', 'Ajouter une date'); // [FR self-authored]
  static const dateClear = Msg('No date', 'Sans date'); // [FR self-authored]
  static const add = Msg('Add to record', 'Ajouter au dossier'); // record_add
  static const share = Msg('Let Mira read', 'Laisser Mira lire'); // record_share
  static const shared = Msg('Mira can read', 'Mira peut lire'); // record_shared
  static const remove = Msg('Remove', 'Retirer'); // record_remove
  static const none = Msg(
    'Nothing on file yet — add what you want to keep.',
    'Rien encore — ajoutez ce que vous voulez garder.',
  ); // record_none
}

/// Your data: what Mira may read and a way to stop it all, consent to
/// services outside Canada, a copy of everything, and erasing the account.
abstract final class WellnessData {
  static const title = Msg('Your data', 'Vos données'); // you_data_t
  static const intro = Msg(
    'Everything here is yours — take it with you or erase it.',
    'Tout ceci vous appartient — emportez-le ou effacez-le.',
  ); // you_data_d
  static const sharedNone = Msg(
    'Nothing is shared with Mira.',
    'Rien n’est partagé avec Mira.',
  ); // you_shared_none
  static const sharedOne = Msg(
    '1 entry shared with Mira.',
    '1 note partagée avec Mira.',
  ); // you_shared_one
  static const sharedMany = Msg(
    '{count} entries shared with Mira.',
    '{count} notes partagées avec Mira.',
  ); // you_shared_many

  /// The shared line's worded form, when the member hides all counts
  /// (S5): something is shared, without saying how much.
  static const sharedSome = Msg(
    'Some entries are shared with Mira.',
    'Quelques notes sont partagées avec Mira.',
  ); // [FR self-authored]
  static const stopSharing = Msg(
    'Stop sharing everything',
    'Tout retirer du partage',
  ); // you_revoke_all
  static const cloudTitle = Msg(
    'Let Mira use services outside Canada',
    'Permettre à Mira d’utiliser des services hors Canada',
  ); // you_cloud_t [FR self-authored]
  static const cloudHint = Msg(
    'Off by default. When on, Mira can search the web and, when we enable one, use a cloud model hosted in the United States. Your messages and the parts of your record Mira can read may then be processed there. Switch it off any time.',
    'Désactivé par défaut. Une fois activé, Mira peut chercher sur le Web et, quand nous en activons un, utiliser un modèle infonuagique hébergé aux États-Unis. Vos messages et les parties de votre dossier que Mira peut lire pourraient alors y être traités. Vous pouvez le désactiver à tout moment.',
  ); // you_cloud_d [FR self-authored]
  static const export = Msg('Download my data', 'Télécharger mes données'); // you_export
  static const exportHint = Msg(
    'A copy of everything you’ve saved here, in one file.',
    'Une copie de tout ce que vous avez enregistré ici, en un seul fichier.',
  ); // you_export_d
  static const exportSaved = Msg('Saved to {path}', 'Enregistré dans {path}'); // [FR self-authored]
  static const deleteTitle = Msg('Delete account', 'Supprimer le compte'); // you_delete_t
  static const deleteBody = Msg(
    'Removes your profile and everything saved here — entries, habits, chats, memories. This can’t be undone.',
    'Supprime votre profil et tout ce qui est enregistré — notes, habitudes, conversations, souvenirs. Irréversible.',
  ); // you_delete_d
  static const delete = Msg('Delete my account', 'Supprimer mon compte'); // you_delete
  static const deleteYes = Msg('Yes, delete everything', 'Oui, tout supprimer'); // you_delete_yes

  /// "Who can see your journey" (S7): one switch per part of the
  /// journey, over what Mira may read — the mood chart (check-ins), the
  /// milestones (record events), the journal, and Mira's patterns
  /// (pattern memories). Audiences beyond Mira are unavailable until
  /// Phases 2–3, said so here as in the per-entry choice (S2d), with no
  /// date promised. All French is [FR self-authored].
  static const journeyTitle = Msg(
    'Who can see your journey',
    'Qui peut voir votre cheminement',
  ); // [FR self-authored]
  static const journeyIntro = Msg(
    'Mira reads only the parts you leave open. Each part has its own switch. Turning one off hides that part from Mira; turning it back on shares what you’d shared before.',
    'Mira ne lit que les parties que vous laissez ouvertes. Chaque partie a son propre interrupteur. En fermer une la cache à Mira; la rouvrir partage de nouveau ce que vous aviez partagé.',
  ); // [FR self-authored]
  /// Sync state under a journey switch. A conflict is stated without a
  /// resolution action: the resolution choice is a separate product decision.
  /// [FR self-authored]
  static const journeySyncPending = Msg(
    'Waiting to sync',
    'En attente de synchronisation',
  ); // [FR self-authored]
  static const journeySyncConflict = Msg(
    'Dutiva has a newer choice for this part of your journey. The choice here was not erased.',
    'Dutiva a un choix plus récent pour cette partie de votre cheminement. Le choix présent ici n’a pas été effacé.',
  ); // [FR self-authored]
  static const journeySyncRefused = Msg(
    'Dutiva didn’t accept this choice. The choice here was not erased.',
    'Dutiva n’a pas accepté ce choix. Le choix présent ici n’a pas été effacé.',
  ); // [FR self-authored]
  static const journeyMoodChart = Msg('Mood chart', 'Graphique d’humeur'); // [FR self-authored]
  static const journeyMoodChartHint = Msg(
    'Your check-ins across twelve weeks — the moods and notes Mira may read.',
    'Vos bilans sur douze semaines — les humeurs et les notes que Mira peut lire.',
  ); // [FR self-authored]
  static const journeyMilestones = Msg('Your milestones', 'Vos jalons'); // [FR self-authored]
  static const journeyMilestonesHint = Msg(
    'The events you added to Your record.',
    'Les événements ajoutés à votre dossier.',
  ); // [FR self-authored]
  static const journeyJournal = Msg('Journal', 'Journal'); // [FR self-authored]
  static const journeyJournalHint = Msg(
    'The pages you wrote in Your days.',
    'Les pages écrites dans Vos journées.',
  ); // [FR self-authored]
  static const journeyPatterns = Msg(
    'Mira’s patterns',
    'Les tendances vues par Mira',
  ); // [FR self-authored]
  static const journeyPatternsHint = Msg(
    'The patterns Mira noticed in what you shared — what she remembers about how things tend to go.',
    'Les tendances que Mira a remarquées dans ce que vous avez partagé — ce qu’elle retient de la façon dont les choses se passent.',
  ); // [FR self-authored]
  static const journeyUnavailable = Msg(
    'Listeners and circles aren’t here yet. For now, Mira is the only one who can read any of this, and only what you leave open. Nothing is shared with anyone else.',
    'Les écoutants et les cercles ne sont pas encore là. Pour l’instant, Mira est la seule à pouvoir lire tout cela, et seulement ce que vous laissez ouvert. Rien n’est partagé avec qui que ce soit d’autre.',
  ); // [FR self-authored]
}
