import 'msg.dart';

/// Every app's words for installing it from the browser (ADR-0008): the
/// browser's own prompt where it has one, else how to add it from the
/// browser's menu, so it opens in its own window like a phone app.
abstract final class InstallText {
  static const title = Msg('Install {app}', 'Installer {app}');
  static const hint = Msg(
    'Opens in its own window and works offline, like the phone app.',
    'S’ouvre dans sa propre fenêtre et fonctionne hors ligne, comme l’application mobile.',
  ); // [FR self-authored]
  static const action = Msg('Install', 'Installer');
  static const ios = Msg(
    'On iPhone or iPad: Share, then Add to Home Screen.',
    'Sur iPhone ou iPad : Partager, puis Sur l’écran d’accueil.',
  ); // [FR self-authored]
  static const android = Msg(
    'In Chrome, open the ⋮ menu and choose Install app or Add to Home screen. If this page opened inside another app, choose Open in Chrome first.',
    'Dans Chrome, ouvrez le menu ⋮ et choisissez Installer l’application ou Ajouter à l’écran d’accueil. Si cette page s’est ouverte dans une autre application, choisissez d’abord Ouvrir dans Chrome.',
  ); // [FR self-authored]
}
