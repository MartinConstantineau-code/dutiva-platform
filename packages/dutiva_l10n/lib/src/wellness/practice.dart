// Ported from the Wellness web app (Wellness repo, commit c04af9f):
// src/i18n/messages/portal.ts (Mira's greeting on Today, the pauses, the
// guided exercises and paths) and guide.ts (guide_pause_yours); the web key
// is beside each entry. Text as the web ships it; its French is
// self-authored, so it needs the same review here before release.
//
// Nothing here keeps score: no streaks, no "missed", progress only
// accumulates (Wellness docs/PORTAL_REBUILD.md).

part of '../../wellness.dart';

/// Mira's greeting on Today, and the way into a pause.
abstract final class WellnessArrival {
  static const fallback = Msg(
    'Mira’s here when you want to talk through your day.',
    'Mira est là quand vous voulez parler de votre journée.',
  ); // mira_greeting_fallback
  static const talkWithMira = Msg(
    'Talk it through with Mira',
    'En parler avec Mira',
  ); // home_mira_cta
  static const takePause = Msg('Take a pause', 'Prendre une pause'); // pause_open_aria
  static const slowMinute = Msg('Take a slow minute', 'Prendre une minute'); // today_ack_pause
}

/// The pauses: breathe, ground, soften. Never stored.
abstract final class WellnessPause {
  static const title = Msg('A pause', 'Une pause'); // pause_title
  static const intro = Msg(
    'Pick one. Stop whenever you like — there’s no wrong way to do this.',
    'Choisissez-en une. Arrêtez quand vous voulez — il n’y a pas de mauvaise façon.',
  ); // pause_intro
  static const titles = {
    'breathe': Msg('Breathe', 'Respirer'),
    'ground': Msg('Ground', 'S’ancrer'),
    'soften': Msg('Soften', 'Relâcher'),
  }; // pause_*_t
  static const hints = {
    'breathe': Msg(
      'One slow minute, longer out than in.',
      'Une minute lente, l’expiration plus longue.',
    ),
    'ground': Msg('Five senses, back to the room.', 'Cinq sens, de retour dans la pièce.'),
    'soften': Msg(
      'Let your body unclench, one place at a time.',
      'Laisser le corps se détendre, un endroit à la fois.',
    ),
  }; // pause_*_d
  static const row = Msg(
    'A pause, whenever you need one',
    'Une pause, quand vous en avez besoin',
  ); // today_pause_t
  static const breatheIn = Msg('Breathe in', 'Inspirez'); // breathe_in
  static const breatheOut = Msg('Breathe out, slowly', 'Expirez, lentement'); // breathe_out
  static const breatheCount = Msg(
    'Breath {n} of {total}',
    'Respiration {n} sur {total}',
  ); // breathe_count
  static const breatheDone = Msg(
    'That was a minute, just for you. Stay as long as you like.',
    'C’était une minute, juste pour vous. Restez aussi longtemps que vous voulez.',
  ); // breathe_done
  static const breatheAgain = Msg('Another minute', 'Encore une minute'); // breathe_again

  /// Steps, then the closing line, per practice (ground_1..5, soften_1..5).
  static const steps = {
    'ground': [
      Msg(
        'Look around. Name five things you can see.',
        'Regardez autour de vous. Nommez cinq choses que vous voyez.',
      ),
      Msg(
        'Four things you can feel — your feet, the chair, the air.',
        'Quatre choses que vous sentez — vos pieds, la chaise, l’air.',
      ),
      Msg(
        'Three things you can hear, near or far.',
        'Trois choses que vous entendez, proches ou lointaines.',
      ),
      Msg(
        'Two things you can smell — or two scents you like.',
        'Deux odeurs autour de vous — ou deux que vous aimez.',
      ),
      Msg(
        'One thing you can taste, or one slow sip of water.',
        'Une chose que vous goûtez, ou une gorgée d’eau, lentement.',
      ),
    ],
    'soften': [
      Msg(
        'Let your jaw loosen. Teeth apart, tongue resting.',
        'Desserrez la mâchoire. Dents séparées, langue au repos.',
      ),
      Msg(
        'Let your shoulders drop away from your ears.',
        'Laissez les épaules descendre, loin des oreilles.',
      ),
      Msg(
        'Open your hands. Let your fingers rest.',
        'Ouvrez les mains. Laissez les doigts se reposer.',
      ),
      Msg('Notice your belly. Let it be soft.', 'Remarquez votre ventre. Laissez-le se relâcher.'),
      Msg(
        'Feel what is holding you up — the floor, the seat, the bed.',
        'Sentez ce qui vous soutient — le sol, le siège, le lit.',
      ),
    ],
  };
  static const done = {
    'ground': Msg(
      'You’re here, in this room, right now. That’s enough.',
      'Vous êtes ici, dans cette pièce, maintenant. C’est assez.',
    ),
    'soften': Msg(
      'Your body did that for you. Take a little of it with you.',
      'Votre corps a fait ça pour vous. Gardez-en un peu avec vous.',
    ),
  }; // ground_done, soften_done
  static const next = Msg('Next', 'Suivant'); // pause_next
  static const step = Msg('{n} of {total}', '{n} sur {total}'); // pause_step
  static const back = Msg('Choose another', 'En choisir une autre'); // pause_back
  static const finish = Msg('Done', 'Terminé'); // pause_finish
  static const safety = Msg(
    'If you’re not safe right now, call or text 9‑8‑8 — free, any time.',
    'Si vous n’êtes pas en sécurité maintenant, appelez ou textez le 9‑8‑8 — gratuit, à toute heure.',
  ); // pause_safety
  static const fromYourGuide = Msg(
    'From your guide',
    'De votre mode d’emploi',
  ); // guide_pause_yours
}

/// Guided exercises (the catalogue's own titles and steps come from the
/// server, in both languages).
abstract final class WellnessExercise {
  static const practices = Msg('Practices', 'Pratiques'); // mira_tools
  static const title = Msg('Guided practices', 'Pratiques guidées'); // mira_tools_exercises
  static const hint = Msg(
    'Short and gentle. Skip any step, stop any time.',
    'Courtes et douces. Sautez une étape, arrêtez quand vous voulez.',
  ); // mira_tools_ex_d
  static const leave = Msg('Leave', 'Quitter'); // mira_ex_leave
  static const back = Msg('Back', 'Précédent'); // mira_ex_prev
  static const step = Msg('Step {n} of {total}', 'Étape {n} sur {total}'); // mira_ex_step
  static const notePlaceholder = Msg(
    'Write here, if it helps — or just think it through.',
    'Écrivez ici si ça aide — ou prenez simplement le temps d’y penser.',
  ); // mira_ex_note_ph
  static const next = Msg('Next step', 'Étape suivante'); // mira_ex_next
  static const last = Msg('Finish', 'Terminer'); // mira_ex_last
  static const complete = Msg(
    'That’s the whole exercise — nicely done.',
    'C’était tout l’exercice — bien fait.',
  ); // mira_ex_complete
  static const reflectPlaceholder = Msg(
    'One line on how it went (optional)…',
    'Une ligne sur comment ça s’est passé (facultatif)…',
  ); // mira_ex_reflect_ph
  static const done = Msg('Done', 'Terminé'); // mira_flow_done
  static const proposal = Msg('Try this exercise', 'Essayer cet exercice'); // mira_prop_exercise
}

/// Paths: small step-by-step programs at the member's own pace.
abstract final class WellnessPaths {
  static const forYou = Msg('For you today', 'Pour vous aujourd’hui'); // home_foryou_t
  static const title = Msg('Paths', 'Parcours'); // paths_t
  static const hint = Msg(
    'Small step-by-step programs you move through at your own pace. Check a step when it happens — nothing counts against you.',
    'Des petits programmes pas à pas, à votre rythme. Cochez une étape quand elle arrive — rien ne compte contre vous.',
  ); // paths_d
  static const start = Msg('Start', 'Commencer'); // paths_start
  static const others = Msg('Other paths ({n})', 'Autres parcours ({n})'); // paths_others
  static const steps = Msg('{total} steps', '{total} étapes'); // paths_steps
  static const progress = Msg(
    '{done} of {total} steps',
    '{done} étapes sur {total}',
  ); // paths_progress
  static const finished = Msg(
    'finished — yours to revisit',
    'terminé — à revisiter quand vous voulez',
  ); // paths_finished
  static const leave = Msg('Leave this path', 'Quitter ce parcours'); // paths_leave
  static const proposal = Msg('A path', 'Un parcours'); // mira_prop_path
}

/// The library: short things that help, practices to do and reads to sit
/// with (portal.ts, library_*). The reads themselves come from the server,
/// already hedged and attributed.
abstract final class WellnessLibrary {
  static const title = Msg('Library', 'Bibliothèque'); // library_t
  static const fromLibrary = Msg('From the library', 'De la bibliothèque'); // library_from
  static const wholeShelf = Msg(
    'Or see the whole shelf.',
    'Ou voir toute l’étagère.',
  ); // library_whole_shelf [FR self-authored]
  static const intro = Msg(
    'Short things that help — practices to do and reads to sit with. Take what you need and leave the rest. Mira may offer the same ones when they fit.',
    'De petites choses qui aident — des pratiques à faire et des lectures à méditer. Prenez ce qu’il vous faut, laissez le reste. Mira peut aussi vous les proposer au bon moment.',
  ); // library_d
  static const pauseFirst = Msg(
    'Need a moment first?',
    'Besoin d’un moment d’abord ?',
  ); // library_pause_t
  static const readMinutes = Msg('{n} min read', '{n} min de lecture'); // library_read_min
  static const shortRead = Msg('A short read', 'Une courte lecture'); // library_short_read
  static const aboutMinutes = Msg('about {n} min', 'environ {n} min'); // library_minutes
  static const talkMira = Msg(
    'Talk this over with Mira',
    'En parler avec Mira',
  ); // library_talk_mira
  static const talkSeed = Msg(
    'I just read “{title}” in the library and I’d like to think it through.',
    'Je viens de lire « {title} » dans la bibliothèque et j’aimerais y réfléchir.',
  ); // library_talk_seed
  static const tryExercise = Msg('Try the exercise', 'Essayer l’exercice'); // library_try
  static const exercises = Msg('Exercises', 'Exercices'); // library_exercises_t
  static const reads = Msg('Reads', 'Lectures'); // library_reads_t
  static const search = Msg(
    'Search the library…',
    'Rechercher dans la bibliothèque…',
  ); // library_search_ph
  static const emptySearch = Msg(
    'Nothing on the shelf matches — try a different word.',
    'Rien sur les rayons ne correspond — essayez un autre mot.',
  ); // library_empty_search
  static const needTitle = Msg(
    'What would help right now?',
    'Qu’est-ce qui aiderait maintenant ?',
  ); // library_need_t
  static const allThemes = Msg('All themes', 'Tous les thèmes'); // library_all_themes
  static const chooseHint = Msg(
    'Choose what would help, or search, and its practices and reads open here.',
    'Choisissez ce qui vous aiderait, ou cherchez, et les pratiques et lectures s’ouvrent ici.',
  ); // library_choose_hint
  static const footnote = Msg(
    'Everything on this shelf is general self-help information — not therapy, diagnosis or treatment. If you’re not safe right now, call or text 9‑8‑8.',
    'Tout ce qui se trouve ici est de l’information générale d’entraide — pas une thérapie, un diagnostic ni un traitement. Si vous n’êtes pas en sécurité maintenant, appelez ou textez le 9‑8‑8.',
  ); // library_footnote

  /// Themes in the web's order (library_theme_*).
  static const themes = {
    'worry': Msg('Worry & thinking', 'Soucis et pensées'),
    'sleep': Msg('Sleep & rest', 'Sommeil et repos'),
    'motivation': Msg('Mood & motivation', 'Humeur et motivation'),
    'emotions': Msg('Emotions & writing', 'Émotions et écriture'),
    'habits': Msg('Habits & change', 'Habitudes et changement'),
    'connection': Msg('Connection', 'Lien aux autres'),
    'other': Msg('A few more', 'Quelques autres'),
  };

  /// What each theme answers (library_need_*).
  static const needs = {
    'worry': Msg('My mind won’t settle', 'Mon esprit ne se pose pas'),
    'sleep': Msg('I can’t wind down', 'Je n’arrive pas à décrocher'),
    'motivation': Msg('I can’t get going', 'Je n’arrive pas à démarrer'),
    'emotions': Msg('I’m feeling a lot', 'Je ressens beaucoup de choses'),
    'habits': Msg('I want to change something', 'J’aimerais changer quelque chose'),
    'connection': Msg('It’s about other people', 'Ça touche mes relations'),
    'other': Msg('Just looking around', 'Juste regarder'),
  };
}

/// The library's pick for the time of day, keyed like `DayPhase`.
abstract final class WellnessLibraryPick {
  static const headings = {
    'morning': Msg('For this morning', 'Pour ce matin'),
    'afternoon': Msg('For this afternoon', 'Pour cet après-midi'),
    'evening': Msg('For this evening', 'Pour ce soir'),
    'night': Msg('For tonight', 'Pour cette nuit'),
  }; // library_pick_*

  /// The exercise kinds that suit each part of the day, in order.
  static const kinds = {
    'morning': ['behavioral', 'reflective'],
    'afternoon': ['grounding', 'cognitive'],
    'evening': ['reflective', 'sleep'],
    'night': ['sleep', 'grounding'],
  }; // PICK_BY_PHASE
}

/// The Knowledge Centre (portal.ts, knowledge_*) [FR self-authored].
abstract final class WellnessKnowledge {
  static const title = Msg('Knowledge Centre', 'Centre de savoir'); // knowledge_t
  static const intro = Msg(
    'For when you want to understand something, not just get through today. Each topic is written in plain words from named sources, and says how sure it is.',
    'Pour les moments où vous voulez comprendre quelque chose, pas seulement passer la journée. Chaque sujet est écrit simplement à partir de sources nommées et dit à quel point il est sûr.',
  ); // knowledge_d
  static const card = Msg(
    'For when you want to understand something, not just get through today.',
    'Pour les moments où vous voulez comprendre quelque chose, pas seulement passer la journée.',
  ); // knowledge_card_d
  static const searchTitle = Msg(
    'In the Knowledge Centre',
    'Dans le Centre de savoir',
  ); // knowledge_search_t
  static const areas = {
    'mind_mood': Msg('Mind and mood', 'Esprit et humeur'),
    'body_sleep': Msg('Body and sleep', 'Corps et sommeil'),
    'life_stages': Msg('Life stages', 'Étapes de la vie'),
    'relationships': Msg('Relationships', 'Relations'),
    'rights_care': Msg('Your rights and care', 'Vos droits et les soins'),
    'reading_research': Msg('Reading research', 'Lire la recherche'),
  }; // knowledge_area_*
  static const sureness = Msg(
    'How sure is this?',
    'À quel point est-ce sûr?',
  ); // knowledge_sureness
  static const differences = Msg(
    'Where sources differ or stop short',
    'Où les sources divergent ou s’arrêtent',
  ); // knowledge_differences
  static const sources = Msg('Sources', 'Sources'); // knowledge_sources
  static const usedFor = Msg('Used for:', 'Utilisée pour :'); // knowledge_used_for
  static const limits = Msg('Keep in mind:', 'À garder en tête :'); // knowledge_limits
  static const sourceEnOnly = Msg('In English', 'En anglais'); // knowledge_source_en_only
  static const relatedRead = Msg('A related read', 'Une lecture liée'); // knowledge_related_read
  static const draft = Msg('Draft', 'Ébauche'); // knowledge_draft
  static const draftNote = Msg(
    'Waiting for review. Only staff can see this.',
    'En attente de révision. Seul le personnel peut voir ceci.',
  ); // knowledge_draft_note
  static const empty = Msg(
    'Nothing is here yet. Topics appear once a person has reviewed them.',
    'Il n’y a encore rien ici. Les sujets paraissent une fois révisés par une personne.',
  ); // knowledge_empty
  static const error = Msg(
    'We couldn’t load the topics. Try again in a moment.',
    'Impossible de charger les sujets. Réessayez dans un instant.',
  ); // knowledge_error
}
