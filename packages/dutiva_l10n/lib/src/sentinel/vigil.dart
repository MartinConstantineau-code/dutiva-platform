part of '../../sentinel.dart';

/// Vigil, Sentinel's assistant (ADR-0024, decision 5), and where it thinks
/// (ADR-0018, decision 8).
abstract final class SentinelVigil {
  static const name = Msg('Vigil', 'Vigil');
  static const intro = Msg(
    // [FR self-authored]
    'Vigil explains findings and proposes next steps. He changes nothing on his own: what he proposes waits for you on Watch.',
    'Vigil explique les constats et propose les prochaines étapes. Il ne change rien de lui-même : ce qu’il propose vous attend dans la veille.',
  );
  static const ask = Msg('Ask Vigil', 'Demander à Vigil'); // [FR self-authored]
  static const askHint = Msg(
    'Ask about a finding, a record, what to check next…',
    'Posez une question sur un constat, un enregistrement, quoi vérifier ensuite…',
  ); // [FR self-authored]
  static const send = Msg('Send', 'Envoyer'); // [FR self-authored]
  static const thinking = Msg('Vigil is thinking…', 'Vigil réfléchit…'); // [FR self-authored]
  static const conversations = Msg('Conversations', 'Conversations'); // [FR self-authored]
  static const newConversation = Msg(
    'New conversation',
    'Nouvelle conversation',
  ); // [FR self-authored]
  static const noConversations = Msg(
    'No conversations yet.',
    'Aucune conversation pour l’instant.',
  ); // [FR self-authored]
  static const defaultThread = Msg('Your conversation', 'Votre conversation'); // [FR self-authored]
  static const onDevice = Msg(
    'On this device only',
    'Sur cet appareil seulement',
  ); // [FR self-authored]
  static const forget = Msg(
    'Forget this conversation',
    'Oublier cette conversation',
  ); // [FR self-authored]
  static const sources = Msg('From the estate', 'Tiré du parc'); // [FR self-authored]
  static const proposed = Msg(
    'Proposed: waiting for you on Watch',
    'Proposé : vous attend dans la veille',
  ); // [FR self-authored]
  static const crisisTitle = Msg(
    'You’re not alone',
    'Quelqu’un peut vous aider',
  ); // [FR self-authored]
  static const call988 = Msg(
    'Call or text 9‑8‑8',
    'Appeler ou texter le 9‑8‑8',
  ); // [FR self-authored]
  static const call911 = Msg('Call 911', 'Appeler le 911'); // [FR self-authored]

  // Files with a message.
  static const attach = Msg('Attach a file', 'Joindre un fichier'); // [FR self-authored]
  static const removeFile = Msg('Remove {name}', 'Retirer {name}'); // [FR self-authored]
  static const attachHint = Msg(
    'Images and text files (a scan export, a log, notes), up to four.',
    'Images et fichiers texte (un export d’analyse, un journal, des notes), jusqu’à quatre.',
  ); // [FR self-authored]
  static const attachTooMany = Msg(
    'Four files at most.',
    'Quatre fichiers au plus.',
  ); // [FR self-authored]
  static const attachTooLarge = Msg(
    'That file is too large.',
    'Ce fichier est trop volumineux.',
  ); // [FR self-authored]
  static const attachUnsupported = Msg(
    'Vigil reads images and text files only (.txt, .md, .csv, .json, .xml, .log).',
    'Vigil ne lit que les images et les fichiers texte (.txt, .md, .csv, .json, .xml, .log).',
  ); // [FR self-authored]
  static const attachImageDutiva = Msg(
    'Only Vigil on Dutiva reads images. A model on this device or your own reads text files.',
    'Seul Vigil sur Dutiva lit les images. Un modèle sur cet appareil ou le vôtre lit les fichiers texte.',
  ); // [FR self-authored]
  static const attachImageNotReady = Msg(
    'Vigil can’t read images right now. Text files still work.',
    'Vigil ne peut pas lire les images pour l’instant. Les fichiers texte fonctionnent toujours.',
  ); // [FR self-authored]

  // What goes wrong, in words.
  static const errGeneric = Msg(
    'Vigil couldn’t answer. Try again in a moment.',
    'Vigil n’a pas pu répondre. Réessayez dans un moment.',
  ); // [FR self-authored]
  static const errOffline = Msg(
    'You’re offline. Vigil on Dutiva needs a connection; a model on this device doesn’t.',
    'Vous êtes hors ligne. Vigil sur Dutiva exige une connexion; un modèle sur cet appareil, non.',
  ); // [FR self-authored]
  static const errLimit = Msg(
    'You’ve reached today’s limit with Vigil. It resets tomorrow.',
    'Vous avez atteint la limite d’aujourd’hui avec Vigil. Elle se réinitialise demain.',
  ); // [FR self-authored]
  static const errTooLong = Msg(
    'That message is too long; keep it under 4,000 characters.',
    'Ce message est trop long; gardez-le sous 4 000 caractères.',
  ); // [FR self-authored]
  static const errNoDeviceModel = Msg(
    'This device has no model ready. Choose one under Where Vigil thinks.',
    'Cet appareil n’a aucun modèle prêt. Choisissez-en un sous Où Vigil réfléchit.',
  ); // [FR self-authored]
  static const errOwn = Msg(
    'Your own model didn’t answer. Check its address and key.',
    'Votre propre modèle n’a pas répondu. Vérifiez son adresse et sa clé.',
  ); // [FR self-authored]
  static const errNotReady = Msg(
    'Vigil on Dutiva isn’t set up yet. A model on this device or your own still works.',
    'Vigil sur Dutiva n’est pas encore configuré. Un modèle sur cet appareil ou le vôtre fonctionne quand même.',
  ); // [FR self-authored]

  // Where Vigil thinks (ADR-0018, decision 8).
  static const thinksTitle = Msg('Where Vigil thinks', 'Où Vigil réfléchit'); // [FR self-authored]
  static const thinksIntro = Msg(
    'This choice is for this device only.',
    'Ce choix vaut pour cet appareil seulement.',
  ); // [FR self-authored]
  static const brainDutiva = Msg('Dutiva', 'Dutiva');
  static const brainDutivaNote = Msg(
    'Dutiva’s server answers, grounded in your organization’s estate. What Vigil proposes waits for you on Watch; nothing changes until you accept it.',
    'Le serveur de Dutiva répond, en s’appuyant sur le parc de votre organisation. Ce que Vigil propose vous attend dans la veille; rien ne change avant que vous l’acceptiez.',
  ); // [FR self-authored]
  static const brainDevice = Msg('This device', 'Cet appareil'); // [FR self-authored]
  static const brainDeviceNote = Msg(
    'A model on this device answers, offline. It sees only the conversation, never your estate. The conversation stays on this device.',
    'Un modèle sur cet appareil répond, hors ligne. Il ne voit que la conversation, jamais votre parc. La conversation reste sur cet appareil.',
  ); // [FR self-authored]
  static const brainOwn = Msg('Your own model', 'Votre propre modèle'); // [FR self-authored]
  static const brainOwnNote = Msg(
    'A model you run or choose answers, with your own key if it needs one. Dutiva doesn’t check it. It sees only the conversation; the conversation stays on this device.',
    'Un modèle que vous exploitez ou choisissez répond, avec votre propre clé au besoin. Dutiva ne le vérifie pas. Il ne voit que la conversation; celle-ci reste sur cet appareil.',
  ); // [FR self-authored]
  static const cloudNote = Msg(
    'This is a cloud provider: what you type goes to it, under its terms.',
    'Il s’agit d’un fournisseur infonuagique : ce que vous tapez lui est transmis, selon ses conditions.',
  ); // [FR self-authored]
  static const safetyNote = Msg(
    'Whatever you choose, a crisis message never goes to a model. It gets a set reply with 9‑8‑8.',
    'Quel que soit votre choix, un message de crise ne va jamais à un modèle. Il reçoit une réponse fixe avec le 9‑8‑8.',
  ); // [FR self-authored]
  static const deviceReady = Msg(
    'Ready on this device: {name}',
    'Prêt sur cet appareil : {name}',
  ); // [FR self-authored]
  static const deviceNone = Msg(
    'This device has no model of its own.',
    'Cet appareil n’a pas de modèle à lui.',
  ); // [FR self-authored]
  static const getBuiltIn = Msg('Get {name}', 'Obtenir {name}'); // [FR self-authored]
  static const downloadGemma = Msg(
    'Download {name} ({size})',
    'Télécharger {name} ({size})',
  ); // [FR self-authored]
  static const removeGemma = Msg('Remove {name}', 'Retirer {name}'); // [FR self-authored]
  static const address = Msg('Address', 'Adresse'); // [FR self-authored]
  static const modelName = Msg('Model', 'Modèle'); // [FR self-authored]
  static const key = Msg('Key (if it needs one)', 'Clé (s’il en faut une)'); // [FR self-authored]
  static const keyKept = Msg(
    'A key is kept. Type a new one to replace it.',
    'Une clé est gardée. Tapez-en une nouvelle pour la remplacer.',
  ); // [FR self-authored]
  static const findIt = Msg('Find it for me', 'Le trouver pour moi'); // [FR self-authored]
  static const advanced = Msg('Advanced', 'Avancé'); // [FR self-authored]
  static const keep = Msg('Keep this model', 'Garder ce modèle'); // [FR self-authored]
  static const forgetModel = Msg('Forget this model', 'Oublier ce modèle'); // [FR self-authored]
  static const badAddress = Msg(
    'Use https, or http at a private address on your network.',
    'Utilisez https, ou http à une adresse privée de votre réseau.',
  ); // [FR self-authored]
  static const nothingFound = Msg(
    'Nothing answered there.',
    'Rien n’a répondu à cette adresse.',
  ); // [FR self-authored]
}
