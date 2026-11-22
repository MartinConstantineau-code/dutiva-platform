// Mira's mind on the member's phone (ADR-0015): the app's own words, no
// web source. [FR self-authored]

part of '../../wellness.dart';

/// Mira thinking on this phone with Gemma 4: the offer, the download,
/// using it, and Remove.
abstract final class WellnessPhoneMind {
  static const cardTitle = Msg('On this phone', 'Sur ce téléphone');
  static const cardLine = Msg(
    'Gemma 4 runs right here: your conversations with Mira stay on this phone.',
    'Gemma 4 tourne ici même : vos conversations avec Mira restent sur ce téléphone.',
  );
  static const title = Msg('Mira on this phone', 'Mira sur ce téléphone');
  static const intro = Msg(
    'Mira can think right on this phone with Gemma 4, Google’s open model. Your conversations then stay on this phone, and nothing goes to Dutiva’s cloud AI. Her replies may be shorter and simpler than in the cloud.',
    'Mira peut réfléchir directement sur ce téléphone avec Gemma 4, le modèle ouvert de Google. Vos conversations restent alors sur ce téléphone, et rien ne passe par l’IA infonuagique de Dutiva. Ses réponses peuvent être plus courtes et plus simples que dans le nuage.',
  );
  static const source = Msg(
    'It’s a one-time download from Hugging Face, checked before it’s used. Only the model is downloaded; nothing about you is sent.',
    'C’est un téléchargement unique depuis Hugging Face, vérifié avant d’être utilisé. Seul le modèle est téléchargé; rien à votre sujet n’est envoyé.',
  );
  static const safety = Msg(
    'If you’re in crisis, she answers as she always does, with the same safety reply and 9-8-8.',
    'Si vous êtes en crise, elle répond comme toujours, avec la même réponse de sécurité et le 9-8-8.',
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
    'Remove Gemma 4 from this phone? If Mira thinks here, she goes back to Dutiva’s cloud. Your conversations stay.',
    'Retirer Gemma 4 de ce téléphone? Si Mira réfléchit ici, elle revient à l’IA infonuagique de Dutiva. Vos conversations restent.',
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
}
