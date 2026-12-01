part of '../../hr.dart';

/// Hart's conversations and "Where Hart thinks" (ADR-0021; Hart was
/// the Advisor until 2026-11-30).
/// All [FR self-authored]; the same hedges in both languages.
abstract final class HrAdvisor {
  static const newConversation = Msg('New conversation', 'Nouvelle conversation');
  static const conversations = Msg('Conversations', 'Conversations');
  static const pickConversation = Msg(
    // [FR self-authored]
    'Pick a conversation, or start a new one.',
    'Choisissez une conversation ou commencez-en une nouvelle.',
  );
  static const noConversations = Msg(
    'No conversations yet. Ask anything about HR at work in Canada.',
    'Aucune conversation pour l’instant. Posez toute question sur les RH au travail au Canada.',
  );
  static const ask = Msg('Ask Hart', 'Demandez à Hart');
  static const askHint = Msg(
    'Say the province, or federal, for any figure.',
    'Précisez la province, ou le fédéral, pour tout chiffre.',
  );
  static const send = Msg('Send', 'Envoyer');
  static const thinking = Msg('Hart is thinking…', 'Hart réfléchit…');
  static const you = Msg('You', 'Vous');
  static const onDevice = Msg('On this device', 'Sur cet appareil');
  static const legalBasis = Msg('Legal basis', 'Fondement juridique');
  static const jurisdiction = Msg('Jurisdiction', 'Juridiction');
  static const review = Msg(
    'Have qualified employment counsel review this before acting.',
    'Faites réviser ceci par un conseiller juridique qualifié en droit du travail avant d’agir.',
  );
  static const estimates = Msg('Statutory estimates', 'Estimations prévues par la loi');
  static const forget = Msg('Delete this conversation', 'Supprimer cette conversation');

  // A conversation in the list and at its top (the Advisor audit,
  // 2026-11-30).
  static const rename = Msg('Rename', 'Renommer');
  static const delete = Msg('Delete', 'Supprimer');
  static const more = Msg('More for {title}', 'Plus pour {title}');
  static const close = Msg('Close the conversation', 'Fermer la conversation');
  static const renameTitle = Msg('Rename the conversation', 'Renommer la conversation');
  static const renameHint = Msg(
    'Kept on this device. Leave it empty to go back to its first words.',
    'Gardé sur cet appareil. Laissez vide pour revenir à ses premiers mots.',
  );
  static const deleteAsk = Msg('Delete “{title}”?', 'Supprimer « {title} » ?');
  static const deleteBody = Msg(
    'The conversation and its replies are gone for good, here and on Dutiva.',
    'La conversation et ses réponses disparaissent pour de bon, ici et sur Dutiva.',
  );
  static const deleteLocalBody = Msg(
    'The conversation and its replies are gone for good from this device.',
    'La conversation et ses réponses disparaissent pour de bon de cet appareil.',
  );
  static const findConversation = Msg('Find a conversation', 'Trouver une conversation');
  static const noneFound = Msg('No conversation matches.', 'Aucune conversation ne correspond.');
  static const titleTooLong = Msg(
    'Keep the name to 80 characters.',
    'Gardez le nom sous 80 caractères.',
  );
  static const today = Msg('Today', 'Aujourd’hui');

  // An empty conversation: what Hart can help with, and the hint that used
  // to sit under the box.
  static const emptyIntro = Msg(
    'Ask about HR at work in Canada, in plain words. Say the province, or federal, for any figure.',
    'Posez vos questions sur les RH au travail au Canada, en mots simples. Précisez la province, ou le fédéral, pour tout chiffre.',
  );
  static const starterNotice = Msg(
    'How much notice does an employee get after {years} years in {place}?',
    'Quel préavis reçoit un employé après {years} ans en {place}?',
  );
  static const starterPolicies = Msg(
    'Which policies does an employer with {n} people need in {place}?',
    'De quelles politiques un employeur de {n} personnes a-t-il besoin en {place}?',
  );
  static const starterFirstHire = Msg(
    'What do I need ready before a first hire in {place}?',
    'Que dois-je préparer avant une première embauche en {place}?',
  );
  static const starterOverdue = Msg(
    'Help me plan this overdue task: {task}',
    'Aidez-moi à planifier cette tâche en retard : {task}',
  );
  static const starterAccommodation = Msg(
    'How do I handle a request for accommodation, step by step?',
    'Comment traiter une demande de mesure d’adaptation, étape par étape?',
  );
  static const somewhere = Msg('my province', 'ma province');

  // The crisis card: the same fixed resource every Dutiva app shows.
  static const crisisTitle = Msg('Help is here, right now', 'De l’aide, dès maintenant');
  static const call911 = Msg('Call 911', 'Appeler le 911');

  // Failures, by the core's codes.
  static const errOffline = Msg(
    'Hart on Dutiva needs a connection. Your words are still here.',
    'Hart sur Dutiva a besoin d’une connexion. Vos mots sont toujours là.',
  );
  static const errLimit = Msg(
    'You have reached Hart’s limit for now. Try again later.',
    'Vous avez atteint la limite de Hart pour le moment. Réessayez plus tard.',
  );
  static const errTooLong = Msg(
    'That is too long for one message (4,000 characters at most).',
    'C’est trop long pour un message (4 000 caractères au plus).',
  );
  static const errNoDeviceModel = Msg(
    'No model is ready on this device. Set one up in Where Hart thinks.',
    'Aucun modèle n’est prêt sur cet appareil. Configurez-en un dans Où Hart réfléchit.',
  );
  static const errOwn = Msg(
    'Your own model did not answer. Check its address and key.',
    'Votre propre modèle n’a pas répondu. Vérifiez son adresse et sa clé.',
  );
  static const errGeneric = Msg(
    'Hart could not answer this time. Try again.',
    'Hart n’a pas pu répondre cette fois. Réessayez.',
  );

  // Where Hart thinks (ADR-0018, decision 8).
  static const thinksTitle = Msg('Where Hart thinks', 'Où Hart réfléchit');
  static const thinksIntro = Msg(
    'This choice is for this device only.',
    'Ce choix vaut pour cet appareil seulement.',
  );
  static const brainDutiva = Msg('Dutiva', 'Dutiva');
  static const brainDutivaNote = Msg(
    'Dutiva’s server answers, grounded on HR guidance and what your organization keeps for Hart.',
    'Le serveur de Dutiva répond, en s’appuyant sur des conseils RH et sur ce que votre organisation garde pour Hart.',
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
  static const getBuiltIn = Msg(
    'Turn on the built-in model ({name})',
    'Activer le modèle intégré ({name})',
  );
  static const dutivaOff = Msg(
    'Off for now: Dutiva’s cloud AI is not answering yet.',
    'Désactivé pour l’instant : l’IA infonuagique de Dutiva ne répond pas encore.',
  );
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

  // Files attached to a message, ported from the web's `advisorCore.ts`
  // (its French marked self-authored there too).
  static const attach = Msg('Attach a file', 'Joindre un fichier'); // [FR self-authored]
  static const attachRemove = Msg('Remove {name}', 'Retirer {name}'); // [FR self-authored]
  static const attachTruncated = Msg('truncated', 'tronqué'); // [FR self-authored]
  static const attachUnsupported = Msg(
    // [FR self-authored]
    'That file type isn’t supported. Try an image, PDF, DOCX, XLSX, or text file.',
    'Ce type de fichier n’est pas pris en charge. Essayez une image, un PDF, DOCX, XLSX ou un fichier texte.',
  );
  static const attachTooLarge = Msg(
    // [FR self-authored]
    'That file is too large to attach.',
    'Ce fichier est trop volumineux pour être joint.',
  );
  static const attachEmpty = Msg(
    'That file looks empty.',
    'Ce fichier semble vide.',
  ); // [FR self-authored]
  static const attachTooMany = Msg(
    // [FR self-authored]
    'You can attach up to 4 files per message.',
    'Vous pouvez joindre jusqu’à 4 fichiers par message.',
  );
  static const attachRead = Msg(
    // [FR self-authored]
    'That file couldn’t be read. Try another format.',
    'Ce fichier n’a pas pu être lu. Essayez un autre format.',
  );
  static const attachModality = Msg(
    // [FR self-authored]
    'The model on this route can’t read images. Remove the image or ask an admin for a vision-capable model.',
    'Le modèle de cette route ne peut pas lire les images. Retirez l’image ou demandez à un administrateur un modèle capable de vision.',
  );
  static const attachTooMuchText = Msg(
    // [FR self-authored]
    'This message’s documents already hold all the text it can carry.',
    'Les documents de ce message contiennent déjà tout le texte qu’il peut porter.',
  );
  static const attachImageDutiva = Msg(
    // [FR self-authored]
    'Images go to Hart on Dutiva only. Remove the image, or choose Dutiva in Where Hart thinks.',
    'Les images ne vont qu’à Hart sur Dutiva. Retirez l’image, ou choisissez Dutiva dans Où Hart réfléchit.',
  );
  static const attachRefused = Msg(
    // [FR self-authored]
    'These files couldn’t be sent. Remove them and try again.',
    'Ces fichiers n’ont pas pu être envoyés. Retirez-les et réessayez.',
  );
}
