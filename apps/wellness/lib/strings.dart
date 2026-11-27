// The app's words. Shared ones come from Wellness's ported catalogue
// (package:dutiva_l10n/wellness.dart); the few the web never needed are
// written here, in the web's voice: calm, plain, nothing to complete.

import 'package:dutiva_l10n/dutiva_l10n.dart';

export 'package:dutiva_l10n/wellness.dart'
    show
        WellnessAccess,
        WellnessArrival,
        WellnessCommon,
        WellnessCommunity,
        WellnessExercise,
        WellnessGuide,
        WellnessKnowledge,
        WellnessLibrary,
        WellnessMemoryText,
        WellnessMind,
        WellnessMira,
        WellnessPaths,
        WellnessPause,
        WellnessToday;

/// Native-only strings. Every French line here is [FR self-authored]; it
/// needs review before release, as the web's does.
abstract final class S {
  // Sync while the app is closed [FR self-authored].
  static const backgroundSync = Msg(
    'Sync while the app is closed',
    'Synchroniser quand l’app est fermée',
  );
  static const backgroundSyncHint = Msg(
    'About once an hour, on a network. Your changes go out, and the latest comes in.',
    'Environ une fois par heure, avec une connexion. Vos changements partent, et les nouveautés arrivent.',
  );

  // Letting the member know when Mira left a suggestion, after a
  // background sync (ADR-0034) [FR self-authored]. No count, no pressure,
  // and never what it is.
  static const tellWaiting = Msg(
    'Let me know when Mira leaves a suggestion',
    'Me le dire quand Mira laisse une suggestion',
  );
  static const tellWaitingHint = Msg(
    'A quiet notification, only when the app syncs while closed and Mira has something new for you. It never shows what it is.',
    'Une notification discrète, seulement quand l’app se synchronise fermée et que Mira a du nouveau pour vous. Elle ne montre jamais ce que c’est.',
  );
  static const waitingNotice = Msg(
    'Mira left something for you, whenever you like.',
    'Mira vous a laissé quelque chose, quand vous voulez.',
  );

  // The app lock [FR self-authored].
  static const lockSwitch = Msg(
    'Lock with Face ID, fingerprint or passcode',
    'Verrouiller avec Face ID, l’empreinte ou le code',
  );
  static const lockHint = Msg(
    'Asked when the app opens and when you come back to it. Your device checks it; the app never sees it.',
    'Demandé à l’ouverture et à votre retour dans l’app. Votre appareil le vérifie; l’app ne le voit jamais.',
  );
  static const locked = Msg('Dutiva Wellness is locked', 'Dutiva Mieux-être est verrouillée');
  static const unlock = Msg('Unlock', 'Déverrouiller');
  static const unlockReason = Msg('Unlock Dutiva Wellness', 'Déverrouiller Dutiva Mieux-être');

  static const errOffline = Msg(
    'You’re offline. What you changed stays on this device and goes out when you’re back.',
    'Vous êtes hors ligne. Vos changements restent sur cet appareil et partiront à votre retour.',
  );
  static const errSignedOut = Msg(
    'Your session ended. Sign in again; nothing on this device is lost.',
    'Votre session a pris fin. Reconnectez-vous; rien n’est perdu sur cet appareil.',
  );
  static const errServer = Msg(
    'Our side didn’t answer properly. Your changes are kept; try again in a moment.',
    'Notre serveur n’a pas bien répondu. Vos changements sont gardés; réessayez dans un moment.',
  );
  static const errStore = Msg(
    'This device’s copy couldn’t be opened. Sign in again to bring it back from your account.',
    'La copie de cet appareil n’a pas pu s’ouvrir. Reconnectez-vous pour la récupérer de votre compte.',
  );
  static const errConfig = Msg(
    'This build isn’t connected to a server.',
    'Cette version n’est reliée à aucun serveur.',
  );

  /// The browser: another window has the vault open (one at a time,
  /// ADR-0008); this one opens once that one closes. [FR self-authored]
  static const errOpenElsewhere = Msg(
    'Dutiva Wellness is open in another window or tab. Close it there and it opens here.',
    'Dutiva Mieux-être est ouverte dans une autre fenêtre ou un autre onglet. Fermez-la là-bas et elle s’ouvrira ici.',
  );
  static const errMemory = Msg(
    'That can’t be saved as written: keep it under 4,000 characters.',
    'Impossible de l’enregistrer ainsi : restez sous 4 000 caractères.',
  );
  static const errMemoryGone = Msg(
    'That memory is already gone.',
    'Ce souvenir n’est déjà plus là.',
  );

  static const preview = Msg(
    'A preview: sample memories, kept on this device only. Nothing is sent.',
    'Un aperçu : des souvenirs d’exemple, sur cet appareil seulement. Rien n’est envoyé.',
  );
  static const waiting = Msg('{n} waiting for you', '{n} en attente de vous');

  /// The waiting line's worded form, when the member hides all counts
  /// (S5): something waits, without saying how much.
  static const waitingWords = Msg('Something is waiting for you', 'Quelque chose vous attend');
  static const miraSuggested = Msg('Mira suggested', 'Mira a proposé');
  static const notAnymore = Msg('Not anymore', 'Plus maintenant');
  static const miraMayRead = Msg('Mira may read this', 'Mira peut le lire');
  static const miraCantRead = Msg('Mira doesn’t read this', 'Mira ne le lit pas');
  static const forgotten = Msg('Forgotten', 'Oublié');
  static const english = Msg('English', 'English');
  static const french = Msg('Français', 'Français');
  static const account = Msg('Account', 'Compte');
  static const signedInAs = Msg('Signed in as {email}', 'Connecté·e en tant que {email}');
  static const signOutBody = Msg(
    'This device forgets what it holds for you, including changes not yet sent. Your account keeps what already went out.',
    'Cet appareil oublie ce qu’il garde pour vous, y compris les changements pas encore envoyés. Votre compte garde ce qui est déjà parti.',
  );
  static const coreVersion = Msg('Core {version}', 'Noyau {version}');

  // The four places (ADR-0007; docs/specs/wellness-four-places.md)
  // [FR self-authored].
  static const placeHome = Msg('Home', 'Accueil');

  /// Talk is shown as Listeners and Story as Journey (ADR-0010): the
  /// places keep their names in code, the member reads the new ones.
  static const placeTalk = Msg('Listeners', 'Écoutants');
  static const placeStory = Msg('Journey', 'Mon parcours');

  // Home's community stream [FR self-authored].
  // Home's header and welcome, and the five places (ADR-0010)
  // [FR self-authored].
  static const brand = Msg('Dutiva Wellness', 'Dutiva Mieux-être');
  static const tagline = Msg('Grow at your pace', 'Grandissez à votre rythme');
  static const themeSwitch = Msg('Light or dark', 'Clair ou sombre');
  static const welcomeBack = Msg('Welcome back, {name}.', 'Bon retour, {name}.');
  static const welcomeBackPlain = Msg('Welcome back.', 'Bon retour.');
  static const goGently = Msg('Go gently today.', 'Allez-y doucement aujourd’hui.');
  static const welcomeLine = Msg(
    'A social space built like a garden, not a stage — share, listen, and keep your whole story in one place.',
    'Un espace social pensé comme un jardin, pas comme une scène — partagez, écoutez et gardez toute votre histoire au même endroit.',
  );

  /// What the banner's painting shows, for a screen reader.
  static const heroArtAlt = Msg(
    'Watercolour of a winding path through soft green hills at dawn, with a young tree growing in the foreground',
    'Aquarelle d’un sentier sinueux à travers de douces collines vertes à l’aube, avec un jeune arbre au premier plan',
  );
  static const checkinTitle = Msg(
    'How is your system today?',
    'Comment va votre système aujourd’hui ?',
  );
  static const placeMira = Msg('Mira', 'Mira');
  static const placeCircles = Msg('Circles', 'Cercles');
  static const listenersSoon = Msg(
    'Trained listeners aren’t here yet. Until they are, this is where your private notes with other members live.',
    'Les écoutants formés ne sont pas encore là. D’ici là, vos notes privées avec d’autres membres se trouvent ici.',
  );

  // Journey, and reading (ADR-0010) [FR self-authored].
  static const journeyTitle = Msg(
    'Your story, held in one place',
    'Votre histoire, gardée au même endroit',
  );
  static const learnTitle = Msg('Read and understand', 'Lire et comprendre');
  static const learnLibrary = Msg(
    'Short reads and practices for today.',
    'De courtes lectures et pratiques pour aujourd’hui.',
  );
  static const learnKnowledge = Msg(
    'Topics in plain words, from named sources.',
    'Des sujets en mots simples, de sources nommées.',
  );
  static const patternsTitle = Msg(
    'Patterns, noticed with Mira',
    'Les tendances, remarquées avec Mira',
  );
  static const patternsHint = Msg(
    'Mira may suggest a pattern from what you let her read. Each one is yours to keep or refuse, and she can be wrong.',
    'Mira peut proposer une tendance à partir de ce que vous lui laissez lire. Vous gardez ou refusez chacune, et elle peut se tromper.',
  );
  static const patternsNone = Msg(
    'No patterns kept yet.',
    'Aucune tendance gardée pour l’instant.',
  );
  static const patternsTalk = Msg(
    'Talk a pattern over with Mira',
    'Parler d’une tendance avec Mira',
  );
  static const milestoneMark = Msg('Mark a milestone', 'Marquer une étape');

  // Mira's corner, Circles and Listeners (ADR-0010) [FR self-authored].
  static const cornerTitle = Msg('Mira’s corner', 'Le coin de Mira');
  static const cornerLine = Msg(
    'Mira is Dutiva’s AI companion, here for sorting thoughts, naming feelings and finding the words for hard sentences.',
    'Mira est la compagne IA de Dutiva, là pour démêler les pensées, nommer ce que vous ressentez et trouver les mots des phrases difficiles.',
  );
  static const cornerAbout = Msg('Honestly, about Mira', 'Franchement, à propos de Mira');
  static const cornerIs = Msg('Mira is', 'Mira est');
  static const cornerIsBody = Msg(
    'An AI. Good at holding a thread and helping you find words.',
    'Une IA. Douée pour suivre un fil et vous aider à trouver les mots.',
  );
  static const cornerIsNot = Msg('Mira is not', 'Mira n’est pas');
  static const cornerIsNotBody = Msg(
    'A person, a clinician or a crisis line. She can be wrong.',
    'Une personne, une clinicienne ni une ligne de crise. Elle peut se tromper.',
  );
  static const cornerPrivacy = Msg('Your privacy', 'Votre vie privée');
  static const cornerPrivacyBody = Msg(
    'Mira reads only what you let her. You choose that in Journey, part by part.',
    'Mira ne lit que ce que vous lui permettez. Vous le choisissez dans Mon parcours, partie par partie.',
  );
  static const cornerStarters = [
    Msg('I can’t sleep', 'Je n’arrive pas à dormir'),
    Msg('Help me name what I’m feeling', 'Aidez-moi à nommer ce que je ressens'),
    Msg('Everything is loud right now', 'Tout est bruyant en ce moment'),
    Msg('Help me phrase something hard', 'Aidez-moi à formuler quelque chose de difficile'),
  ];
  static const cornerCheckin = Msg('Reflect after a check-in', 'Revenir sur votre journée');
  static const cornerCheckinHint = Msg(
    'Save today’s check-in on Home and Mira reflects it back in words.',
    'Enregistrez le bilan du jour à l’accueil et Mira vous le reflète en mots.',
  );
  static const cornerJourney = Msg('Patterns in your journey', 'Les tendances de votre parcours');
  static const cornerJourneyHint = Msg(
    'The patterns you kept, and who can see what.',
    'Les tendances que vous avez gardées, et qui peut voir quoi.',
  );
  static const cornerPeople = Msg('Talk to a person', 'Parler à une personne');
  static const cornerPeopleHint = Msg(
    'Private notes with other members live in Listeners. Trained listeners aren’t here yet.',
    'Les notes privées avec d’autres membres se trouvent dans Écoutants. Les écoutants formés ne sont pas encore là.',
  );
  static const circlesTitle = Msg(
    'Circles: small rooms, kind people',
    'Les cercles : de petites salles, des gens bienveillants',
  );
  static const listenersCrisis = Msg(
    'In crisis? Call or text 9-8-8',
    'En crise ? Appelez ou textez le 9-8-8',
  );

  static const streamTitle = Msg('Your grove', 'Votre bosquet');

  /// What the grove is, said once above it (ADR-0010, proposed)
  /// [FR self-authored].
  static const groveHint = Msg(
    'In posting order, calm, and finite. No ads and no ranking. When you’re caught up, we’ll tell you.',
    'Dans l’ordre de publication, calme, avec une fin. Sans publicité ni classement. Quand vous serez à jour, nous vous le dirons.',
  );

  /// The composer card at the top of the grove [FR self-authored].
  static const composeTitle = Msg(
    'Share, or just get it out of your head',
    'Partagez, ou sortez-le simplement de votre tête',
  );
  static const composeHint = Msg(
    'A sentence is plenty. Posting is always your choice.',
    'Une phrase suffit. Publier reste toujours votre choix.',
  );
  static const composeAction = Msg('Post gently', 'Publier en douceur');

  /// When a post was written, in words [FR self-authored].
  static const agoNow = Msg('Just now', 'À l’instant');
  static const agoMinutes = Msg('{n} min ago', 'il y a {n} min');
  static const agoHours = Msg('{n} hr ago', 'il y a {n} h');
  static const agoYesterday = Msg('Yesterday', 'Hier');
  static const agoDays = Msg('{n} days ago', 'il y a {n} jours');
  static const streamAll = Msg('All', 'Tout');
  static const streamRooms = Msg('All rooms', 'Toutes les salles');
  static const streamShareIn = Msg('Share in {room}', 'Partager dans {room}');
  static const streamQuiet = Msg(
    'The rooms are quiet right now.',
    'Les salles sont calmes en ce moment.',
  );
  static const streamAway = Msg(
    'The community can’t be reached right now. Your own space works as always.',
    'La communauté est injoignable pour le moment. Votre espace fonctionne comme d’habitude.',
  );
  static const streamNoHandle = Msg(
    'Choose a name for the community',
    'Choisissez un nom pour la communauté',
  );
  static const streamNoHandleHint = Msg(
    'Others see only this name, never yours. You can read the rooms first.',
    'Les autres ne voient que ce nom, jamais le vôtre. Vous pouvez lire les salles d’abord.',
  );

  /// Newer posts waiting while the member reads further down
  /// [FR self-authored].
  static const streamNew = Msg('New posts', 'Nouvelles publications');
  static const caughtUp = Msg('You’re caught up.', 'Vous êtes à jour.');
  static const caughtUpBody = Msg(
    'That’s the whole feed, by design. Nothing new is hiding below, and nothing here needs you.',
    'C’est tout le fil, et c’est voulu. Rien de nouveau ne se cache plus bas, et rien ici ne vous attend.',
  );

  // Talk [FR self-authored].
  static const talkNoHandle = Msg(
    'Private notes with people open once you choose a community name.',
    'Les notes privées avec d’autres s’ouvrent quand vous choisissez un nom pour la communauté.',
  );

  // Story [FR self-authored].
  static const storyAdd = Msg('Add', 'Ajouter');
  static const storyAddWhat = Msg('What would you like to add?', 'Que voulez-vous ajouter ?');
  static const storyAddPage = Msg('A page in your days', 'Une page dans vos journées');
  static const storyAddRecord = Msg('Something for your record', 'Un élément pour votre dossier');
  static const storyAddGuide = Msg(
    'A line for your field guide',
    'Une ligne pour votre mode d’emploi',
  );
  static const storyPrivate = Msg(
    'Only you see this. Mira reads what you let her.',
    'Vous seul·e voyez ceci. Mira lit ce que vous lui permettez.',
  );

  /// The field guide's count when every line sits in one section (the
  /// ported count has only "sections") [FR self-authored].
  static const guideCountOneSection = Msg(
    '{lines} lines in 1 section',
    '{lines} lignes dans 1 section',
  );

  // You: the two faces [FR self-authored].
  static const faceOnlyYou = Msg('Only you see this side.', 'Vous seul·e voyez ce côté.');
  static const faceOthersSee = Msg(
    'The only name others see.',
    'Le seul nom que les autres voient.',
  );
  static const faceNoHandle = Msg('No community name yet', 'Pas encore de nom pour la communauté');

  // Installing the web app (ADR-0008) [FR self-authored].
  static const installTitle = Msg('Install Dutiva Wellness', 'Installer Dutiva Mieux-être');
  static const installHint = Msg(
    'Opens in its own window and works offline, like the phone app.',
    'S’ouvre dans sa propre fenêtre et fonctionne hors ligne, comme l’app mobile.',
  );
  static const installAction = Msg('Install', 'Installer');
  static const installIos = Msg(
    'On iPhone or iPad: Share, then Add to Home Screen.',
    'Sur iPhone ou iPad : Partager, puis Sur l’écran d’accueil.',
  );

  // The check-in's square share, refused with no reason given: the
  // sentence ends without one [FR self-authored].
  static const shareRejectedPlain = Msg(
    'Saved here. The public copy wasn’t posted.',
    'Enregistré ici. La version publique n’a pas été publiée.',
  );
}
