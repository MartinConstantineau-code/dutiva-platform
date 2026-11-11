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
