// Ported from the Wellness repo, src/i18n/messages/portal.ts (record_*,
// you_record_*): Your record, on You.

part of '../../wellness.dart';

/// Your record: facts the member wants on file, each with its own switch
/// for Mira.
abstract final class WellnessRecord {
  static const title = Msg('Your record', 'Votre dossier'); // you_record_t
  static const intro = Msg(
    'Facts you want on file — a condition, a medication, a provider, a treatment, an event. Yours to keep, change, or remove. Mira sees an item only if you let her read it.',
    'Des faits que vous voulez garder — une condition, un médicament, un professionnel, un traitement, un événement. À vous de les garder, modifier ou retirer. Mira ne lit un élément que si vous l’y autorisez.',
  ); // you_record_d
  static const kind = Msg('Kind', 'Type'); // record_kind
  static const kinds = {
    'condition': Msg('Condition', 'Condition'),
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
    'Optionnel — ce qui vaut la peine d’être retenu',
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
