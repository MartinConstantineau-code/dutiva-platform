part of '../../ops.dart';

/// Helm, Ops's assistant (ADR-0023, decision 5), and where he thinks
/// (ADR-0018). His name is the same in both languages. He drafts and
/// proposes; a person confirms; nothing he does transmits.
abstract final class OpsHelm {
  static const name = Msg('Helm', 'Helm');
  static const intro = Msg(
    // [FR self-authored]
    'Helm reads your organization’s records with you, drafts, and proposes. A draft waits for you; anything that changes a record runs only when you confirm it. He never sends, files or signs anything.',
    'Helm consulte avec vous les dossiers de votre organisation, rédige et propose. Une ébauche vous attend; ce qui modifie un dossier ne se fait que lorsque vous le confirmez. Il n’envoie, ne dépose et ne signe jamais rien.',
  );
  static const ask = Msg('Ask Helm', 'Demander à Helm'); // [FR self-authored]
  static const askHint = Msg(
    'Ask about a task, a deal, a filing, what to do next…',
    'Posez une question sur une tâche, une transaction, une déclaration, la suite…',
  ); // [FR self-authored]
  static const send = Msg('Send', 'Envoyer'); // [FR self-authored]
  static const thinking = Msg('Helm is thinking…', 'Helm réfléchit…'); // [FR self-authored]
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
  static const more = Msg('More', 'Plus'); // [FR self-authored]
  static const rename = Msg('Rename', 'Renommer'); // [FR self-authored]
  static const renameLabel = Msg('Its name', 'Son nom'); // [FR self-authored]
  static const save = Msg('Save', 'Enregistrer'); // [FR self-authored]
  static const clear = Msg('Clear the messages', 'Effacer les messages'); // [FR self-authored]
  static const clearAsk = Msg(
    'Clear this conversation’s messages?',
    'Effacer les messages de cette conversation?',
  ); // [FR self-authored]
  static const delete = Msg(
    'Delete the conversation',
    'Supprimer la conversation',
  ); // [FR self-authored]
  static const deleteAsk = Msg(
    'Delete this conversation and its messages?',
    'Supprimer cette conversation et ses messages?',
  ); // [FR self-authored]
  static const cannotUndo = Msg(
    'This can’t be undone.',
    'Cela ne peut pas être annulé.',
  ); // [FR self-authored]
  static const sources = Msg('From your records', 'Tiré de vos dossiers'); // [FR self-authored]
  static const looked = Msg(
    'Looked through {n} records',
    'A parcouru {n} dossiers',
  ); // [FR self-authored]
  static const again = Msg('Ask again', 'Redemander'); // [FR self-authored]
  static const helpful = Msg('Helpful', 'Utile'); // [FR self-authored]
  static const notHelpful = Msg('Not helpful', 'Pas utile'); // [FR self-authored]

  // What a turn did with each action.
  static const drafted = Msg(
    'Helm drafted this; it waits for you',
    'Helm l’a rédigé; cela vous attend',
  ); // [FR self-authored]
  static const undo = Msg('Undo', 'Annuler'); // [FR self-authored]
  static const undone = Msg('Undone', 'Annulé'); // [FR self-authored]
  static const proposes = Msg('Helm proposes', 'Helm propose'); // [FR self-authored]
  static const confirm = Msg('Confirm', 'Confirmer'); // [FR self-authored]
  static const dismiss = Msg('Dismiss', 'Écarter'); // [FR self-authored]
  static const confirmAsk = Msg('Do this now?', 'Le faire maintenant?'); // [FR self-authored]
  static const confirmBody = Msg(
    'It’s done in your name, within your role, and logged in the audit trail.',
    'Cela se fait en votre nom, selon votre rôle, et c’est consigné dans le journal d’audit.',
  ); // [FR self-authored]
  static const executed = Msg('Done', 'Fait'); // [FR self-authored]
  static const dismissed = Msg('Dismissed', 'Écarté'); // [FR self-authored]
  static const failed = Msg(
    'It didn’t go through: {why}',
    'Cela n’a pas abouti : {why}',
  ); // [FR self-authored]
  static const refused = Msg(
    'Helm couldn’t do this: {why}',
    'Helm n’a pas pu le faire : {why}',
  ); // [FR self-authored]
  static const refusals = {
    'unknown_tool': Msg(
      'it isn’t something Helm can do.',
      'ce n’est pas une chose que Helm peut faire.',
    ), // [FR self-authored]
    'not_in_tier': Msg(
      'your role doesn’t allow it.',
      'votre rôle ne le permet pas.',
    ), // [FR self-authored]
    'bad_params': Msg(
      'what he asked for wasn’t complete.',
      'sa demande était incomplète.',
    ), // [FR self-authored]
    'not_an_action': Msg(
      'it only looks things up, so there’s nothing to do.',
      'cela ne fait que consulter, il n’y a donc rien à faire.',
    ), // [FR self-authored]
  };
  static const otherReason = Msg(
    'the server refused it.',
    'le serveur l’a refusé.',
  ); // [FR self-authored]

  // Memories.
  static const reviewMemories = Msg(
    'What should Helm remember?',
    'Que devrait retenir Helm?',
  ); // [FR self-authored]
  static const memoriesIntro = Msg(
    'Helm suggests; a memory is used only after you keep it.',
    'Helm propose; un souvenir ne sert qu’une fois que vous le gardez.',
  ); // [FR self-authored]
  static const noMemories = Msg(
    'Nothing to remember from this conversation.',
    'Rien à retenir de cette conversation.',
  ); // [FR self-authored]
  static const keepMemory = Msg('Keep', 'Garder'); // [FR self-authored]
  static const forgetMemory = Msg('Forget', 'Oublier'); // [FR self-authored]
  static const memoryKept = Msg('Kept.', 'Gardé.'); // [FR self-authored]

  static const crisisTitle = Msg(
    'You’re not alone',
    'Quelqu’un peut vous aider',
  ); // [FR self-authored]
  static const call988 = Msg(
    'Call or text 9‑8‑8',
    'Appeler ou texter le 9‑8‑8',
  ); // [FR self-authored]
  static const call911 = Msg('Call 911', 'Appeler le 911'); // [FR self-authored]

  // What goes wrong, in words.
  static const errGeneric = Msg(
    'Helm couldn’t answer. Try again in a moment.',
    'Helm n’a pas pu répondre. Réessayez dans un moment.',
  ); // [FR self-authored]
  static const errOffline = Msg(
    'You’re offline. Helm on Dutiva needs a connection; a model on this device doesn’t.',
    'Vous êtes hors ligne. Helm sur Dutiva exige une connexion; un modèle sur cet appareil, non.',
  ); // [FR self-authored]
  static const errLimit = Msg(
    'You’ve reached today’s limit with Helm. It resets tomorrow.',
    'Vous avez atteint la limite d’aujourd’hui avec Helm. Elle se réinitialise demain.',
  ); // [FR self-authored]
  static const errTooLong = Msg(
    'That message is too long; keep it under 4,000 characters.',
    'Ce message est trop long; gardez-le sous 4 000 caractères.',
  ); // [FR self-authored]
  static const errNoDeviceModel = Msg(
    'This device has no model ready. Choose one under Where Helm thinks.',
    'Cet appareil n’a aucun modèle prêt. Choisissez-en un sous Où Helm réfléchit.',
  ); // [FR self-authored]
  static const errOwn = Msg(
    'Your own model didn’t answer. Check its address and key.',
    'Votre propre modèle n’a pas répondu. Vérifiez son adresse et sa clé.',
  ); // [FR self-authored]
  static const errNotReady = Msg(
    'Helm on Dutiva isn’t set up for this organization yet. A model on this device or your own still works.',
    'Helm sur Dutiva n’est pas encore configuré pour cette organisation. Un modèle sur cet appareil ou le vôtre fonctionne quand même.',
  ); // [FR self-authored]
  static const errUndo = Msg(
    'That can no longer be undone: it has changed since.',
    'Cela ne peut plus être annulé : cela a changé depuis.',
  ); // [FR self-authored]
  static const errNoImage = Msg(
    'Helm on Dutiva can’t read images yet. Send the text instead.',
    'Helm sur Dutiva ne peut pas encore lire les images. Envoyez plutôt le texte.',
  ); // [FR self-authored]
  static const errPending = Msg(
    'It was already settled.',
    'C’était déjà réglé.',
  ); // [FR self-authored]
  static const errTier = Msg(
    'Your role doesn’t allow that.',
    'Votre rôle ne le permet pas.',
  ); // [FR self-authored]

  // Where Helm thinks (ADR-0018, decision 8).
  static const thinksTitle = Msg('Where Helm thinks', 'Où Helm réfléchit'); // [FR self-authored]
  static const thinksIntro = Msg(
    'This choice is for this device only.',
    'Ce choix vaut pour cet appareil seulement.',
  ); // [FR self-authored]
  static const brainDutiva = Msg('Dutiva', 'Dutiva');
  static const brainDutivaNote = Msg(
    'Dutiva’s server answers, grounded in the records your role can see. His drafts wait for you, with an undo; anything that changes a record waits for your confirmation.',
    'Le serveur de Dutiva répond, en s’appuyant sur les dossiers que votre rôle peut voir. Ses ébauches vous attendent, avec une annulation possible; ce qui modifie un dossier attend votre confirmation.',
  ); // [FR self-authored]
  static const brainDevice = Msg('This device', 'Cet appareil'); // [FR self-authored]
  static const brainDeviceNote = Msg(
    'A model on this device answers, offline. It sees only the conversation, never your records. The conversation stays on this device.',
    'Un modèle sur cet appareil répond, hors ligne. Il ne voit que la conversation, jamais vos dossiers. La conversation reste sur cet appareil.',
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
    'Whatever you choose, a crisis message never goes to a model. It gets a set reply with 9‑8‑8, and 911 when someone else is in danger.',
    'Quel que soit votre choix, un message de crise ne va jamais à un modèle. Il reçoit une réponse fixe avec le 9‑8‑8, et le 911 si quelqu’un d’autre est en danger.',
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

  // What Helm is told of, by tier (the server's choice).
  static const toolsTitle = Msg(
    'What Helm may do for you',
    'Ce que Helm peut faire pour vous',
  ); // [FR self-authored]
  static const toolsIntro = Msg(
    'Your role decides which tools Helm can use.',
    'Votre rôle décide des outils que Helm peut utiliser.',
  ); // [FR self-authored]
  static const toolsOffline = Msg(
    'Shown when you’re online.',
    'Affiché lorsque vous êtes en ligne.',
  ); // [FR self-authored]
  static const tiers = {
    'viewer': Msg('As a viewer: he reads.', 'En tant que lecteur : il lit.'), // [FR self-authored]
    'member': Msg(
      'As a member of the team: he reads, drafts and proposes in the areas your role can edit.',
      'En tant que membre de l’équipe : il lit, rédige et propose dans les sections que votre rôle peut modifier.',
    ), // [FR self-authored]
    'governing': Msg(
      'As an owner or administrator: he reads, drafts and proposes everywhere.',
      'En tant que propriétaire ou administrateur : il lit, rédige et propose partout.',
    ), // [FR self-authored]
    'consultant': Msg(
      'As a consultant: he reads and drafts in the modules granted to you, and proposes nothing.',
      'En tant que consultant : il lit et rédige dans les modules qui vous sont accordés, et ne propose rien.',
    ), // [FR self-authored]
  };
  static const risks = {
    'read': Msg('Reads', 'Lecture'), // [FR self-authored]
    'draft': Msg('Drafts', 'Ébauches'), // [FR self-authored]
    'commit': Msg(
      'Proposes, for you to confirm',
      'Propositions, à confirmer',
    ), // [FR self-authored]
  };
}

/// Helm's proposals waiting on Home, and his help in the forms.
abstract final class OpsHelmHelp {
  static const inboxTitle = Msg(
    'Waiting for your confirmation',
    'En attente de votre confirmation',
  ); // [FR self-authored]
  static const inboxIntro = Msg(
    'Helm proposes; nothing here runs until you confirm it.',
    'Helm propose; rien ici ne se fait tant que vous ne le confirmez pas.',
  ); // [FR self-authored]
  static const forOrganization = Msg(
    'For the organization',
    'Pour l’organisation',
  ); // [FR self-authored]
  static const fromSweep = Msg(
    'From the scheduled pass',
    'Du passage planifié',
  ); // [FR self-authored]

  static const draftComms = Msg('Draft with Helm', 'Rédiger avec Helm'); // [FR self-authored]
  static const purpose = Msg('What’s it for?', 'À quoi sert-il?'); // [FR self-authored]
  static const draftDocument = Msg(
    'Draft a document with Helm',
    'Rédiger un document avec Helm',
  ); // [FR self-authored]
  static const docTitle = Msg('Its title', 'Son titre'); // [FR self-authored]
  static const brief = Msg('What it should cover', 'Ce qu’il doit couvrir'); // [FR self-authored]
  static const draftPlan = Msg('Plan with Helm', 'Planifier avec Helm'); // [FR self-authored]
  static const goal = Msg('The goal', 'L’objectif'); // [FR self-authored]
  static const draftIt = Msg('Draft it', 'Rédiger'); // [FR self-authored]
  static const drafting = Msg('Helm is drafting…', 'Helm rédige…'); // [FR self-authored]
  static const drafted = Msg(
    'Helm drafted it. Read it and change what you like; it waits for you.',
    'Helm l’a rédigé. Relisez-le et modifiez ce que vous voulez; cela vous attend.',
  ); // [FR self-authored]
  static const failed = Msg(
    'Helm couldn’t help with that just now. Try again in a moment.',
    'Helm n’a pas pu aider pour l’instant. Réessayez dans un moment.',
  ); // [FR self-authored]
  static const summarize = Msg('Summarize with Helm', 'Résumer avec Helm'); // [FR self-authored]
  static const summaryNote = Msg(
    'The numbers come from your records (what your role can see); Helm only writes the sentences.',
    'Les chiffres viennent de vos dossiers (ce que votre rôle peut voir); Helm ne fait qu’écrire les phrases.',
  ); // [FR self-authored]
  static const summaryLines = Msg(
    'Written from the numbers, without a model.',
    'Rédigé à partir des chiffres, sans modèle.',
  ); // [FR self-authored]

  static const attach = Msg('Attach a file', 'Joindre un fichier'); // [FR self-authored]
  static const removeFile = Msg('Remove {name}', 'Retirer {name}'); // [FR self-authored]
  static const attachHint = Msg(
    'Images and text files (.txt, .md, .csv), up to four.',
    'Images et fichiers texte (.txt, .md, .csv), jusqu’à quatre.',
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
    'Helm reads images and text files only.',
    'Helm ne lit que les images et les fichiers texte.',
  ); // [FR self-authored]
  static const attachImageDutiva = Msg(
    'Only Helm on Dutiva reads images. A model on this device or your own reads text files.',
    'Seul Helm sur Dutiva lit les images. Un modèle sur cet appareil ou le vôtre lit les fichiers texte.',
  ); // [FR self-authored]
}

/// Leaving for good: closing the organization, deleting one's account.
abstract final class OpsLeaving {
  static const closeTitle = Msg(
    'Close the organization',
    'Fermer l’organisation',
  ); // [FR self-authored]
  static const closeBody = Msg(
    // [FR self-authored]
    'It closes to every member at once, and 30 days later its records and files are deleted for good. Until then, an owner can cancel the closing. Export what you need first.',
    'Elle se ferme à tous les membres dès maintenant, et 30 jours plus tard ses dossiers et ses fichiers sont supprimés définitivement. D’ici là, une personne propriétaire peut annuler la fermeture. Exportez d’abord ce dont vous avez besoin.',
  );
  static const typeName = Msg(
    'Type {name} to confirm',
    'Tapez {name} pour confirmer',
  ); // [FR self-authored]
  static const closeAction = Msg('Close it', 'La fermer'); // [FR self-authored]
  static const closeOwners = Msg(
    'Only an owner can close the organization.',
    'Seul un propriétaire peut fermer l’organisation.',
  ); // [FR self-authored]
  static const closingTitle = Msg(
    '{name} is closing',
    '{name} est en cours de fermeture',
  ); // [FR self-authored]
  static const closingBody = Msg(
    'It’s closed to every member. Its records and files are deleted for good on {day}.',
    'Elle est fermée à tous les membres. Ses dossiers et ses fichiers seront supprimés définitivement le {day}.',
  ); // [FR self-authored]
  static const closingOwner = Msg(
    'As an owner, you can cancel the closing until then.',
    'En tant que propriétaire, vous pouvez annuler la fermeture d’ici là.',
  ); // [FR self-authored]
  static const closingOther = Msg(
    'An owner can still cancel the closing until then.',
    'Une personne propriétaire peut encore annuler la fermeture d’ici là.',
  ); // [FR self-authored]
  static const keepIt = Msg('Cancel the closing', 'Annuler la fermeture'); // [FR self-authored]
  static const closingOrg = Msg('Closing', 'En fermeture'); // [FR self-authored]

  static const deleteTitle = Msg('Delete my account', 'Supprimer mon compte'); // [FR self-authored]
  static const deleteBody = Msg(
    // [FR self-authored]
    'Your Helm conversations and memories, your place in each organization and your account are deleted, and this device forgets everything. The organizations keep their records. An organization left with no one closes. This can’t be undone.',
    'Vos conversations et souvenirs avec Helm, votre place dans chaque organisation et votre compte disparaissent, et cet appareil oublie tout. Les organisations gardent leurs dossiers. Une organisation qui reste sans personne se ferme. Cela ne peut pas être annulé.',
  );
  static const deleteAsk = Msg(
    'Delete your account?',
    'Supprimer votre compte?',
  ); // [FR self-authored]
  static const deleteAction = Msg('Delete it', 'Le supprimer'); // [FR self-authored]
  static const lastOwner = Msg(
    // [FR self-authored]
    'You’re the only owner of an organization that has other members. Make one of them an owner, or close the organization, first.',
    'Vous êtes la seule personne propriétaire d’une organisation qui a d’autres membres. Nommez d’abord un autre membre propriétaire, ou fermez l’organisation.',
  );
  static const lastOwnerOf = Msg(
    'Organizations to hand on first: {names}',
    'Organisations à confier d’abord : {names}',
  ); // [FR self-authored]
}
