part of '../../careers.dart';

/// Claire, the search coach, and the four AI tools (ADR-0026, decision 8).
abstract final class CareersClaire {
  static const name = Msg('Claire', 'Claire');
  static const intro = Msg(
    // [FR self-authored]
    'Claire is software that coaches your job search: what to look for, how to present what you have done, how to prepare. She never invents experience, and never says what an employer will decide.',
    'Claire est un logiciel qui accompagne votre recherche d’emploi : quoi chercher, comment présenter ce que vous avez fait, comment vous préparer. Elle n’invente jamais d’expérience et ne dit jamais ce qu’un employeur décidera.',
  );
  static const newConversation = Msg(
    'New conversation',
    'Nouvelle conversation',
  ); // [FR self-authored]
  static const conversations = Msg('Conversations', 'Conversations'); // [FR self-authored]
  static const noConversations = Msg(
    // [FR self-authored]
    'No conversations yet.',
    'Aucune conversation pour l’instant.',
  );
  static const defaultThread = Msg(
    'Your first conversation',
    'Votre première conversation',
  ); // [FR self-authored]
  static const onDevice = Msg('On this device', 'Sur cet appareil'); // [FR self-authored]
  static const askHint = Msg('Ask Claire…', 'Demandez à Claire…'); // [FR self-authored]
  static const send = Msg('Send', 'Envoyer'); // [FR self-authored]
  static const thinking = Msg('Claire is thinking…', 'Claire réfléchit…'); // [FR self-authored]
  static const sources = Msg('From', 'D’après'); // [FR self-authored]
  static const forget = Msg(
    // [FR self-authored]
    'Forget this conversation',
    'Oublier cette conversation',
  );

  // A crisis turn.
  static const crisisTitle = Msg('Help is here', 'De l’aide est là'); // [FR self-authored]
  static const call988 = Msg(
    'Call or text 9‑8‑8',
    'Appeler ou texter le 9‑8‑8',
  ); // [FR self-authored]
  static const call911 = Msg('Call 911', 'Appeler le 911'); // [FR self-authored]

  // Where Claire thinks (ADR-0018, decision 8).
  static const thinksTitle = Msg(
    'Where Claire thinks',
    'Où Claire réfléchit',
  ); // [FR self-authored]
  static const thinksIntro = Msg(
    // [FR self-authored]
    'Choose where Claire runs on this device. You can change it any time.',
    'Choisissez où Claire fonctionne sur cet appareil. Vous pouvez le changer en tout temps.',
  );
  static const brainDutiva = Msg('Dutiva', 'Dutiva');
  static const brainDutivaNote = Msg(
    // [FR self-authored]
    'Dutiva’s servers. Claire sees your profile, résumé excerpt, applications and job-search agent to coach you.',
    'Les serveurs de Dutiva. Claire voit votre profil, un extrait de votre CV, vos candidatures et votre agent de recherche pour vous accompagner.',
  );
  static const brainDevice = Msg('This device', 'Cet appareil'); // [FR self-authored]
  static const brainDeviceNote = Msg(
    // [FR self-authored]
    'A model on this device. Nothing you say leaves it; it sees the conversation, and profile fields only if you share them. Dutiva does not check its replies.',
    'Un modèle sur cet appareil. Rien de ce que vous dites n’en sort; il voit la conversation, et les champs du profil seulement si vous les partagez. Dutiva ne vérifie pas ses réponses.',
  );
  static const brainOwn = Msg('Your own model', 'Votre propre modèle'); // [FR self-authored]
  static const brainOwnNote = Msg(
    // [FR self-authored]
    'A model you run or a provider you chose, with your own key kept on this device. It sees the conversation, and profile fields only if you share them. Dutiva does not check its replies.',
    'Un modèle que vous faites fonctionner ou un fournisseur que vous avez choisi, avec votre propre clé gardée sur cet appareil. Il voit la conversation, et les champs du profil seulement si vous les partagez. Dutiva ne vérifie pas ses réponses.',
  );
  static const safetyNote = Msg(
    // [FR self-authored]
    'Wherever Claire thinks, a message that sounds like a crisis never goes to a model: you get the 9‑8‑8 line right away.',
    'Où que Claire réfléchisse, un message qui ressemble à une crise ne va jamais à un modèle : vous recevez tout de suite la ligne 9‑8‑8.',
  );
  static const shareProfile = Msg(
    // [FR self-authored]
    'Let a model on this device or my own model read my profile',
    'Laisser un modèle sur cet appareil ou mon propre modèle lire mon profil',
  );
  static const shareProfileHint = Msg(
    // [FR self-authored]
    'Your headline, current role, years, location and summary. Off until you turn it on.',
    'Votre titre, poste actuel, années, lieu et résumé. Désactivé jusqu’à ce que vous l’activiez.',
  );
  static const deviceReady = Msg('{name} is ready.', '{name} est prêt.'); // [FR self-authored]
  static const deviceNone = Msg(
    // [FR self-authored]
    'No model can run on this device.',
    'Aucun modèle ne peut fonctionner sur cet appareil.',
  );
  static const getBuiltIn = Msg('Get {name}', 'Obtenir {name}'); // [FR self-authored]
  static const downloadGemma = Msg(
    // [FR self-authored]
    'Download {name} ({size})',
    'Télécharger {name} ({size})',
  );
  static const removeGemma = Msg('Remove {name}', 'Retirer {name}'); // [FR self-authored]
  static const advanced = Msg('Advanced', 'Avancé'); // [FR self-authored]
  static const address = Msg('Address', 'Adresse'); // [FR self-authored]
  static const key = Msg('Key (optional)', 'Clé (facultative)'); // [FR self-authored]
  static const keyKept = Msg(
    'A key is kept on this device.',
    'Une clé est gardée sur cet appareil.',
  ); // [FR self-authored]
  static const findIt = Msg('Find it for me', 'Le trouver pour moi'); // [FR self-authored]
  static const modelName = Msg('Model', 'Modèle'); // [FR self-authored]
  static const keep = Msg('Use this model', 'Utiliser ce modèle'); // [FR self-authored]
  static const forgetModel = Msg('Forget this model', 'Oublier ce modèle'); // [FR self-authored]
  static const cloudNote = Msg(
    // [FR self-authored]
    'A cloud provider: what you type goes to it, under its terms.',
    'Un fournisseur infonuagique : ce que vous écrivez lui est envoyé, selon ses conditions.',
  );
  static const nothingFound = Msg(
    // [FR self-authored]
    'Nothing answered at that address.',
    'Rien n’a répondu à cette adresse.',
  );
  static const badAddress = Msg(
    // [FR self-authored]
    'Use https, or http only on your own network.',
    'Utilisez https, ou http seulement sur votre propre réseau.',
  );

  // Trouble.
  static const errOffline = Msg(
    // [FR self-authored]
    'You’re offline. Claire on Dutiva needs a connection.',
    'Vous êtes hors ligne. Claire sur Dutiva a besoin d’une connexion.',
  );
  static const errNoDeviceModel = Msg(
    // [FR self-authored]
    'No model is ready on this device. Choose where Claire thinks.',
    'Aucun modèle n’est prêt sur cet appareil. Choisissez où Claire réfléchit.',
  );
  static const errTooLong = Msg(
    // [FR self-authored]
    'That message is too long. Shorten it a little.',
    'Ce message est trop long. Raccourcissez-le un peu.',
  );
  static const errLimit = Msg(
    // [FR self-authored]
    'You’ve reached today’s limit for Claire and the AI tools. Try again tomorrow.',
    'Vous avez atteint la limite du jour pour Claire et les outils IA. Réessayez demain.',
  );
  static const errOwn = Msg(
    // [FR self-authored]
    'Your model didn’t answer. Check its address, name and key.',
    'Votre modèle n’a pas répondu. Vérifiez son adresse, son nom et sa clé.',
  );
  static const errGeneric = Msg(
    'Something went wrong. Please try again.',
    'Une erreur s’est produite. Veuillez réessayer.',
  );

  // The four tools.
  static const toolsIntro = Msg(
    'Pick a job to work on — one of your applications, or a posting you paste in.',
    'Choisissez un emploi — l’une de vos candidatures ou une offre que vous collez.',
  );
  static const toolsHedge = Msg(
    // [FR self-authored]
    'Drafts for you to read and change. They work only from your résumé; they never add experience you didn’t write.',
    'Des ébauches à lire et à modifier. Elles partent seulement de votre CV; elles n’ajoutent jamais une expérience que vous n’avez pas écrite.',
  );
  static const pickJob = Msg('Choose a job', 'Choisir un emploi');
  static const fromApplication = Msg('From my applications', 'Depuis mes candidatures');
  static const orPaste = Msg('Or paste a job posting', 'Ou collez une offre d’emploi');
  static const jobTitle = Msg('Job title', 'Titre du poste');
  static const jobDescription = Msg(
    'Paste the job description here…',
    'Collez la description du poste ici…',
  );
  static const resumeRequired = Msg('Add your résumé first', 'Ajoutez d’abord votre CV');
  static const resumeRequiredBody = Msg(
    'The AI tools work from the résumé text in your profile. Add it there, then come back.',
    'Les outils IA partent du texte du CV dans votre profil. Ajoutez-le, puis revenez.',
  );
  static const tailor = Msg('Tailor my résumé', 'Adapter mon CV'); // [FR self-authored]
  static const letter = Msg(
    'Draft a cover letter',
    'Rédiger une lettre de motivation',
  ); // [FR self-authored]
  static const match = Msg(
    'How well do I match?',
    'Est-ce que je corresponds?',
  ); // [FR self-authored]
  static const prep = Msg(
    'Prepare for the interview',
    'Me préparer à l’entrevue',
  ); // [FR self-authored]
  static const score = Msg(
    'Match: {score} / 100',
    'Correspondance : {score} / 100',
  ); // [FR self-authored]
  static const scoreHedge = Msg(
    // [FR self-authored]
    'A working signal from Dutiva, never a hiring decision: a person decides.',
    'Un signal de travail de Dutiva, jamais une décision d’embauche : une personne décide.',
  );
  static const suggestions = Msg('What to strengthen', 'À renforcer'); // [FR self-authored]
  static const questions = Msg(
    'Questions to prepare',
    'Questions à préparer',
  ); // [FR self-authored]
  static const talkingPoints = Msg('Points to make', 'Points à faire valoir'); // [FR self-authored]
  static const useAsCover = Msg(
    // [FR self-authored]
    'Use this when I apply',
    'L’utiliser quand je postule',
  );
}
