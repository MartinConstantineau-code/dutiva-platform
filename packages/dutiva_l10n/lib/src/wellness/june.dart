// June, Mira's own voice made on the phone (ADR-0004, 2026-11-21): the
// app's own words, no web source. [FR self-authored]

part of '../../wellness.dart';

/// Mira's own voice on this phone: the offer, the download from Google
/// Play, and Remove; in a browser, the same from the web app (`…Web`).
abstract final class WellnessJune {
  static const title = Msg('Mira’s own voice', 'La voix de Mira');
  static const cardLine = Msg(
    'Her voice, made on this phone: her replies aren’t sent anywhere to be spoken.',
    'Sa voix, produite sur ce téléphone : ses réponses ne sont envoyées nulle part pour être lues à voix haute.',
  );
  static const intro = Msg(
    'Mira can speak with her own voice, made entirely on this phone, so her replies are never sent to a server to be spoken. It’s a one-time download from Google Play, and you can remove it whenever you like.',
    'Mira peut parler avec sa propre voix, produite entièrement sur ce téléphone : ses réponses ne sont jamais envoyées à un serveur pour être lues à voix haute. C’est un téléchargement unique depuis Google Play, et vous pouvez le retirer quand vous voulez.',
  );
  static const download = Msg('Download her voice ({size})', 'Télécharger sa voix ({size})');
  static const downloadNoSize = Msg('Download her voice', 'Télécharger sa voix');
  static const wifiOnly = Msg(
    'It downloads on Wi-Fi only, unless you allow mobile data.',
    'Le téléchargement se fait en Wi-Fi seulement, sauf si vous autorisez les données mobiles.',
  );
  static const downloading = Msg(
    'Downloading — {done} of {total}',
    'Téléchargement — {done} sur {total}',
  );
  static const waitingWifi = Msg(
    'Waiting for Wi-Fi to download her voice.',
    'En attente du Wi-Fi pour télécharger sa voix.',
  );
  static const useData = Msg('Use mobile data', 'Utiliser les données mobiles');
  static const confirm = Msg(
    'Google Play needs your go-ahead to continue the download.',
    'Google Play attend votre accord pour poursuivre le téléchargement.',
  );
  static const continueDownload = Msg('Continue', 'Continuer');
  static const failed = Msg(
    'The download didn’t finish. Check your connection and try again.',
    'Le téléchargement n’a pas abouti. Vérifiez votre connexion et réessayez.',
  );
  static const retry = Msg('Try again', 'Réessayer');
  static const on = Msg(
    'Mira speaks with her own voice on this phone.',
    'Mira parle avec sa propre voix sur ce téléphone.',
  );
  static const gettingReady = Msg(
    'Getting her voice ready on this phone…',
    'Préparation de sa voix sur ce téléphone…',
  );
  static const cantRun = Msg(
    'This phone can’t run her voice smoothly right now, so she uses the phone’s own voice. Power saver, heat or low memory can cause this.',
    'Ce téléphone ne peut pas faire tourner sa voix sans accroc pour l’instant, alors elle utilise la voix du téléphone. Le mode économie d’énergie, la chaleur ou le manque de mémoire peuvent en être la cause.',
  );
  static const englishOnly = Msg(
    'Her own voice speaks English for now. In French, she uses the phone’s voice.',
    'Sa propre voix parle anglais pour l’instant. En français, elle utilise la voix du téléphone.',
  );
  static const remove = Msg('Remove her voice', 'Retirer sa voix');
  static const removeAsk = Msg(
    'Remove Mira’s voice from this phone? She’ll use the phone’s own voice until you download it again.',
    'Retirer la voix de Mira de ce téléphone? Elle utilisera la voix du téléphone jusqu’à ce que vous la téléchargiez de nouveau.',
  );
  static const removed = Msg(
    'Her voice is removed from this phone.',
    'Sa voix est retirée de ce téléphone.',
  );
  static const testing = Msg(
    'Installed on this phone for testing.',
    'Installée sur ce téléphone pour des essais.',
  );
  static const chipOn = Msg('On this phone', 'Sur ce téléphone');

  // In a browser (the web app): the same voice and engine, made on the
  // device the browser runs on.
  static const cardLineWeb = Msg(
    'Her voice, made on this device: her replies aren’t sent anywhere to be spoken.',
    'Sa voix, produite sur cet appareil : ses réponses ne sont envoyées nulle part pour être lues à voix haute.',
  );
  static const introWeb = Msg(
    'Mira can speak with her own voice, made entirely on this device, in your browser, so her replies are never sent to a server to be spoken. It’s a one-time download (her voice model comes from Hugging Face), and you can remove it whenever you like.',
    'Mira peut parler avec sa propre voix, produite entièrement sur cet appareil, dans votre navigateur : ses réponses ne sont jamais envoyées à un serveur pour être lues à voix haute. C’est un téléchargement unique (son modèle de voix vient de Hugging Face), et vous pouvez le retirer quand vous voulez.',
  );
  static const keepOpen = Msg(
    'Keep this page open while it downloads.',
    'Gardez cette page ouverte pendant le téléchargement.',
  );
  static const onWeb = Msg(
    'Mira speaks with her own voice on this device.',
    'Mira parle avec sa propre voix sur cet appareil.',
  );
  static const gettingReadyWeb = Msg(
    'Getting her voice ready on this device…',
    'Préparation de sa voix sur cet appareil…',
  );
  static const cantRunWeb = Msg(
    'This device can’t run her voice smoothly in the browser right now, so she uses the browser’s own voice. Low memory or a busy device can cause this.',
    'Cet appareil ne peut pas faire tourner sa voix sans accroc dans le navigateur pour l’instant, alors elle utilise la voix du navigateur. Le manque de mémoire ou un appareil occupé peuvent en être la cause.',
  );
  static const englishOnlyWeb = Msg(
    'Her own voice speaks English for now. In French, she uses the browser’s voice.',
    'Sa propre voix parle anglais pour l’instant. En français, elle utilise la voix du navigateur.',
  );
  static const removeAskWeb = Msg(
    'Remove Mira’s voice from this browser? She’ll use the browser’s own voice until you download it again.',
    'Retirer la voix de Mira de ce navigateur? Elle utilisera la voix du navigateur jusqu’à ce que vous la téléchargiez de nouveau.',
  );
  static const removedWeb = Msg(
    'Her voice is removed from this browser.',
    'Sa voix est retirée de ce navigateur.',
  );
  static const chipOnWeb = Msg('On this device', 'Sur cet appareil');

  /// A size in megabytes, as the stores show it.
  static const megabytes = Msg('{n} MB', '{n} Mo');
}
