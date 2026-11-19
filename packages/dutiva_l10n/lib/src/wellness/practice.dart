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
    'box': Msg('Box breathing', 'Respiration en carré'), // [FR self-authored]
    'ground': Msg('Ground', 'S’ancrer'),
    'soften': Msg('Soften', 'Relâcher'),
  }; // pause_*_t
  static const hints = {
    'breathe': Msg(
      'One slow minute, longer out than in.',
      'Une minute lente, l’expiration plus longue.',
    ),
    'box': Msg(
      'Four counts in, hold, out, hold — steady and even.',
      'Quatre temps : inspirez, retenez, expirez, retenez — régulier et égal.',
    ), // [FR self-authored]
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

  /// Box breathing (4-4-4-4): four counts in, hold, out, hold, four
  /// rounds. Its own words, so it is never confused with the slow minute
  /// above — the phases are plain words, never bare numbers.
  /// [FR self-authored]
  static const boxInhale = Msg('Inhale', 'Inspirez');
  static const boxHold = Msg('Hold', 'Retenez');
  static const boxExhale = Msg('Exhale', 'Expirez');
  static const boxRound = Msg('Round {n} of {total}', 'Tour {n} sur {total}');
  static const boxDone = Msg(
    'Steady now — four sides, four rounds. Take a little of that steadiness with you.',
    'Plus calme maintenant — quatre côtés, quatre tours. Gardez un peu de ce calme avec vous.',
  );
  static const boxAgain = Msg('Once more', 'Encore une fois');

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

  /// The paths card's worded forms, when the member hides all counts
  /// (S5): the step totals and the done-of-total become words. The
  /// checkboxes themselves still show which steps are done.
  static const stepsWords = Msg(
    'A few steps, one at a time.',
    'Quelques étapes, une à la fois.',
  ); // [FR self-authored]
  static const progressWords = Msg('On your way through it.', 'En chemin.'); // [FR self-authored]
  static const othersWords = Msg('More paths', 'D’autres parcours'); // [FR self-authored]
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

/// The Knowledge Centre's review desk (portal.ts, knowledge_review_*),
/// for staff [FR self-authored].
abstract final class WellnessReview {
  static const title = Msg('Review desk', 'Bureau de révision'); // knowledge_review_t
  static const intro = Msg(
    'Nothing goes live until someone approves it here. Read both languages and check the passages behind each draft.',
    'Rien n’est mis en ligne sans une approbation ici. Lisez les deux langues et vérifiez les passages derrière chaque ébauche.',
  ); // knowledge_review_d
  static const forbidden = Msg(
    'This page is for staff.',
    'Cette page est réservée au personnel.',
  ); // knowledge_review_forbidden
  static const clear = Msg(
    'Nothing is waiting for review.',
    'Rien n’attend de révision.',
  ); // knowledge_review_clear
  static const sourcesTitle = Msg(
    'Sources to approve',
    'Sources à approuver',
  ); // knowledge_review_sources_t
  static const sourcesHint = Msg(
    'Approving a source lets Mira use this note on her next message, and lets topics cite it.',
    'Approuver une source permet à Mira d’utiliser cette note dès son prochain message, et aux sujets de la citer.',
  ); // knowledge_review_sources_d
  static const topicsTitle = Msg(
    'Topics to publish',
    'Sujets à publier',
  ); // knowledge_review_topics_t
  static const topicsHint = Msg(
    'Publishing shows a topic to every member, in both languages, and lets Mira use and cite it.',
    'Publier montre un sujet à tous les membres, dans les deux langues, et permet à Mira de l’utiliser et de le citer.',
  ); // knowledge_review_topics_d
  static const liveTitle = Msg('Live now', 'En ligne'); // knowledge_review_live_t
  static const liveHint = Msg(
    'Withdrawing takes effect at once and returns the item to draft.',
    'Le retrait prend effet tout de suite et remet l’élément en ébauche.',
  ); // knowledge_review_live_d
  static const flags = Msg('Worth a look', 'À regarder'); // knowledge_review_flags
  static const sentBack = Msg('Sent back:', 'Renvoyé :'); // knowledge_review_sent_back
  static const evidence = Msg(
    'Passages behind this draft',
    'Passages derrière cette ébauche',
  ); // knowledge_review_evidence
  static const noEvidence = Msg(
    'No passages recorded. Check this against the source.',
    'Aucun passage enregistré. Vérifiez à partir de la source.',
  ); // knowledge_review_no_evidence
  static const line = Msg('Line {n}', 'Ligne {n}'); // knowledge_review_line
  static const openSource = Msg(
    'Open the source',
    'Ouvrir la source',
  ); // knowledge_review_open_source
  static const noLicense = Msg(
    'No licence listed',
    'Aucune licence indiquée',
  ); // knowledge_review_no_license
  static const published = Msg('Date', 'Date'); // knowledge_review_published
  static const place = Msg('Place', 'Lieu'); // knowledge_review_place
  static const strengths = Msg('Strengths', 'Points forts'); // knowledge_review_strengths
  static const limits = Msg('Limits', 'Limites'); // knowledge_review_limits
  static const notFor = Msg('Not for', 'À ne pas utiliser pour'); // knowledge_review_not_for
  static const summary = Msg('Summary', 'Résumé'); // knowledge_review_summary
  static const body = Msg('Page', 'Page'); // knowledge_review_body
  static const statusApproved = Msg('approved', 'approuvée'); // knowledge_review_status_approved
  static const statusWaiting = Msg(
    'waiting for approval',
    'en attente d’approbation',
  ); // knowledge_review_status_waiting
  static const blocked = Msg(
    'Approve these sources first: {sources}.',
    'Approuvez d’abord ces sources : {sources}.',
  ); // knowledge_review_blocked
  static const confirmAppraisal = Msg(
    'I read both languages, checked the passages and reviewed the licence.',
    'J’ai lu les deux langues, vérifié les passages et examiné la licence.',
  ); // knowledge_review_confirm_appraisal
  static const confirmTopic = Msg(
    'I read both languages, checked the passages and confirmed these licences allow this use.',
    'J’ai lu les deux langues, vérifié les passages et confirmé que ces licences permettent cet usage.',
  ); // knowledge_review_confirm_topic
  static const approve = Msg('Approve', 'Approuver'); // knowledge_review_approve
  static const publish = Msg('Publish', 'Publier'); // knowledge_review_publish
  static const back = Msg('Send back', 'Renvoyer'); // knowledge_review_back
  static const withdraw = Msg('Withdraw', 'Retirer'); // knowledge_review_withdraw
  static const noteLabel = Msg(
    'What needs to change?',
    'Qu’est-ce qui doit changer?',
  ); // knowledge_review_note_label
  static const send = Msg('Send with note', 'Envoyer avec la note'); // knowledge_review_send
  static const pending = Msg(
    '{n} reviewed items can’t be found by Mira yet. This needs the embedding model to be running.',
    '{n} éléments révisés ne sont pas encore repérables par Mira. Le modèle d’indexation doit être en marche.',
  ); // knowledge_review_pending
  static const indexAgain = Msg('Try again', 'Réessayer'); // knowledge_review_index
  static const err = Msg(
    'That didn’t save. Try again in a moment.',
    'Ça n’a pas été enregistré. Réessayez dans un instant.',
  ); // knowledge_review_err
}
