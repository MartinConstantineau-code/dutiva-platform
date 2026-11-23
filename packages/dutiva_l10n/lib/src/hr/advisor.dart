part of '../../hr.dart';

/// The Advisor's conversation and "Where the Advisor thinks" (ADR-0021).
/// All [FR self-authored]; the same hedges in both languages.
abstract final class HrAdvisor {
  static const newConversation = Msg('New conversation', 'Nouvelle conversation');
  static const conversations = Msg('Conversations', 'Conversations');
  static const noConversations = Msg(
    'No conversations yet. Ask anything about HR at work in Canada.',
    'Aucune conversation pour l’instant. Posez toute question sur les RH au travail au Canada.',
  );
  static const ask = Msg('Ask the Advisor', 'Demandez au Conseiller');
  static const askHint = Msg(
    'Say the province, or federal, for any figure.',
    'Précisez la province, ou le fédéral, pour tout chiffre.',
  );
  static const send = Msg('Send', 'Envoyer');
  static const thinking = Msg('The Advisor is thinking…', 'Le Conseiller réfléchit…');
  static const you = Msg('You', 'Vous');
  static const onDevice = Msg('On this device', 'Sur cet appareil');
  static const legalBasis = Msg('Legal basis', 'Fondement juridique');
  static const jurisdiction = Msg('Jurisdiction', 'Juridiction');
  static const review = Msg(
    'Have qualified employment counsel review this before acting.',
    'Faites réviser ceci par un conseiller juridique qualifié en droit du travail avant d’agir.',
  );
  static const estimates = Msg('Statutory estimates', 'Estimations prévues par la loi');
  static const forget = Msg('Forget this conversation', 'Oublier cette conversation');

  // The crisis card: the same fixed resource every Dutiva app shows.
  static const crisisTitle = Msg('Help is here, right now', 'De l’aide, dès maintenant');
  static const call911 = Msg('Call 911', 'Appeler le 911');

  // Failures, by the core's codes.
  static const errOffline = Msg(
    'The Advisor on Dutiva needs a connection. Your words are still here.',
    'Le Conseiller sur Dutiva a besoin d’une connexion. Vos mots sont toujours là.',
  );
  static const errLimit = Msg(
    'You have reached the Advisor’s limit for now. Try again later.',
    'Vous avez atteint la limite du Conseiller pour le moment. Réessayez plus tard.',
  );
  static const errTooLong = Msg(
    'That is too long for one message (4,000 characters at most).',
    'C’est trop long pour un message (4 000 caractères au plus).',
  );
  static const errNoDeviceModel = Msg(
    'No model is ready on this device. Set one up in Where the Advisor thinks.',
    'Aucun modèle n’est prêt sur cet appareil. Configurez-en un dans Où le Conseiller réfléchit.',
  );
  static const errOwn = Msg(
    'Your own model did not answer. Check its address and key.',
    'Votre propre modèle n’a pas répondu. Vérifiez son adresse et sa clé.',
  );
  static const errGeneric = Msg(
    'The Advisor could not answer this time. Try again.',
    'Le Conseiller n’a pas pu répondre cette fois. Réessayez.',
  );

  // Where the Advisor thinks (ADR-0018, decision 8).
  static const thinksTitle = Msg('Where the Advisor thinks', 'Où le Conseiller réfléchit');
  static const thinksIntro = Msg(
    'This choice is for this device only.',
    'Ce choix vaut pour cet appareil seulement.',
  );
  static const brainDutiva = Msg('Dutiva', 'Dutiva');
  static const brainDutivaNote = Msg(
    'Dutiva’s server answers, grounded on HR guidance and what your organization keeps for the Advisor.',
    'Le serveur de Dutiva répond, en s’appuyant sur des conseils RH et sur ce que votre organisation garde pour le Conseiller.',
  );
  static const brainDevice = Msg('This device', 'Cet appareil');
  static const brainDeviceNote = Msg(
    'A model on this device answers, offline. It sees only the conversation, never your workspace. The conversation stays on this device.',
    'Un modèle sur cet appareil répond, hors ligne. Il ne voit que la conversation, jamais votre espace. La conversation reste sur cet appareil.',
  );
  static const brainOwn = Msg('Your own model', 'Votre propre modèle');
  static const brainOwnNote = Msg(
    'A model you run or choose answers. Dutiva does not check it. It sees only the conversation; the conversation stays on this device.',
    'Un modèle que vous exploitez ou choisissez répond. Dutiva ne le vérifie pas. Il ne voit que la conversation; celle-ci reste sur cet appareil.',
  );
  static const cloudNote = Msg(
    'This is a cloud provider: what you type goes to it, under its terms.',
    'Il s’agit d’un fournisseur infonuagique : ce que vous tapez lui est transmis, selon ses conditions.',
  );
  static const safetyNote = Msg(
    'On every choice, a message about a crisis goes to no model: it gets a fixed reply and 988.',
    'Quel que soit le choix, un message de crise ne va à aucun modèle : il reçoit une réponse fixe et le 988.',
  );
  static const deviceReady = Msg('Ready on this device: {name}', 'Prêt sur cet appareil : {name}');
  static const deviceNone = Msg(
    'This device has no model of its own.',
    'Cet appareil n’a pas de modèle à lui.',
  );
  static const getBuiltIn = Msg('Get {name}', 'Obtenir {name}');
  static const downloadGemma = Msg('Download {name} ({size})', 'Télécharger {name} ({size})');
  static const removeGemma = Msg('Remove {name}', 'Retirer {name}');
  static const address = Msg('Address', 'Adresse');
  static const modelName = Msg('Model', 'Modèle');
  static const key = Msg('Key (if it needs one)', 'Clé (s’il en faut une)');
  static const keyKept = Msg(
    'A key is kept. Type a new one to replace it.',
    'Une clé est gardée. Tapez-en une nouvelle pour la remplacer.',
  );
  static const findIt = Msg('Find it for me', 'Le trouver pour moi');
  static const advanced = Msg('Advanced', 'Avancé');
  static const keep = Msg('Keep this model', 'Garder ce modèle');
  static const forgetModel = Msg('Forget this model', 'Oublier ce modèle');
  static const badAddress = Msg(
    'Use https, or http at a private address on your network.',
    'Utilisez https, ou http à une adresse privée de votre réseau.',
  );
  static const nothingFound = Msg('Nothing answered there.', 'Rien n’a répondu à cette adresse.');
}
