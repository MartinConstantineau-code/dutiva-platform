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
  static const title = Msg(
    'How are you feeling today?',
    'Comment vous sentez-vous aujourd’hui?',
  ); // home_checkin_t
  static const hint = Msg(
    'Pick whatever fits, or nothing at all. There are no wrong answers.',
    'Choisissez ce qui vous ressemble, ou rien du tout. Il n’y a pas de mauvaise réponse.',
  ); // home_checkin_d

  static const moodLabel = Msg('Mood', 'Humeur'); // today_mood_label
  static const energyLabel = Msg('Energy', 'Énergie'); // today_energy_label

  /// Mood 1 to 5, in the prototype's words (the founder's direction,
  /// 2026-11-19; the web's mood_word_1..5 were Heavy, Low, Okay, Steady,
  /// Bright). The scale's five places keep their meaning: a saved 3 that
  /// read "Okay" now reads "Steady", and a saved 4 "Good". The French
  /// agrees with "humeur". [FR self-authored]
  static const moodWords = [
    Msg('Struggling', 'En difficulté'),
    Msg('Low', 'Basse'),
    Msg('Steady', 'Stable'),
    Msg('Good', 'Bonne'),
    Msg('Bright', 'Lumineuse'),
  ];

  /// Energy 1 to 5 (energy_word_1..5). The French agrees with "énergie".
  static const energyWords = [
    Msg('Drained', 'À plat'),
    Msg('Tired', 'Basse'),
    Msg('Even', 'Moyenne'),
    Msg('Awake', 'Bonne'),
    Msg('Full', 'Pleine'),
  ];

  /// "Not sure yet": an explicit choice that leaves the mood unset. It is
  /// not a sixth word on the scale, so it sits apart from the five words,
  /// under the mood row, and tapping it clears any mood word picked.
  /// [FR self-authored]
  static const moodNotSure = Msg('I don’t know yet', 'Je ne sais pas encore');

  static const sensoryLabel = Msg('Sensory load', 'Charge sensorielle'); // [FR self-authored]

  /// Sensory load 1 to 5, as words along a slider, never numbers — like
  /// mood and energy. The French agrees with "charge sensorielle".
  /// [FR self-authored]
  static const sensoryWords = [
    Msg('Quiet', 'Calme'),
    Msg('Gentle', 'Douce'),
    Msg('Busy', 'Animée'),
    Msg('A lot', 'Beaucoup'),
    Msg('Too much', 'Trop'),
  ];

  /// For screen readers: "Mood 3 of 5". Fill {label} and {value}.
  static const scaleAria = Msg('{label} {value} of 5', '{label} {value} sur 5'); // scale_aria

  /// One reflective prompt a day (today_prompt_0..6), picked by
  /// `dailyIndex`; "Another question" moves to the next.
  static const prompts = [
    Msg(
      'What’s taking up the most room in you right now?',
      'Qu’est-ce qui prend le plus de place en vous en ce moment?',
    ),
    Msg(
      'What would feel kind to yourself today?',
      'Qu’est-ce qui serait doux pour vous aujourd’hui?',
    ),
    Msg('What’s one small thing that went okay?', 'Quelle petite chose s’est bien passée?'),
    Msg('What’s your body asking for?', 'De quoi votre corps a-t-il besoin?'),
    Msg(
      'Is there something you could set down here for a while?',
      'Y a-t-il quelque chose que vous pourriez déposer ici un moment?',
    ),
    Msg('Who or what helped, even a little?', 'Qui ou quoi vous a aidé, même un peu?'),
    Msg('What do you need to hear today?', 'Qu’avez-vous besoin d’entendre aujourd’hui?'),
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

  /// The per-entry visibility choice (S2d), on the check-in and on each
  /// journal page: the same two states as a record item's Mira switch —
  /// "Just me" (only the member) or "Mira may read" (today's behaviour).
  /// Listeners and circles do not exist yet, so those audiences are
  /// shown as unavailable, never promised, and no date is named.
  /// [FR self-authored]
  static const visibilityLabel = Msg('Who can see this?', 'Qui peut voir ceci?');
  static const visibilityJustMe = Msg('Just me', 'Juste moi');
  static const visibilityMira = Msg('Mira may read', 'Mira peut lire');
  static const visibilityListener = Msg('My listener', 'Mon écoutant');
  static const visibilityCircle = Msg('My circle', 'Mon cercle');
  static const visibilityUnavailable = Msg(
    'Listeners and circles aren’t here yet.',
    'Les écoutants et les cercles ne sont pas encore là.',
  );

  /// The consent line when the check-in is "Just me": nobody else can
  /// read today's note — not Mira, and not the square either.
  /// [FR self-authored]
  static const visibilityJustMeNote = Msg(
    'Nobody else can read today’s note.',
    'Personne d’autre ne peut lire la note du jour.',
  );

  /// Sync state under a journal page. A conflict is stated without a
  /// resolution action: the resolution choice is a separate product decision.
  /// [FR self-authored]
  static const syncPending = Msg(
    'Waiting to sync',
    'En attente de synchronisation',
  ); // [FR self-authored]
  static const syncConflict = Msg(
    'Dutiva has a newer version of this page. The version here was not erased.',
    'Dutiva a une version plus récente de cette page. La version présente ici n’a pas été effacée.',
  ); // [FR self-authored]
  static const syncRefused = Msg(
    'Dutiva didn’t accept this version. The version here was not erased.',
    'Dutiva n’a pas accepté cette version. La version présente ici n’a pas été effacée.',
  ); // [FR self-authored]

  /// Sync state under a check-in and under its independent day-mode choice.
  /// A conflict is stated without a resolution action: the resolution choice
  /// is a separate product decision. [FR self-authored]
  static const checkinSyncConflict = Msg(
    'Dutiva has a newer check-in for this day. The version here was not erased.',
    'Dutiva a un bilan plus récent pour cette journée. La version présente ici n’a pas été effacée.',
  ); // [FR self-authored]
  static const checkinSyncRefused = Msg(
    'Dutiva didn’t accept this check-in. The version here was not erased.',
    'Dutiva n’a pas accepté ce bilan. La version présente ici n’a pas été effacée.',
  ); // [FR self-authored]
  static const dayModeSyncConflict = Msg(
    'Dutiva has a newer choice for this day’s mode. The choice here was not erased.',
    'Dutiva a un choix plus récent pour le mode de cette journée. Le choix présent ici n’a pas été effacé.',
  ); // [FR self-authored]
  static const dayModeSyncRefused = Msg(
    'Dutiva didn’t accept this day’s mode. The choice here was not erased.',
    'Dutiva n’a pas accepté le mode de cette journée. Le choix présent ici n’a pas été effacé.',
  ); // [FR self-authored]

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
    'Saved. Something helped today — notice what it was.',
    'Enregistré. Quelque chose a aidé aujourd’hui — prenez note de ce qui a aidé.',
  ); // today_saved_ack_bright

  /// The label over Mira's reflection on the check-in just saved: one
  /// short line in her own words, beside the acknowledgment. Dismissible;
  /// a failure leaves the save standing and the reflection absent.
  /// [FR self-authored]
  static const reflectionLabel = Msg('Mira noticed', 'Mira a remarqué');

  static const saveFailed = Msg(
    'That didn’t save — your words are still here. Try again when you’re ready.',
    'L’enregistrement n’a pas fonctionné — vos mots sont toujours là. Réessayez quand vous voulez.',
  ); // today_save_failed

  // Habits: small kindnesses, their own quiet card below the check-in.
  static const habitsTitle = Msg('Small kindnesses', 'Petites attentions'); // home_habits_t
  static const habitsHint = Msg(
    'Tick what you did. What you didn’t do doesn’t count against you.',
    'Cochez ce que vous avez fait. Le reste ne compte pas contre vous.',
  ); // habits_hint [FR self-authored]
  static const habitsEmpty = Msg(
    'Nothing here yet — add one small thing you’d like to offer yourself.',
    'Rien ici encore — ajoutez une petite chose que vous aimeriez vous offrir.',
  ); // habits_empty
  static const habitsAddPlaceholder = Msg(
    'Add a small habit…',
    'Ajouter une petite habitude…',
  ); // habits_add_placeholder
  static const habitsAdd = Msg('Add', 'Ajouter'); // habits_add

  /// Sync state under a habit and under today's independent tick. A conflict
  /// is stated without a resolution action: the resolution choice is a
  /// separate product decision. [FR self-authored]
  static const habitSyncConflict = Msg(
    'Dutiva has a newer version of this habit. The version here was not erased.',
    'Dutiva a une version plus récente de cette habitude. La version présente ici n’a pas été effacée.',
  ); // [FR self-authored]
  static const habitSyncRefused = Msg(
    'Dutiva didn’t accept this version of the habit. The version here was not erased.',
    'Dutiva n’a pas accepté cette version de l’habitude. La version présente ici n’a pas été effacée.',
  ); // [FR self-authored]
  static const habitTickSyncConflict = Msg(
    'Dutiva has a newer answer for this habit today. The answer here was not erased.',
    'Dutiva a une réponse plus récente pour cette habitude aujourd’hui. La réponse présente ici n’a pas été effacée.',
  ); // [FR self-authored]
  static const habitTickSyncRefused = Msg(
    'Dutiva didn’t accept this habit’s answer for today. The answer here was not erased.',
    'Dutiva n’a pas accepté la réponse de cette habitude pour aujourd’hui. La réponse présente ici n’a pas été effacée.',
  ); // [FR self-authored]
  static const habitMarkDone = Msg(
    'Mark {name} done today',
    'Marquer « {name} » comme fait aujourd’hui',
  ); // habit_mark_done
  static const habitUnmark = Msg(
    'Unmark {name} for today',
    'Décocher « {name} » pour aujourd’hui',
  ); // habit_unmark
  static const habitRemove = Msg('Remove {name}', 'Retirer « {name} »'); // habit_remove
  static const habitRemoveConfirm = Msg('Remove?', 'Retirer?'); // habit_remove_confirm

  // The glance: the last seven days, only what was done.
  static const glanceTitle = Msg('Your week, gently', 'Votre semaine, en douceur'); // home_glance_t
  static const glanceCheckins = (
    Msg('{n} check-in', '{n} bilan'),
    Msg('{n} check-ins', '{n} bilans'),
  ); // glance_piece_checkins_*
  static const glanceKeeps = (
    Msg('{n} habit kept', '{n} habitude gardée'),
    Msg('{n} habits kept', '{n} habitudes gardées'),
  ); // glance_piece_keeps_*
  static const glanceLead = Msg(
    'This week you made room for yourself: {pieces}.',
    'Cette semaine, vous avez pris du temps pour vous : {pieces}.',
  ); // glance_lead [FR self-authored]
  static const glanceDetailsHint = Msg(
    'Open Details for how the week felt.',
    'Ouvrez Détails pour voir comment la semaine s’est passée.',
  ); // glance_details_hint [FR self-authored]
  static const glanceEmpty = Msg(
    'Nothing yet in the last 7 days — it fills as you write.',
    'Rien encore pour les 7 derniers jours — ça se remplit au fil de vos écrits.',
  ); // glance_empty
  static const glanceExpand = Msg('Details', 'Détails'); // glance_expand
  static const glanceCollapse = Msg('Hide details', 'Masquer le détail'); // glance_collapse
  static const glanceCheckinsStat = Msg(
    'days you checked in',
    'jours avec un bilan',
  ); // glance_checkins_stat
  static const glanceMoodStat = Msg(
    'mood — averaging {v} of 5',
    'humeur — {v} sur 5 en moyenne',
  ); // glance_mood_stat
  static const glanceEnergyStat = Msg(
    'energy — averaging {v} of 5',
    'énergie — {v} sur 5 en moyenne',
  ); // glance_energy_stat
  static const glanceHabitKept = (
    Msg('{n} kept', '{n} gardée'),
    Msg('{n} kept', '{n} gardées'),
  ); // glance_habit_kept_*
  static const weekAriaMood = Msg('{day}: felt {word}', '{day} : {word}'); // home_week_aria_mood
  static const weekAriaNone = Msg(
    '{day}: no check-in',
    '{day} : pas de bilan',
  ); // home_week_aria_none
  static const lowGlance = Msg(
    'Low-battery days: {n} this month.',
    'Journées batterie faible : {n} ce mois-ci.',
  ); // guide_low_glance
  static const lowGlanceEach = Msg(
    'Low-battery days: {n} this month, and you kept something on each one.',
    'Journées batterie faible : {n} ce mois-ci, et vous avez gardé quelque chose chaque fois.',
  ); // guide_low_glance_each

  /// The glance's worded forms, when the member hides all counts (S5):
  /// the numbers become words, and the averages disappear with them.
  static const glanceCheckedIn = Msg(
    'You checked in this week.',
    'Vous avez fait un bilan cette semaine.',
  ); // [FR self-authored]
  static const glanceKept = Msg(
    'You kept some small kindnesses.',
    'Vous avez gardé quelques petites gentillesses.',
  ); // [FR self-authored]
  static const glanceLowDays = Msg(
    'Some low-battery days this month.',
    'Quelques journées batterie faible ce mois-ci.',
  ); // [FR self-authored]
  static const glanceLowDaysEach = Msg(
    'Some low-battery days this month, and you kept something on each one.',
    'Quelques journées batterie faible ce mois-ci, et vous avez gardé quelque chose chaque fois.',
  ); // [FR self-authored]

  // Your days: the days before today, newest first.
  static const daysTitle = Msg('Your days', 'Vos journées'); // home_stream_t
  static const daysEarlier = Msg(
    'Earlier days',
    'Jours précédents',
  ); // stream_earlier [FR self-authored]
  static const daysEmpty = Msg(
    'Nothing here yet — your days will flow in as you write.',
    'Rien pour l’instant — vos journées s’afficheront ici au fil de vos écrits.',
  ); // stream_empty
  static const daysYesterday = Msg('Yesterday', 'Hier'); // stream_yesterday

  // The journal: private pages among your days.
  static const entryOpen = Msg('Write a private page', 'Écrire une page privée'); // entry_open
  static const entryOpenHint = Msg(
    'For anything beyond today’s check-in — a worry, a letter, a memory.',
    'Pour ce qui dépasse le bilan du jour — une inquiétude, une lettre, un souvenir.',
  ); // entry_open_hint
  static const entryPlaceholder = Msg(
    'Write something for yourself…',
    'Écrivez quelque chose pour vous…',
  ); // entry_placeholder
  static const entryPrivateHint = Msg(
    'Private — nothing is shared unless you choose.',
    'Privé — rien n’est partagé sauf si vous le choisissez.',
  ); // entry_private_hint
  static const entryAdd = Msg('Add to your days', 'Ajouter à vos journées'); // entry_add
  static const entryShare = Msg('Let Mira read this', 'Laisser Mira lire ceci'); // entry_share
  static const entryShared = Msg('Shared with Mira', 'Partagé avec Mira'); // entry_shared_chip
  static const entryEdit = Msg('Edit', 'Modifier'); // entry_edit
  static const entryDelete = Msg('Delete', 'Supprimer'); // entry_delete
  static const entryDeleteTitle = Msg(
    'Delete this page?',
    'Supprimer cette page?',
  ); // [FR self-authored] the web asks "Sure?" in place
  static const entryDeleteBody = Msg(
    'It leaves every device, and Mira no longer reads it.',
    'Elle quitte tous vos appareils, et Mira ne la lit plus.',
  ); // [FR self-authored]

  // The Sunday letter.
  static const letterTitle = Msg('Your Sunday letter', 'Votre lettre du dimanche'); // letter_t
  static const letterNote = Msg(
    'Mira wrote this from what you chose to share this week.',
    'Mira a écrit ceci à partir de ce que vous avez choisi de partager cette semaine.',
  ); // letter_note
  static const letterSwitch = Msg('Sunday letter', 'La lettre du dimanche'); // you_letter
  static const letterSwitchHint = Msg(
    'Once a week, Mira writes a short reflection over your check-ins, kept habits and what you chose to share — the first time you open the app on a Sunday.',
    'Une fois par semaine, Mira écrit une courte rétrospective à partir de vos bilans, de vos habitudes tenues et de ce que vous avez choisi de partager — à la première ouverture de l’application le dimanche.',
  ); // you_letter_d
}

/// The web's `dailyIndex`: a stable pick for the day that turns over at
/// local midnight, with no state (src/lib/dayPhase.ts).
int dailyIndex(int length, DateTime now) {
  if (length <= 0) return 0;
  final day = DateTime.utc(now.year, now.month, now.day).millisecondsSinceEpoch ~/ 86400000;
  return day % length;
}
