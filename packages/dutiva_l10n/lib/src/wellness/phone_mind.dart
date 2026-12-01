// Mira's mind on the member's phone, and in the browser (ADR-0016): the
// app's own words, no web source. [FR self-authored]

part of '../../wellness.dart';

/// Mira thinking on this phone with Gemma 4: the offer, the download,
/// using it, and Remove; in a browser, the same from the web app (`…Web`).
abstract final class WellnessPhoneMind {
  static const cardTitle = Msg('On this phone', 'Sur ce téléphone');
  static const cardLine = Msg(
    'Gemma 4 runs right here: your conversations with Mira stay on this phone.',
    'Gemma 4 tourne ici même : vos conversations avec Mira restent sur ce téléphone.',
  );
  static const title = Msg('Mira on this phone', 'Mira sur ce téléphone');
  static const intro = Msg(
    'Mira can think right on this phone with Gemma 4, Google’s open model. Your conversations then stay on this phone, and nothing goes to Dutiva’s cloud AI. Her replies may be shorter and simpler than with a larger model.',
    'Mira peut réfléchir directement sur ce téléphone avec Gemma 4, le modèle ouvert de Google. Vos conversations restent alors sur ce téléphone, et rien ne passe par l’IA infonuagique de Dutiva. Ses réponses peuvent être plus courtes et plus simples qu’avec un plus grand modèle.',
  );
  static const source = Msg(
    'It’s a one-time download from Hugging Face, checked before it’s used. Only the model is downloaded; nothing about you is sent.',
    'C’est un téléchargement unique depuis Hugging Face, vérifié avant d’être utilisé. Seul le modèle est téléchargé; rien à votre sujet n’est envoyé.',
  );
  static const safety = Msg(
    'If you’re in crisis, she answers as she always does, with the same safety reply and 9‑8‑8.',
    'Si vous êtes en crise, elle répond comme toujours, avec la même réponse de sécurité et le 9‑8‑8.',
  );
  static const wifiOnly = Msg('Download on Wi-Fi only', 'Télécharger en Wi-Fi seulement');
  static const download = Msg('Download Gemma 4 ({size})', 'Télécharger Gemma 4 ({size})');
  static const downloading = Msg(
    'Downloading — {done} of {total}',
    'Téléchargement — {done} sur {total}',
  );
  static const waiting = Msg(
    'Waiting for Wi-Fi or a connection. It picks up where it left off.',
    'En attente du Wi-Fi ou d’une connexion. Le téléchargement reprendra là où il s’est arrêté.',
  );
  static const checking = Msg('Checking the download…', 'Vérification du téléchargement…');
  static const failed = Msg(
    'The download didn’t finish, or didn’t pass its check. Try again on a steady connection.',
    'Le téléchargement n’a pas abouti, ou n’a pas passé sa vérification. Réessayez avec une connexion stable.',
  );
  static const retry = Msg('Try again', 'Réessayer');
  static const ready = Msg('Gemma 4 is on this phone.', 'Gemma 4 est sur ce téléphone.');
  static const use = Msg('Let Mira think on this phone', 'Laisser Mira réfléchir sur ce téléphone');
  static const inUse = Msg('Mira thinks on this phone.', 'Mira réfléchit sur ce téléphone.');
  static const cantStart = Msg(
    'Gemma 4 couldn’t start on this phone. Try again, or remove it and download it again.',
    'Gemma 4 n’a pas pu démarrer sur ce téléphone. Réessayez, ou retirez-le et téléchargez-le de nouveau.',
  );
  static const remove = Msg('Remove Gemma 4', 'Retirer Gemma 4');
  static const removeAsk = Msg(
    'Remove Gemma 4 from this phone? If Mira thinks here, choose another place for her to think. Your conversations stay.',
    'Retirer Gemma 4 de ce téléphone? Si Mira réfléchit ici, choisissez un autre endroit où elle réfléchira. Vos conversations restent.',
  );
  static const removed = Msg(
    'Gemma 4 is removed from this phone.',
    'Gemma 4 est retiré de ce téléphone.',
  );
  static const noMemory = Msg(
    'This phone has less memory than Gemma 4 needs (6 GB).',
    'Ce téléphone a moins de mémoire que ce dont Gemma 4 a besoin (6 Go).',
  );
  static const noRoom = Msg(
    'This phone needs about 3.1 GB free to download Gemma 4.',
    'Ce téléphone doit avoir environ 3,1 Go libres pour télécharger Gemma 4.',
  );
  static const gigabytes = Msg('{n} GB', '{n} Go');

  // In a browser (the web app): the same model, run on the device's
  // graphics chip.
  static const cardTitleWeb = Msg('On this device', 'Sur cet appareil');
  static const cardLineWeb = Msg(
    'Gemma 4 runs right here, in your browser: your conversations with Mira stay on this device.',
    'Gemma 4 tourne ici même, dans votre navigateur : vos conversations avec Mira restent sur cet appareil.',
  );
  static const titleWeb = Msg('Mira on this device', 'Mira sur cet appareil');
  static const introWeb = Msg(
    'Mira can think right on this device with Gemma 4, Google’s open model, running in your browser on the device’s graphics chip. Your conversations then stay on this device, and nothing goes to Dutiva’s cloud AI. Her replies may be shorter and simpler than with a larger model, and they come whole rather than word by word.',
    'Mira peut réfléchir directement sur cet appareil avec Gemma 4, le modèle ouvert de Google, qui tourne dans votre navigateur sur la puce graphique de l’appareil. Vos conversations restent alors sur cet appareil, et rien ne passe par l’IA infonuagique de Dutiva. Ses réponses peuvent être plus courtes et plus simples qu’avec un plus grand modèle, et elles arrivent d’un bloc plutôt que mot à mot.',
  );
  static const keepOpen = Msg(
    'Keep this page open while it downloads. If it stops, it picks up where it left off.',
    'Gardez cette page ouverte pendant le téléchargement. S’il s’arrête, il reprendra là où il s’est arrêté.',
  );
  static const readyWeb = Msg('Gemma 4 is on this device.', 'Gemma 4 est sur cet appareil.');
  static const useWeb = Msg(
    'Let Mira think on this device',
    'Laisser Mira réfléchir sur cet appareil',
  );
  static const inUseWeb = Msg('Mira thinks on this device.', 'Mira réfléchit sur cet appareil.');
  static const cantStartWeb = Msg(
    'Gemma 4 couldn’t start in this browser. Reload the page and try again, or remove it and download it again.',
    'Gemma 4 n’a pas pu démarrer dans ce navigateur. Rechargez la page et réessayez, ou retirez-le et téléchargez-le de nouveau.',
  );
  static const removeAskWeb = Msg(
    'Remove Gemma 4 from this browser? If Mira thinks here, choose another place for her to think. Your conversations stay.',
    'Retirer Gemma 4 de ce navigateur? Si Mira réfléchit ici, choisissez un autre endroit où elle réfléchira. Vos conversations restent.',
  );
  static const removedWeb = Msg(
    'Gemma 4 is removed from this browser.',
    'Gemma 4 est retiré de ce navigateur.',
  );
  static const noMemoryWeb = Msg(
    'This device has less memory than Gemma 4 needs in a browser (8 GB).',
    'Cet appareil a moins de mémoire que ce dont Gemma 4 a besoin dans un navigateur (8 Go).',
  );
  static const noRoomWeb = Msg(
    'This browser needs about 2.3 GB free on the device to download Gemma 4.',
    'Ce navigateur doit avoir environ 2,3 Go libres sur l’appareil pour télécharger Gemma 4.',
  );
  static const noWebGpu = Msg(
    'This browser can’t run Gemma 4: it needs WebGPU, which recent Chrome, Edge and Safari have.',
    'Ce navigateur ne peut pas faire tourner Gemma 4 : il lui faut WebGPU, offert par les versions récentes de Chrome, d’Edge et de Safari.',
  );
}
