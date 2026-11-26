// The bar on every app's doors (signing in, naming the organization): the
// same words in every app, so a person meets the same switches everywhere.
// Careers' words for its own bar (careers/common.dart), shared.

import 'msg.dart';

abstract final class DoorText {
  /// The language switch: the other language, in that language.
  static const languageSwitch = Msg('Français', 'English');
  static const languageSwitchLabel = Msg(
    // [FR self-authored]
    'Lire en français',
    'Read in English',
  );
  static const switchTheme = Msg('Light or dark', 'Clair ou sombre'); // [FR self-authored]

  /// The mark's link on the web: back to the product's page on dutiva.ca.
  static const backToSite = Msg(
    // [FR self-authored]
    'Back to dutiva.ca',
    'Retour à dutiva.ca',
  );
}
