// Getting a model on this device, in the words every app shares
// [FR self-authored] (ADR-0018, amended 2026-11-28: Dutiva's cloud AI is
// off for now, so every assistant answers on the device). `{assistant}`
// is the assistant's name as it starts a sentence; `{name}` a model's;
// `{size}` its download; `{percent}` how far it has come.

import 'msg.dart';

/// The card an assistant shows until a model on this device can answer.
abstract final class DeviceSetupText {
  static const title = Msg(
    '{assistant} thinks on this device',
    '{assistant} réfléchit sur cet appareil',
  );
  static const body = Msg(
    'Dutiva’s cloud AI is off for now, so answers come from a model on this device. '
        'What you write stays here.',
    'L’IA infonuagique de Dutiva est désactivée pour l’instant : les réponses viennent '
        'donc d’un modèle sur cet appareil. Ce que vous écrivez reste ici.',
  );
  static const builtInGet = Msg(
    'Turn on the built-in model ({name})',
    'Activer le modèle intégré ({name})',
  );
  static const builtInGetting = Msg(
    'This device is getting its built-in model. It can take a few minutes.',
    'Cet appareil télécharge son modèle intégré. Cela peut prendre quelques minutes.',
  );
  static const gemmaGet = Msg('Download {name} ({size})', 'Télécharger {name} ({size})');
  static const gemmaGetting = Msg(
    'Downloading {name}… {percent}%',
    'Téléchargement de {name}… {percent} %',
  );
  static const gemmaNote = Msg(
    'Downloaded once and kept on this device, for your other Dutiva apps too.',
    'Téléchargé une seule fois et gardé sur cet appareil, aussi pour vos autres applications Dutiva.',
  );
  static const none = Msg(
    'This browser or device can’t run a model yet. Chrome on a computer can.',
    'Ce navigateur ou cet appareil ne peut pas encore faire fonctionner un modèle. '
        'Chrome sur un ordinateur le peut.',
  );
  static const checkAgain = Msg('Check again', 'Vérifier de nouveau');
  // Folded to one line above a conversation already under way (the desktop
  // audit, 2026-11-30) [FR self-authored].
  static const show = Msg('Set it up', 'Le configurer');
  static const hide = Msg('Later', 'Plus tard');
  static const failed = Msg(
    'That didn’t work. Try again in a moment.',
    'Ça n’a pas fonctionné. Réessayez dans un moment.',
  );
  static const sizeGb = Msg('{n} GB', '{n} Go');
}
