// Sensory & access (S5, new — not ported from the web): the panel in
// You where the member quiets the app, stills it, enlarges it, eases its
// type, hides its counts and narrows it to one thing at a time. The
// names are every app's (`AccessText`, ADR-0017); the hints here are
// Wellness's. All French is [FR self-authored].

part of '../../wellness.dart';

/// The sensory & access panel, and the worded forms the counts take
/// when the member hides them: numbers become words, or disappear.
abstract final class WellnessAccess {
  static const title = AccessText.title;

  static const intro = Msg(
    'Make the app quieter, calmer and easier to read.',
    'Rendez l’application plus calme, plus douce et plus facile à lire.',
  ); // [FR self-authored]

  static const lowStimulation = AccessText.lowStimulation;

  static const lowStimulationHint = Msg(
    'The glow on the screens goes quiet, and decoration flattens.',
    'La lueur sur les écrans s’apaise, et la décoration s’efface.',
  ); // [FR self-authored]

  static const reduceMotion = AccessText.reduceMotion;

  static const reduceMotionHint = Msg(
    'Figures hold still and changes arrive at once, even when your device allows motion.',
    'Les figures restent immobiles et les changements arrivent d’un coup, même si votre appareil autorise les animations.',
  ); // [FR self-authored]

  static const largerText = AccessText.largerText;

  static const largerTextHint = AccessText.largerTextHint;

  static const readingType = AccessText.readingType;

  static const readingTypeHint = AccessText.readingTypeHint;

  static const hideCounts = AccessText.hideCounts;

  static const hideCountsHint = Msg(
    'Numbers become words, or disappear — nothing is tallied.',
    'Les chiffres deviennent des mots, ou disparaissent — rien n’est compté.',
  ); // [FR self-authored]

  static const focusMode = AccessText.focusMode;

  static const focusModeHint = Msg(
    'One thing at a time: today only, then the rest waits.',
    'Une chose à la fois : aujourd’hui seulement, le reste attend.',
  ); // [FR self-authored]

  static const highContrast = AccessText.highContrast;

  static const highContrastHint = AccessText.highContrastHint;
}
