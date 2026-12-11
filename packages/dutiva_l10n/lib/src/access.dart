// Sensory and access settings, the same names in every app (ADR-0017,
// decision 4): first written for Wellness, now every app's. All French is
// [FR self-authored]. What a setting does in one app (its hint) is that
// app's own, except where the behaviour is the same everywhere.

import 'msg.dart';

/// The panel's title and the seven settings' names.
abstract final class AccessText {
  static const title = Msg(
    'Display and accessibility',
    'Affichage et accessibilité',
  ); // [FR self-authored]
  static const lowStimulation = Msg('Low stimulation', 'Stimulation réduite'); // [FR self-authored]
  static const reduceMotion = Msg('Reduce motion', 'Réduire les animations'); // [FR self-authored]
  static const largerText = Msg('Larger text', 'Texte plus grand'); // [FR self-authored]
  static const readingType = Msg(
    'Reading-friendly type',
    'Police facile à lire',
  ); // [FR self-authored]
  static const hideCounts = Msg(
    'Hide numbers and badges',
    'Masquer les chiffres et les pastilles',
  ); // [FR self-authored]
  static const focusMode = Msg('Focus mode', 'Mode concentration'); // [FR self-authored]
  static const highContrast = Msg('High contrast', 'Contraste élevé'); // [FR self-authored]

  // What the shared behaviour does, the same in every app.
  static const largerTextHint = Msg(
    'One step larger, on top of your device’s text size.',
    'Un cran plus grand, en plus de la taille de texte de votre appareil.',
  ); // [FR self-authored]
  static const readingTypeHint = Msg(
    'Roomier lines and wider letter spacing for long passages.',
    'Des lignes plus aérées et des lettres plus espacées pour les longs textes.',
  ); // [FR self-authored]
  static const highContrastHint = Msg(
    'Stronger text, borders and controls while keeping the app’s colours.',
    'Texte, bordures et contrôles plus marqués tout en gardant les couleurs de l’app.',
  ); // [FR self-authored]
}
