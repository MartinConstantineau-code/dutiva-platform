part of '../../careers.dart';

/// The app, its shell, signing in and settings.
abstract final class CareersCommon {
  // The product's name: Carrières in French, as the web board says it.
  static const appName = Msg('Dutiva Careers', 'Dutiva Carrières');

  // The header and the welcome, as Wellness opens its places (ADR-0026).
  static const tagline = Msg(
    // [FR self-authored]
    'Jobs across Canada',
    'Emplois au Canada',
  );
  static const switchTheme = Msg('Light or dark', 'Clair ou sombre'); // [FR self-authored]
  // The welcome by the hour, Wellness's words (morning 5-12, afternoon
  // 12-17, evening 17-22, night otherwise).
  static const morning = Msg('Good morning', 'Bonjour');
  static const afternoon = Msg('Good afternoon', 'Bon après-midi');
  static const evening = Msg('Good evening', 'Bonsoir');
  static const night = Msg('A quiet hour', 'Une heure tranquille');
  // The banner's second run, in gold italic after the welcome.
  static const heroAccent = Msg(
    // [FR self-authored]
    'Find work that fits.',
    'Trouvez le travail qui vous va.',
  );
  static const welcomeLine = Msg(
    // [FR self-authored]
    'Here is what’s open today. Apply when you’re ready; your profile goes with every application.',
    'Voici ce qui est ouvert aujourd’hui. Postulez quand vous voulez; votre profil accompagne chaque candidature.',
  );
  static const claireCorner = Msg(
    // [FR self-authored]
    'Not sure where to start? Claire can help you read a posting or get ready for an interview.',
    'Vous ne savez pas par où commencer? Claire peut vous aider à lire une offre ou à vous préparer à une entrevue.',
  );
  static const askClaire = Msg('Talk to Claire', 'Parler à Claire'); // [FR self-authored]
  static const caughtUp = Msg(
    'That’s everything for now',
    'C’est tout pour l’instant',
  ); // [FR self-authored]
  static const caughtUpBody = Msg(
    // [FR self-authored]
    'New roles are posted regularly. Come back when you like.',
    'De nouveaux postes sont publiés régulièrement. Revenez quand vous voulez.',
  );
  static const disclaimer = Msg(
    // [FR self-authored]
    'Dutiva Careers is software. Employers make every hiring decision; nothing here promises one.',
    'Dutiva Carrières est un logiciel. Les employeurs prennent chaque décision d’embauche, et rien ici n’en promet une.',
  );

  // The destinations.
  static const jobs = Msg('Browse jobs', 'Parcourir les emplois');
  static const applications = Msg('Applications', 'Candidatures');
  static const claire = Msg('Claire', 'Claire');
  static const profile = Msg('Profile', 'Profil');
  static const settings = Msg('Settings', 'Paramètres');
  static const aiTools = Msg('AI tools', 'Outils IA');

  // Signing in.
  static const signInTitle = Msg('Candidate account', 'Compte candidat');
  static const signInIntro = Msg(
    'We’ll email you a 6-digit sign-in code — no password needed.',
    'Nous vous envoyons un code de connexion à 6 chiffres — aucun mot de passe requis.',
  );
  static const email = Msg('Email', 'Courriel');
  // A code, not a link: Wellness's words for the same button.
  static const sendCode = Msg('Send code', 'Envoyer le code');
  static const sending = Msg('Sending…', 'Envoi…'); // [FR self-authored]
  static const verifying = Msg('Checking…', 'Vérification…'); // [FR self-authored]
  // The bar above the sign-in card, as Wellness draws it.
  static const backToBoard = Msg(
    // [FR self-authored]
    'Back to the job board',
    'Retour aux offres d’emploi',
  );
  static const languageSwitch = Msg('Français', 'English');
  static const languageSwitchLabel = Msg(
    // [FR self-authored]
    'Lire en français',
    'Read in English',
  );
  static const codeTitle = Msg('Check your inbox', 'Vérifiez votre boîte de réception');
  static const codeIntro = Msg(
    'We sent a 6-digit code to {email}. Enter it below to sign in.',
    'Nous avons envoyé un code à 6 chiffres à {email}. Saisissez-le ci-dessous pour vous connecter.',
  );
  static const code = Msg('6-digit code', 'Code à 6 chiffres');
  static const verify = Msg('Verify code', 'Vérifier le code');
  static const otherEmail = Msg('Use a different email', 'Utiliser un autre courriel');
  static const resendCode = Msg('Send a new code', 'Envoyer un nouveau code'); // [FR self-authored]
  static const badEmail = Msg(
    // [FR self-authored]
    'Enter a valid email.',
    'Entrez un courriel valide.',
  );
  static const linkExpired = Msg(
    // [FR self-authored]
    'That sign-in link was already used or ran out. Ask for a new code.',
    'Ce lien de connexion a déjà été utilisé ou a expiré. Demandez un nouveau code.',
  );
  static const badLink = Msg(
    // [FR self-authored]
    'That sign-in link could not be used. Ask for a new code.',
    'Ce lien de connexion n’a pas pu être utilisé. Demandez un nouveau code.',
  );
  static const badCode = Msg(
    // [FR self-authored]
    'That code didn’t work. Check it, or ask for a new one.',
    'Ce code n’a pas fonctionné. Vérifiez-le ou demandez-en un nouveau.',
  );
  static const tooMany = Msg(
    // [FR self-authored]
    'Too many tries. Wait a minute, then try again.',
    'Trop d’essais. Attendez une minute, puis réessayez.',
  );
  static const signOut = Msg('Sign out', 'Se déconnecter');

  // The app's states.
  static const notConfigured = Msg(
    // [FR self-authored]
    'This build has no server set, so it can’t open.',
    'Cette version n’a pas de serveur configuré : elle ne peut pas s’ouvrir.',
  );
  static const storeError = Msg(
    // [FR self-authored]
    'This device’s copy couldn’t be opened. Sign in again to bring it back from your account.',
    'La copie sur cet appareil n’a pas pu être ouverte. Reconnectez-vous pour la récupérer de votre compte.',
  );
  static const openElsewhere = Msg(
    // [FR self-authored]
    'Dutiva Careers is open in another window or tab. Close it there and it opens here.',
    'Dutiva Carrières est ouverte dans une autre fenêtre ou un autre onglet. Fermez-la là-bas et elle s’ouvrira ici.',
  );
  static const useHere = Msg('Use it here', 'L’utiliser ici'); // [FR self-authored]
  static const offline = Msg(
    // [FR self-authored]
    'You’re offline. What’s on this device still opens; changes go when you’re back.',
    'Vous êtes hors ligne. Ce qui est sur cet appareil s’ouvre encore; les changements partiront à votre retour.',
  );
  static const syncFailed = Msg(
    // [FR self-authored]
    'Couldn’t reach Dutiva. Showing what’s on this device.',
    'Impossible de joindre Dutiva. Affichage de ce qui est sur cet appareil.',
  );
  static const failed = Msg(
    'Something went wrong. Please try again.',
    'Une erreur s’est produite. Veuillez réessayer.',
  );
  static const pending = Msg(
    // [FR self-authored]
    'Saved here; it goes to Dutiva when you’re online.',
    'Enregistré ici; envoyé à Dutiva dès que vous serez en ligne.',
  );
  static const refused = Msg(
    // [FR self-authored]
    'Dutiva didn’t accept this change. Check it and try again.',
    'Dutiva n’a pas accepté ce changement. Vérifiez-le et réessayez.',
  );
  static const conflict = Msg(
    // [FR self-authored]
    'Dutiva has a newer version of this item.',
    'Dutiva a une version plus récente de cet élément.',
  );
  static const useServerVersion = Msg(
    // [FR self-authored]
    'Use Dutiva’s version',
    'Utiliser la version de Dutiva',
  );
  static const keepDeviceVersion = Msg(
    // [FR self-authored]
    'Keep this device’s version',
    'Garder la version de cet appareil',
  );
  static const useServerVersionBody = Msg(
    // [FR self-authored]
    'The version already accepted by Dutiva replaces the conflicting change on this device, or removes it if Dutiva no longer has that item.',
    'La version déjà acceptée par Dutiva remplace le changement en conflit sur cet appareil, ou le supprime si Dutiva n’a plus cet élément.',
  );
  static const keepDeviceVersionBody = Msg(
    // [FR self-authored]
    'Dutiva is asked to accept this device’s version over the newer version it has.',
    'Dutiva est invité à accepter la version de cet appareil plutôt que la version plus récente qu’il détient.',
  );
  static const cancel = Msg('Cancel', 'Annuler'); // [FR self-authored]
  static const save = Msg('Save', 'Enregistrer'); // [FR self-authored]
  static const saved = Msg('Saved.', 'Enregistré.'); // [FR self-authored]

  // Settings.
  static const preferences = Msg('Preferences', 'Préférences');
  static const language = Msg('Language', 'Langue');
  static const systemLanguage = Msg('Device', 'Appareil'); // [FR self-authored]
  static const theme = Msg('Theme', 'Thème');
  static const themeSystem = Msg('Device', 'Appareil'); // [FR self-authored]
  static const themeLight = Msg('Light', 'Clair');
  static const themeDark = Msg('Dark', 'Sombre');
  static const access = Msg('Sensory and access', 'Sens et accessibilité'); // [FR self-authored]
  static const lowStimulationHint = Msg(
    // [FR self-authored]
    'Fewer colours and no motion or splashes.',
    'Moins de couleurs, sans mouvement ni éclaboussure.',
  );
  static const reduceMotionHint = Msg(
    // [FR self-authored]
    'Screens change without sliding.',
    'Les écrans changent sans glisser.',
  );
  static const account = Msg('Account', 'Compte');
  static const accountBody = Msg(
    'Signed in with a one-time email code.',
    'Connexion avec un code unique envoyé par courriel.',
  );
  static const yourData = Msg('Your data', 'Vos données'); // [FR self-authored]
  static const exportData = Msg(
    'Download my data',
    'Télécharger mes données',
  ); // [FR self-authored]
  static const exportBody = Msg(
    // [FR self-authored]
    'Your profile, applications, the agent’s work and Claire’s conversations, as one file to keep.',
    'Votre profil, vos candidatures, le travail de l’agent et les conversations avec Claire, en un seul fichier à conserver.',
  );
  static const exported = Msg(
    'Your file is ready.',
    'Votre fichier est prêt.',
  ); // [FR self-authored]
  static const deleteProfile = Msg(
    'Delete my profile',
    'Supprimer mon profil',
  ); // [FR self-authored]
  static const deleteProfileBody = Msg(
    // [FR self-authored]
    'Your profile and every application are deleted for good. Your account stays, and you can start a new profile.',
    'Votre profil et toutes vos candidatures sont supprimés définitivement. Votre compte reste, et vous pouvez créer un nouveau profil.',
  );
  static const deleteProfileAsk = Msg(
    // [FR self-authored]
    'Delete your profile and applications?',
    'Supprimer votre profil et vos candidatures?',
  );
  static const deleted = Msg('Deleted.', 'Supprimé.'); // [FR self-authored]
  static const deleteAccount = Msg(
    'Delete my account',
    'Supprimer mon compte',
  ); // [FR self-authored]
  static const deleteAccountAsk = Msg(
    'Delete your account?',
    'Supprimer votre compte?',
  ); // [FR self-authored]
  static const deleteAccountBody = Msg(
    // [FR self-authored]
    'Your sign-in, profile, memberships, candidate profile and uploaded support files are deleted, and this device is signed out. Support conversations are anonymized, but their text can remain as operational records. Records owned by an organization stay with that organization. This can’t be undone.',
    'Votre connexion, votre profil, vos adhésions, votre profil de candidat et les fichiers de soutien téléversés sont supprimés, et cet appareil est déconnecté. Les conversations de soutien sont anonymisées, mais leur texte peut rester comme dossier opérationnel. Les dossiers appartenant à une organisation restent à cette organisation. C’est irréversible.',
  );
  static const help = Msg('Help', 'Aide'); // [FR self-authored]
  static const helpBody = Msg(
    // [FR self-authored]
    'Questions about your account or an application? Write to support@dutiva.ca. You never need to talk to anyone to use Dutiva Careers.',
    'Des questions sur votre compte ou une candidature? Écrivez à support@dutiva.ca. Vous n’avez jamais besoin de parler à quelqu’un pour utiliser Dutiva Carrières.',
  );
}
