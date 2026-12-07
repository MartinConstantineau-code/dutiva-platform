part of '../../hr.dart';

/// Ellis's conversations and "Where Ellis thinks" (ADR-0021; Ellis was
/// the Advisor, then Hart, before 2026-12-06).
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
  static const ask = Msg('Ask Ellis', 'Demandez à Ellis');
  static const askHint = Msg(
    'Name the province (or say federal) when you ask about numbers.',
    'Nommez la province (ou dites fédéral) quand vous demandez un chiffre.',
  );
  static const send = Msg('Send', 'Envoyer');
  static const thinking = Msg('Ellis is thinking…', 'Ellis réfléchit…');
  static const you = Msg('You', 'Vous');
  static const onDevice = Msg('On this device', 'Sur cet appareil');
  static const legalBasis = Msg('Legal basis', 'Fondement juridique');
  static const jurisdiction = Msg('Jurisdiction', 'Compétence');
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
    'Kept on this device. Leave it empty to use its first question as the name again.',
    'Gardé sur cet appareil. Laissez vide pour reprendre sa première question comme nom.',
  );
  static const deleteAsk = Msg('Delete “{title}”?', 'Supprimer « {title} »?');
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

  // An empty conversation: what Ellis can help with, and the hint that used
  // to sit under the box.
  static const emptyIntro = Msg(
    'Ask about HR at work in Canada, in plain words. Name the province (or say federal) when you ask about numbers.',
    'Posez vos questions sur les RH au travail au Canada, en mots simples. Nommez la province (ou dites fédéral) quand vous demandez un chiffre.',
  );
  static const starterNotice = Msg(
    'How much notice does an employee get after {years} years {where}?',
    'Quel préavis reçoit un employé après {years} ans {where}?',
  );
  static const starterPolicies = Msg(
    'Which policies does an employer with {n} people need {where}?',
    'De quelles politiques un employeur de {n} personnes a-t-il besoin {where}?',
  );
  static const starterFirstHire = Msg(
    'What do I need ready before a first hire {where}?',
    'Que dois-je préparer avant une première embauche {where}?',
  );
  static const starterOverdue = Msg(
    'Help me plan this overdue task: {task}',
    'Aidez-moi à planifier cette tâche en retard : {task}',
  );
  static const starterAccommodation = Msg(
    'How do I handle a request for accommodation, step by step?',
    'Comment traiter une demande de mesure d’adaptation, étape par étape?',
  );
  // Where the starters ask about, with the right words before the place
  // ("au Québec", "en Ontario", "sous le régime fédéral").
  static const whereUnknown = Msg('in my province', 'dans ma province');
  static const whereOntario = Msg('in Ontario', 'en Ontario');
  static const whereQuebec = Msg('in Québec', 'au Québec');
  static const whereBritishColumbia = Msg('in British Columbia', 'en Colombie-Britannique');
  static const whereAlberta = Msg('in Alberta', 'en Alberta');
  static const whereFederal = Msg('under federal rules', 'sous le régime fédéral');

  // The crisis card: the same fixed resource every Dutiva app shows.
  static const crisisTitle = Msg('Help is here, right now', 'De l’aide, dès maintenant');
  static const call911 = Msg('Call 911', 'Appeler le 911');

  // Failures, by the core's codes.
  static const errOffline = Msg(
    'Ellis on Dutiva needs a connection. Your words are still here.',
    'Ellis sur Dutiva a besoin d’une connexion. Vos mots sont toujours là.',
  );
  static const errLimit = Msg(
    'You’ve reached Ellis’s limit for now. Try again later.',
    'Vous avez atteint la limite d’Ellis pour le moment. Réessayez plus tard.',
  );
  static const errTooLong = Msg(
    'That’s too long for one message (4,000 characters at most).',
    'C’est trop long pour un message (4 000 caractères au plus).',
  );
  static const errNoDeviceModel = Msg(
    'No model is ready on this device. Set one up in Where Ellis thinks.',
    'Aucun modèle n’est prêt sur cet appareil. Configurez-en un dans Où Ellis réfléchit.',
  );
  static const errOwn = Msg(
    'Your own model didn’t answer. Check its address and key.',
    'Votre propre modèle n’a pas répondu. Vérifiez son adresse et sa clé.',
  );
  static const errGeneric = Msg(
    'Ellis couldn’t answer this time. Try again.',
    'Ellis n’a pas pu répondre cette fois. Réessayez.',
  );

  // Where Ellis thinks (ADR-0018, decision 8).
  static const thinksTitle = Msg('Where Ellis thinks', 'Où Ellis réfléchit');
  static const thinksIntro = Msg(
    'This choice is for this device only.',
    'Ce choix vaut pour cet appareil seulement.',
  );
  static const brainDutiva = Msg('Dutiva', 'Dutiva');
  static const brainDutivaNote = Msg(
    'Dutiva’s server answers, grounded in HR guidance and what your organization keeps for Ellis.',
    'Le serveur de Dutiva répond, en s’appuyant sur des conseils RH et sur ce que votre organisation garde pour Ellis.',
  );
  static const brainDevice = Msg('This device', 'Cet appareil');
  static const brainDeviceNote = Msg(
    'A model on this device answers, offline. It sees only the conversation, never your workspace. The conversation stays on this device.',
    'Un modèle sur cet appareil répond, hors ligne. Il ne voit que la conversation, jamais votre espace. La conversation reste sur cet appareil.',
  );
  static const brainOwn = Msg('Your own model', 'Votre propre modèle');
  static const brainOwnNote = Msg(
    'A model you run or pick answers it. Dutiva doesn’t check it. It sees only the conversation; the conversation stays on this device.',
    'Un modèle que vous exploitez ou choisissez répond. Dutiva ne le vérifie pas. Il ne voit que la conversation; celle-ci reste sur cet appareil.',
  );
  static const cloudNote = Msg(
    'This is a cloud provider: what you type goes to it, under its terms.',
    'Il s’agit d’un fournisseur infonuagique : ce que vous tapez lui est transmis, selon ses conditions.',
  );
  static const safetyNote = Msg(
    'Whatever you choose, a crisis message never goes to a model. It gets a set reply with 9‑8‑8.',
    'Quel que soit votre choix, un message de crise ne va jamais à un modèle. Il reçoit une réponse fixe avec le 9‑8‑8.',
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
    'Off for now: Dutiva’s cloud AI isn’t answering yet.',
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
    'This model can’t read images. Remove the image, or choose a model that can.',
    'Ce modèle ne peut pas lire les images. Retirez l’image, ou choisissez un modèle qui le peut.',
  );
  static const attachTooMuchText = Msg(
    // [FR self-authored]
    'These files already hold as much text as one message can take.',
    'Ces fichiers contiennent déjà autant de texte qu’un message peut en prendre.',
  );
  static const attachImageDutiva = Msg(
    // [FR self-authored]
    'Images go to Ellis on Dutiva only. Remove the image, or choose Dutiva in Where Ellis thinks.',
    'Les images ne vont qu’à Ellis sur Dutiva. Retirez l’image, ou choisissez Dutiva dans Où Ellis réfléchit.',
  );
  static const attachRefused = Msg(
    // [FR self-authored]
    'These files couldn’t be sent. Remove them and try again.',
    'Ces fichiers n’ont pas pu être envoyés. Retirez-les et réessayez.',
  );
}
