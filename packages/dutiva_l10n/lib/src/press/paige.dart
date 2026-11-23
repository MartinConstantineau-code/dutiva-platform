part of '../../press.dart';

/// Paige, Press's assistant (ADR-0022, decision 5), and where she thinks
/// (ADR-0018). Her name is the same in both languages.
abstract final class PressPaige {
  static const name = Msg('Paige', 'Paige');
  static const intro = Msg(
    // [FR self-authored]
    'Paige drafts, finds and keeps the desk’s record with you. She never sends, posts or publishes: that stays yours.',
    'Paige rédige, cherche et tient le registre du bureau avec vous. Elle n’envoie, ne publie et ne diffuse jamais rien : cela vous revient.',
  );
  static const ask = Msg('Ask Paige', 'Demander à Paige'); // [FR self-authored]
  static const askHint = Msg(
    'Ask about an angle, a pitch, who to contact…',
    'Posez une question sur un angle, une proposition, qui contacter…',
  ); // [FR self-authored]
  static const send = Msg('Send', 'Envoyer'); // [FR self-authored]
  static const thinking = Msg('Paige is thinking…', 'Paige réfléchit…'); // [FR self-authored]
  static const conversations = Msg('Conversations', 'Conversations'); // [FR self-authored]
  static const newConversation = Msg('New conversation', 'Nouvelle conversation'); // [FR self-authored]
  static const noConversations = Msg(
    'No conversation yet.',
    'Aucune conversation pour l’instant.',
  ); // [FR self-authored]
  static const defaultThread = Msg('Your conversation', 'Votre conversation'); // [FR self-authored]
  static const onDevice = Msg('On this device only', 'Sur cet appareil seulement'); // [FR self-authored]
  static const forget = Msg('Forget this conversation', 'Oublier cette conversation'); // [FR self-authored]
  static const sources = Msg('From the desk', 'Tiré du bureau'); // [FR self-authored]
  static const did = Msg('Paige did this', 'Paige a fait ceci'); // [FR self-authored]
  static const undo = Msg('Undo', 'Annuler'); // [FR self-authored]
  static const undone = Msg('Undone', 'Annulé'); // [FR self-authored]
  static const crisisTitle = Msg('You are not alone', 'Vous n’êtes pas seul'); // [FR self-authored]
  static const call988 = Msg('Call or text 988', 'Appeler ou texter le 988'); // [FR self-authored]
  static const call911 = Msg('Call 911', 'Appeler le 911'); // [FR self-authored]

  // What goes wrong, in words.
  static const errGeneric = Msg(
    'Paige could not answer. Try again in a moment.',
    'Paige n’a pas pu répondre. Réessayez dans un moment.',
  ); // [FR self-authored]
  static const errOffline = Msg(
    'You are offline. Paige on Dutiva needs a connection; a model on this device does not.',
    'Vous êtes hors ligne. Paige sur Dutiva exige une connexion; un modèle sur cet appareil, non.',
  ); // [FR self-authored]
  static const errLimit = Msg(
    'You have reached today’s limit with Paige. It resets later.',
    'Vous avez atteint la limite d’aujourd’hui avec Paige. Elle se réinitialise plus tard.',
  ); // [FR self-authored]
  static const errTooLong = Msg(
    'That message is too long; keep it under 2,000 characters.',
    'Ce message est trop long; gardez-le sous 2 000 caractères.',
  ); // [FR self-authored]
  static const errNoDeviceModel = Msg(
    'This device has no model ready. Choose one under Where Paige thinks.',
    'Cet appareil n’a aucun modèle prêt. Choisissez-en un sous Où Paige réfléchit.',
  ); // [FR self-authored]
  static const errOwn = Msg(
    'Your own model did not answer. Check its address and key.',
    'Votre propre modèle n’a pas répondu. Vérifiez son adresse et sa clé.',
  ); // [FR self-authored]
  static const errNotReady = Msg(
    'Paige on Dutiva is not set up for this desk yet. A model on this device or your own still works.',
    'Paige sur Dutiva n’est pas encore configurée pour ce bureau. Un modèle sur cet appareil ou le vôtre fonctionne quand même.',
  ); // [FR self-authored]
  static const errUndo = Msg(
    'That can no longer be undone.',
    'Cela ne peut plus être annulé.',
  ); // [FR self-authored]

  // Where Paige thinks (ADR-0018, decision 8).
  static const thinksTitle = Msg('Where Paige thinks', 'Où Paige réfléchit'); // [FR self-authored]
  static const thinksIntro = Msg(
    'This choice is for this device only.',
    'Ce choix vaut pour cet appareil seulement.',
  ); // [FR self-authored]
  static const brainDutiva = Msg('Dutiva', 'Dutiva');
  static const brainDutivaNote = Msg(
    'Dutiva’s server answers, grounded on your desk’s records. She can add to the desk, with an undo; bigger changes wait for you in the review queue.',
    'Le serveur de Dutiva répond, en s’appuyant sur les dossiers de votre bureau. Elle peut ajouter au bureau, avec une annulation possible; les changements importants attendent votre accord dans la file de révision.',
  ); // [FR self-authored]
  static const brainDevice = Msg('This device', 'Cet appareil'); // [FR self-authored]
  static const brainDeviceNote = Msg(
    'A model on this device answers, offline. It sees only the conversation, never your desk. The conversation stays on this device.',
    'Un modèle sur cet appareil répond, hors ligne. Il ne voit que la conversation, jamais votre bureau. La conversation reste sur cet appareil.',
  ); // [FR self-authored]
  static const brainOwn = Msg('Your own model', 'Votre propre modèle'); // [FR self-authored]
  static const brainOwnNote = Msg(
    'A model you run or choose answers, with your own key if it needs one. Dutiva does not check it. It sees only the conversation; the conversation stays on this device.',
    'Un modèle que vous exploitez ou choisissez répond, avec votre propre clé au besoin. Dutiva ne le vérifie pas. Il ne voit que la conversation; celle-ci reste sur cet appareil.',
  ); // [FR self-authored]
  static const cloudNote = Msg(
    'This is a cloud provider: what you type goes to it, under its terms.',
    'Il s’agit d’un fournisseur infonuagique : ce que vous tapez lui est transmis, selon ses conditions.',
  ); // [FR self-authored]
  static const safetyNote = Msg(
    'On every choice, a message about a crisis goes to no model: it gets a fixed reply and 988.',
    'Quel que soit le choix, un message de crise ne va à aucun modèle : il reçoit une réponse fixe et le 988.',
  ); // [FR self-authored]
  static const deviceReady = Msg('Ready on this device: {name}', 'Prêt sur cet appareil : {name}'); // [FR self-authored]
  static const deviceNone = Msg(
    'This device has no model of its own.',
    'Cet appareil n’a pas de modèle à lui.',
  ); // [FR self-authored]
  static const getBuiltIn = Msg('Get {name}', 'Obtenir {name}'); // [FR self-authored]
  static const downloadGemma = Msg('Download {name} ({size})', 'Télécharger {name} ({size})'); // [FR self-authored]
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
  static const nothingFound = Msg('Nothing answered there.', 'Rien n’a répondu à cette adresse.'); // [FR self-authored]
}

/// The review queue on the Desk, and the sweep.
abstract final class PressReview {
  static const title = Msg('Waiting for you', 'En attente de votre accord'); // [FR self-authored]
  static const intro = Msg(
    'Paige proposes; nothing here happens until you accept it.',
    'Paige propose; rien ici ne se fait tant que vous ne l’acceptez pas.',
  ); // [FR self-authored]
  static const accept = Msg('Accept', 'Accepter'); // [FR self-authored]
  static const dismiss = Msg('Dismiss', 'Écarter'); // [FR self-authored]
  static const publishYourself = Msg(
    'Publishing is yours: the release opens so you can publish it.',
    'Publier vous revient : le communiqué s’ouvre pour que vous le publiiez.',
  ); // [FR self-authored]
  static const failed = Msg(
    'That could not be resolved. Try again when you are online.',
    'Cela n’a pas pu être réglé. Réessayez une fois en ligne.',
  ); // [FR self-authored]
  static const kinds = {
    'media_list': Msg('A media list', 'Une liste de médias'), // [FR self-authored]
    'brief': Msg('A brief', 'Une note'), // [FR self-authored]
    'geo_prompt': Msg('A prompt to track', 'Une question à suivre'), // [FR self-authored]
    'memory': Msg('Something to remember', 'Quelque chose à retenir'), // [FR self-authored]
    'pitch': Msg('A pitch ready to send', 'Une proposition prête à envoyer'), // [FR self-authored]
    'newsroom_publish': Msg('A release for the newsroom', 'Un communiqué pour la salle de presse'), // [FR self-authored]
  };
  static const other = Msg('A proposal', 'Une proposition'); // [FR self-authored]

  static const sweep = Msg('The sweep', 'La veille'); // [FR self-authored]
  static const neverSwept = Msg(
    'The sweep has not run yet. It reads your feeds and checks your AI-answer prompts.',
    'La veille n’a pas encore tourné. Elle lit vos fils et vérifie vos questions d’IA.',
  ); // [FR self-authored]
  static const lastSweep = Msg(
    'Last run {when}: {feeds} feeds read, {items} added, {prompts} prompts checked.',
    'Dernier passage le {when} : {feeds} fils lus, {items} ajoutés, {prompts} questions vérifiées.',
  ); // [FR self-authored]
  static const readFeeds = Msg('Read feeds now', 'Lire les fils maintenant'); // [FR self-authored]
  static const checkPrompts = Msg('Check prompts now', 'Vérifier les questions maintenant'); // [FR self-authored]
  static const asked = Msg(
    'Asked. What it finds arrives with the next sync.',
    'C’est demandé. Ce qu’elle trouve arrive à la prochaine synchronisation.',
  ); // [FR self-authored]
  static const tooSoon = Msg(
    'It just ran. Try again in a minute.',
    'Elle vient de tourner. Réessayez dans une minute.',
  ); // [FR self-authored]
}
