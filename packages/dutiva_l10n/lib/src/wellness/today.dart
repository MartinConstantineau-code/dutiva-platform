// Ported from the Wellness web app (Wellness repo, commit c04af9f):
// src/i18n/messages/portal.ts, the check-in on Today (TodayEntryCard.tsx);
// the web key is beside each entry. Text as the web ships it. The web marks
// its French [FR self-authored — no design handoff; reviewed against the
// copy rules], so it needs the same review here before release.
//
// Feelings are words, not dots: the member picks a word, never a number,
// and nothing here keeps score (Wellness docs/PORTAL_REBUILD.md).

part of '../../wellness.dart';

/// The day's check-in: how the member is arriving, in words, a reflective
/// prompt, and a note Mira may read.
abstract final class WellnessToday {
  static const title = Msg('How are you arriving?', 'Comment arrivez-vous ?'); // home_checkin_t
  static const hint = Msg(
    'Pick whatever fits, or nothing at all. There are no wrong answers.',
    'Choisissez ce qui vous ressemble, ou rien du tout. Il n’y a pas de mauvaise réponse.',
  ); // home_checkin_d

  static const moodLabel = Msg('Mood', 'Humeur'); // today_mood_label
  static const energyLabel = Msg('Energy', 'Énergie'); // today_energy_label

  /// Mood 1 to 5 (mood_word_1..5). The French agrees with "humeur".
  static const moodWords = [
    Msg('Heavy', 'Lourde'),
    Msg('Low', 'Basse'),
    Msg('Okay', 'Correcte'),
    Msg('Steady', 'Stable'),
    Msg('Bright', 'Lumineuse'),
  ];

  /// Energy 1 to 5 (energy_word_1..5). The French agrees with "énergie".
  static const energyWords = [
    Msg('Drained', 'Épuisée'),
    Msg('Tired', 'Fatiguée'),
    Msg('Even', 'Égale'),
    Msg('Awake', 'Éveillée'),
    Msg('Full', 'Pleine'),
  ];

  /// For screen readers: "Mood 3 of 5". Fill {label} and {value}.
  static const scaleAria = Msg('{label} {value} of 5', '{label} {value} sur 5'); // scale_aria

  /// One reflective prompt a day (today_prompt_0..6), picked by
  /// `dailyIndex`; "Another question" moves to the next.
  static const prompts = [
    Msg(
      'What’s taking up the most room in you right now?',
      'Qu’est-ce qui prend le plus de place en vous en ce moment ?',
    ),
    Msg(
      'What would feel kind to yourself today?',
      'Qu’est-ce qui serait doux pour vous aujourd’hui ?',
    ),
    Msg('What’s one small thing that went okay?', 'Quelle petite chose s’est bien passée ?'),
    Msg('What is your body asking for?', 'De quoi votre corps a-t-il besoin ?'),
    Msg(
      'Is there something you could set down here for a while?',
      'Y a-t-il quelque chose que vous pourriez déposer ici un moment ?',
    ),
    Msg('Who or what helped, even a little?', 'Qui ou quoi vous a aidé, même un peu ?'),
    Msg('What do you need to hear today?', 'Qu’avez-vous besoin d’entendre aujourd’hui ?'),
  ];
  static const anotherQuestion = Msg(
    'Another question',
    'Une autre question',
  ); // today_prompt_other

  static const placeholder = Msg(
    'A line about today — or a page, if it wants out…',
    'Une ligne sur votre journée — ou une page, si elle veut sortir…',
  ); // today_field_placeholder

  /// The consent line where the note is written (Wellness
  /// docs/CANONICAL_FACTS.md: the field is disclosed as Mira-readable).
  static const miraHint = Msg(
    'Mira can read today’s note.',
    'Mira peut lire la note du jour.',
  ); // today_mira_hint

  static const save = Msg('Save today', 'Enregistrer la journée'); // today_save
  static const update = Msg('Update', 'Mettre à jour'); // today_update
  static const saving = Msg('Saving…', 'Enregistrement…'); // today_saving

  static const savedAck = Msg(
    'Saved. Thank you for checking in with yourself today.',
    'Enregistré. Merci d’avoir pris un moment pour vous aujourd’hui.',
  ); // today_saved_ack

  /// After a mood of 1 or 2.
  static const savedAckHeavy = Msg(
    'Saved. Thank you for being honest about a hard day — you don’t have to fix it. A slow minute might help.',
    'Enregistré. Merci d’être honnête sur une journée difficile — vous n’avez rien à régler. Une minute lente pourrait aider.',
  ); // today_saved_ack_heavy

  /// After a mood of 4 or 5.
  static const savedAckBright = Msg(
    'Saved. Something helped today — it’s worth noticing what.',
    'Enregistré. Quelque chose a aidé aujourd’hui — ça vaut la peine de remarquer quoi.',
  ); // today_saved_ack_bright

  static const saveFailed = Msg(
    'That didn’t save — your words are still here. Try again when you’re ready.',
    'L’enregistrement n’a pas fonctionné — vos mots sont toujours là. Réessayez quand vous voulez.',
  ); // today_save_failed
}

/// The web's `dailyIndex`: a stable pick for the day that turns over at
/// local midnight, with no state (src/lib/dayPhase.ts).
int dailyIndex(int length, DateTime now) {
  if (length <= 0) return 0;
  final day = DateTime.utc(now.year, now.month, now.day).millisecondsSinceEpoch ~/ 86400000;
  return day % length;
}
