// Sensory & access (S5, new — not ported from the web): the panel in
// You where the member quiets the app, stills it, enlarges it, eases its
// type, hides its counts and narrows it to one thing at a time. All
// French is [FR self-authored].

part of '../../wellness.dart';

/// The sensory & access panel, and the worded forms the counts take
/// when the member hides them: numbers become words, or disappear.
abstract final class WellnessAccess {
  static const title = Msg('Sensory & access', 'Sensoriel et accès'); // [FR self-authored]

  static const intro = Msg(
    'Make the app quieter, calmer and easier to read.',
    'Rendez l’app plus calme, plus douce et plus facile à lire.',
  ); // [FR self-authored]

  static const lowStimulation = Msg('Low stimulation', 'Stimulation réduite'); // [FR self-authored]

  static const lowStimulationHint = Msg(
    'The glow on the screens goes quiet, and decoration flattens.',
    'La lueur sur les écrans s’apaise, et la décoration s’efface.',
  ); // [FR self-authored]

  static const reduceMotion = Msg('Reduce motion', 'Réduire les animations'); // [FR self-authored]

  static const reduceMotionHint = Msg(
    'Figures hold still and changes arrive at once, even when your device allows motion.',
    'Les figures restent immobiles et les changements arrivent d’un coup, même si votre appareil autorise les animations.',
  ); // [FR self-authored]

  static const largerText = Msg('Larger text', 'Texte plus grand'); // [FR self-authored]

  static const largerTextHint = Msg(
    'One step larger, on top of your device’s text size.',
    'Un cran plus grand, en plus de la taille de texte de votre appareil.',
  ); // [FR self-authored]

  static const readingType = Msg(
    'Reading-friendly type',
    'Police facile à lire',
  ); // [FR self-authored]

  static const readingTypeHint = Msg(
    'Roomier lines and wider letter spacing for long passages.',
    'Des lignes plus aérées et des lettres plus espacées pour les longs textes.',
  ); // [FR self-authored]

  static const hideCounts = Msg(
    'Hide all counts',
    'Masquer tous les chiffres',
  ); // [FR self-authored]

  static const hideCountsHint = Msg(
    'Numbers become words, or disappear — nothing is tallied.',
    'Les chiffres deviennent des mots, ou disparaissent — rien n’est compté.',
  ); // [FR self-authored]

  static const focusMode = Msg('Focus mode', 'Mode concentration'); // [FR self-authored]

  static const focusModeHint = Msg(
    'One thing at a time: today only, then the rest waits.',
    'Une chose à la fois : aujourd’hui seulement, le reste attend.',
  ); // [FR self-authored]
}
