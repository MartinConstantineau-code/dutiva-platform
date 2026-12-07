import 'msg.dart';

/// The shared embedding model's download copy (ADR-0030) [FR self-authored].
abstract final class MemoryModelText {
  static const title = Msg('Memory matching', 'Recherche de souvenirs');
  static const body = Msg(
    'Blink helps the assistant find related memories on this device. It is downloaded once for your Dutiva apps; memories never leave this device for it.',
    'Blink aide l’assistant à retrouver des souvenirs liés sur cet appareil. Il est téléchargé une seule fois pour vos applications Dutiva; les souvenirs ne quittent jamais cet appareil pour cela.',
  );
  static const download = Msg('Download Blink ({size})', 'Télécharger Blink ({size})');
  static const downloading = Msg(
    'Downloading Blink… {percent}%',
    'Téléchargement de Blink… {percent} %',
  );
  static const checking = Msg('Checking Blink…', 'Vérification de Blink…');
  static const ready = Msg(
    'Blink is ready. Memory matching stays on this device.',
    'Blink est prêt. La recherche de souvenirs reste sur cet appareil.',
  );
  static const remove = Msg('Remove Blink', 'Retirer Blink');
  static const failed = Msg(
    'The download didn’t finish. Try again.',
    'Le téléchargement ne s’est pas terminé. Réessayez.',
  );
  static const megabytes = Msg('{n} MB', '{n} Mo');
}
