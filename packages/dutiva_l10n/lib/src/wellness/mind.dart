// Native-only (ADR-0012): "Mira & your data", on You. Where Mira thinks
// (Dutiva's cloud, or a model on the member's own computer) and where the
// member's words are kept (synced with Dutiva, this device only, or a
// server of their own), with the own-server line on sign-in and Mira's
// "On your computer" line. The web never had these: every French line
// here is [FR self-authored].

part of '../../wellness.dart';

/// Mira & your data: the member's two choices, and the words around them.
abstract final class WellnessMind {
  static const title = Msg('Mira & your data', 'Mira et vos données'); // [FR self-authored]
  static const youLine = Msg(
    'Where Mira thinks, and where your words are kept.',
    'Où Mira réfléchit, et où vos mots sont gardés.',
  ); // [FR self-authored]
  static const intro = Msg(
    'Two choices, both yours. You can change either one at any time.',
    'Deux choix, les deux à vous. Vous pouvez changer l’un ou l’autre en tout temps.',
  ); // [FR self-authored]

  // Where Mira thinks.
  static const thinksTitle = Msg('Where Mira thinks', 'Où Mira réfléchit'); // [FR self-authored]
  static const thinksIntro = Msg(
    'Which model answers when you talk with Mira.',
    'Le modèle qui répond quand vous parlez avec Mira.',
  ); // [FR self-authored]
  static const cloudTitle = Msg('Dutiva’s cloud', 'Le nuage de Dutiva'); // [FR self-authored]
  static const cloudLine = Msg(
    'Mira as we built her, on our servers.',
    'Mira telle que nous l’avons conçue, sur nos serveurs.',
  ); // [FR self-authored]
  static const chipOn = Msg('On', 'Activé'); // [FR self-authored]
  static const chipInviteOnly = Msg('Invite only', 'Sur invitation'); // [FR self-authored]
  static const chipReady = Msg('Ready', 'Prêt'); // [FR self-authored]
  static const cloudNotInvited = Msg(
    'Your account isn’t on the invite list yet. You can still use Mira with a model on your own computer.',
    'Votre compte n’est pas encore sur la liste d’invitations. Vous pouvez tout de même utiliser Mira avec un modèle sur votre propre ordinateur.',
  ); // [FR self-authored]
  static const localTitle = Msg(
    'A model on your computer',
    'Un modèle sur votre ordinateur',
  ); // [FR self-authored]
  static const localLine = Msg(
    'Ollama, LM Studio or a similar app, at home. Your conversations stay on this device.',
    'Ollama, LM Studio ou une application semblable, chez vous. Vos conversations restent sur cet appareil.',
  ); // [FR self-authored]
  static const localOnTitle = Msg(
    'Mira is thinking on your computer',
    'Mira réfléchit sur votre ordinateur',
  ); // [FR self-authored]
  static const localModelLine = Msg('Model: {model}', 'Modèle : {model}'); // [FR self-authored]
  static const localHostLine = Msg('At {host}', 'À {host}'); // [FR self-authored]
  static const switchBack = Msg(
    'Switch back to Dutiva’s cloud',
    'Revenir au nuage de Dutiva',
  ); // [FR self-authored]
  static const changeModel = Msg('Change model', 'Changer de modèle'); // [FR self-authored]
  static const forget = Msg('Forget this model', 'Oublier ce modèle'); // [FR self-authored]
  static const forgetTitle = Msg('Forget this model?', 'Oublier ce modèle?'); // [FR self-authored]
  static const forgetBody = Msg(
    'Mira goes back to her default: a model on this device while Dutiva’s cloud AI is off. The conversations you had with this model stay on this device, unless you delete them too.',
    'Mira revient à son choix par défaut : un modèle sur cet appareil tant que l’IA infonuagique de Dutiva est désactivée. Les conversations que vous avez eues avec ce modèle restent sur cet appareil, à moins que vous les supprimiez aussi.',
  ); // [FR self-authored]
  static const forgetKeepTalks = Msg(
    'Keep the conversations',
    'Garder les conversations',
  ); // [FR self-authored]
  static const forgetAll = Msg('Delete them too', 'Les supprimer aussi'); // [FR self-authored]
  static const switchedLocal = Msg(
    'Mira is now thinking on your computer.',
    'Mira réfléchit maintenant sur votre ordinateur.',
  ); // [FR self-authored]
  static const switchedCloud = Msg(
    'Mira is back on Dutiva’s cloud.',
    'Mira est de retour sur le nuage de Dutiva.',
  ); // [FR self-authored]
  static const forgotten = Msg(
    'The model is forgotten.',
    'Le modèle est oublié.',
  ); // [FR self-authored]

  // Setting up a model of one's own.
  static const setupIntro = Msg(
    'Mira can think with a model that runs on your own computer or home network. What you say to it never goes to Dutiva’s cloud.',
    'Mira peut réfléchir avec un modèle qui tourne sur votre ordinateur ou votre réseau à la maison. Ce que vous lui dites ne va jamais au nuage de Dutiva.',
  ); // [FR self-authored]
  static const step1Title = Msg(
    '1. Install a model app',
    '1. Installer une application de modèle',
  ); // [FR self-authored]
  static const step1Body = Msg(
    'Ollama and LM Studio are free apps that run a model on your computer. Install one, open it, and download a model inside it; a small one is fine.',
    'Ollama et LM Studio sont des applications gratuites qui font tourner un modèle sur votre ordinateur. Installez-en une, ouvrez-la et téléchargez-y un modèle; un petit suffit.',
  ); // [FR self-authored]
  static const ollama = Msg('Ollama', 'Ollama'); // a name
  static const lmStudio = Msg('LM Studio', 'LM Studio'); // a name
  static const step2Title = Msg('2. Find it', '2. Le trouver'); // [FR self-authored]
  static const step2Body = Msg(
    'With the app open, Dutiva Wellness can look for it on this computer.',
    'Avec l’application ouverte, Dutiva Mieux-être peut la chercher sur cet ordinateur.',
  ); // [FR self-authored]
  static const find = Msg('Find it for me', 'La trouver pour moi'); // [FR self-authored]
  static const finding = Msg('Looking…', 'Recherche…'); // [FR self-authored]
  static const foundOllama = Msg(
    'Found Ollama on this computer',
    'Ollama trouvée sur cet ordinateur',
  ); // [FR self-authored]
  static const foundLmStudio = Msg(
    'Found LM Studio on this computer',
    'LM Studio trouvée sur cet ordinateur',
  ); // [FR self-authored]
  static const foundOther = Msg(
    'Found a model app at {host}',
    'Une application de modèle trouvée à {host}',
  ); // [FR self-authored]
  static const foundNoModels = Msg(
    'The app answered, but it has no model yet. Download one inside it, then look again.',
    'L’application a répondu, mais elle n’a pas encore de modèle. Téléchargez-en un dans l’application, puis cherchez de nouveau.',
  ); // [FR self-authored]
  static const nothingFound = Msg(
    'Nothing found yet',
    'Rien de trouvé pour l’instant',
  ); // [FR self-authored]
  static const tipOpen = Msg(
    'Make sure the app is open.',
    'Vérifiez que l’application est ouverte.',
  ); // [FR self-authored]
  static const tipLmStudio = Msg(
    'In LM Studio, start its local server (the Developer tab).',
    'Dans LM Studio, démarrez son serveur local (l’onglet Developer).',
  ); // [FR self-authored]
  static const tipOther = Msg(
    'On another computer at home? Put its address under Advanced.',
    'Sur un autre ordinateur à la maison? Inscrivez son adresse sous Avancé.',
  ); // [FR self-authored]
  static const step3Title = Msg('3. Choose a model', '3. Choisir un modèle'); // [FR self-authored]
  static const step3Empty = Msg(
    'The models it offers show here once it’s found.',
    'Les modèles offerts s’affichent ici une fois l’application trouvée.',
  ); // [FR self-authored]
  static const tryIt = Msg('Try it', 'L’essayer'); // [FR self-authored]
  static const trying = Msg('Trying…', 'Essai…'); // [FR self-authored]
  static const tried = Msg(
    'It answered. Ready when you are.',
    'Il a répondu. Prêt quand vous l’êtes.',
  ); // [FR self-authored]
  static const useModel = Msg('Use this model', 'Utiliser ce modèle'); // [FR self-authored]
  static const advanced = Msg('Advanced', 'Avancé'); // [FR self-authored]
  static const address = Msg('Server address', 'Adresse du serveur'); // [FR self-authored]
  static const token = Msg(
    'Access token (only if your server asks for one)',
    'Jeton d’accès (seulement si votre serveur en demande un)',
  ); // [FR self-authored]
  static const tokenKept = Msg(
    'A token is kept. Leave this empty to keep it.',
    'Un jeton est gardé. Laissez ce champ vide pour le garder.',
  ); // [FR self-authored]
  static const showToken = Msg('Show the token', 'Afficher le jeton'); // [FR self-authored]
  static const hideToken = Msg('Hide the token', 'Masquer le jeton'); // [FR self-authored]
  static const modelName = Msg('Model name', 'Nom du modèle'); // [FR self-authored]
  static const lookHere = Msg(
    'Look at this address',
    'Chercher à cette adresse',
  ); // [FR self-authored]
  static const privacy = Msg(
    'Your conversations with your own model stay on this device. A crisis message never goes to it: Mira answers with the 9‑8‑8 card.',
    'Vos conversations avec votre propre modèle restent sur cet appareil. Un message de crise ne lui est jamais envoyé : Mira répond avec la carte 9‑8‑8.',
  ); // [FR self-authored]
  static const yourModel = Msg(
    'It’s your model: Dutiva doesn’t review what it says.',
    'C’est votre modèle : Dutiva ne révise pas ce qu’il dit.',
  ); // [FR self-authored]
  static const trouble = Msg('Having trouble?', 'Un problème?'); // [FR self-authored]
  static const webOrigins = Msg(
    'In a browser, the model app must allow this site. For Ollama, set OLLAMA_ORIGINS to https://wellness.dutiva.ca, then restart it. Your browser may also ask you to allow access to your local network.',
    'Dans un navigateur, l’application de modèle doit permettre ce site. Pour Ollama, réglez OLLAMA_ORIGINS à https://wellness.dutiva.ca, puis redémarrez-la. Votre navigateur peut aussi vous demander d’autoriser l’accès à votre réseau local.',
  ); // [FR self-authored]

  // A model's failures, in plain words.
  static const errNotPrivate = Msg(
    'Only an address on this computer or your home network works here.',
    'Seule une adresse sur cet ordinateur ou votre réseau à la maison fonctionne ici.',
  ); // [FR self-authored]
  static const errBadAddress = Msg(
    'That doesn’t look like an address. It starts with http:// or https://.',
    'Ceci ne ressemble pas à une adresse. Elle commence par http:// ou https://.',
  ); // [FR self-authored]
  static const errNeedsToken = Msg(
    'This server asks for an access token. Add it under Advanced.',
    'Ce serveur demande un jeton d’accès. Ajoutez-le sous Avancé.',
  ); // [FR self-authored]
  static const errOffline = Msg(
    'Nothing answered there. Is the app running?',
    'Rien n’a répondu à cette adresse. L’application est-elle ouverte?',
  ); // [FR self-authored]
  static const errNoModel = Msg(
    'Choose a model first.',
    'Choisissez d’abord un modèle.',
  ); // [FR self-authored]
  static const errModelName = Msg(
    'Give the model’s name as the app shows it.',
    'Inscrivez le nom du modèle tel que l’application l’affiche.',
  ); // [FR self-authored]
  static const errUnreachable = Msg(
    'Your model didn’t answer. Is the app running on your computer?',
    'Votre modèle n’a pas répondu. L’application est-elle ouverte sur votre ordinateur?',
  ); // [FR self-authored]
  static const errModelMissing = Msg(
    'Your model app no longer has that model. Choose another in Mira & your data.',
    'Votre application de modèle n’a plus ce modèle. Choisissez-en un autre dans Mira et vos données.',
  ); // [FR self-authored]
  static const errNoPhotos = Msg(
    'Your own model can’t read photos. Send words only.',
    'Votre propre modèle ne peut pas lire de photos. Envoyez seulement des mots.',
  ); // [FR self-authored]
  static const miraOnComputer = Msg(
    'On your computer · {model}',
    'Sur votre ordinateur · {model}',
  ); // [FR self-authored]

  // Where the words are kept.
  static const keptTitle = Msg(
    'Where your words are kept',
    'Où vos mots sont gardés',
  ); // [FR self-authored]
  static const keptIntro = Msg(
    'Your check-ins, journal, field guide, record and memories.',
    'Vos bilans, votre journal, votre mode d’emploi, votre dossier et vos souvenirs.',
  ); // [FR self-authored]
  static const syncedTitle = Msg(
    'Synced with Dutiva',
    'Synchronisé avec Dutiva',
  ); // [FR self-authored]
  static const syncedLine = Msg(
    'Encrypted on your device, backed up on our servers in Canada.',
    'Chiffré sur votre appareil, sauvegardé sur nos serveurs au Canada.',
  ); // [FR self-authored]
  static const deviceTitle = Msg(
    'This device only',
    'Cet appareil seulement',
  ); // [FR self-authored]
  static const deviceLine = Msg(
    'Nothing personal is sent. There’s no backup: if this device is lost, so are your words. A copy from Your data is your backup.',
    'Rien de personnel n’est envoyé. Il n’y a pas de sauvegarde : si cet appareil est perdu, vos mots le sont aussi. Une copie depuis Vos données est votre sauvegarde.',
  ); // [FR self-authored]
  static const downloadCopy = Msg('Download a copy', 'Télécharger une copie'); // [FR self-authored]
  static const deviceConfirmTitle = Msg(
    'Keep your words on this device only?',
    'Garder vos mots sur cet appareil seulement?',
  ); // [FR self-authored]
  static const deviceConfirmBody = Msg(
    'From now on nothing personal is sent or fetched, and there’s no backup. What’s already on Dutiva’s server stays there until you delete it in Your data. Your changes wait here, and go out if you turn syncing back on.',
    'Dorénavant, rien de personnel n’est envoyé ni récupéré, et il n’y a pas de sauvegarde. Ce qui est déjà sur le serveur de Dutiva y reste jusqu’à ce que vous le supprimiez dans Vos données. Vos changements attendent ici, et partent si vous réactivez la synchronisation.',
  ); // [FR self-authored]
  static const deviceConfirmYes = Msg(
    'Keep on this device',
    'Garder sur cet appareil',
  ); // [FR self-authored]
  static const deviceOn = Msg(
    'Your words now stay on this device.',
    'Vos mots restent maintenant sur cet appareil.',
  ); // [FR self-authored]
  static const syncedOn = Msg(
    'Your words sync again.',
    'Vos mots se synchronisent de nouveau.',
  ); // [FR self-authored]
  static const ownTitle = Msg('Your own server', 'Votre propre serveur'); // [FR self-authored]
  static const ownLine = Msg(
    'For people who host their own copy of Dutiva Wellness’s server.',
    'Pour qui héberge sa propre copie du serveur de Dutiva Mieux-être.',
  ); // [FR self-authored]
  static const ownOn = Msg('Connected to {host}', 'Connecté à {host}'); // [FR self-authored]
  static const ownBack = Msg(
    'Back to Dutiva’s server',
    'Revenir au serveur de Dutiva',
  ); // [FR self-authored]
  static const ownBackTitle = Msg(
    'Back to Dutiva’s server?',
    'Revenir au serveur de Dutiva?',
  ); // [FR self-authored]
  static const ownBackBody = Msg(
    'The app opens again with Dutiva’s server, and you sign in there. Your own server keeps what it has.',
    'L’application s’ouvre de nouveau avec le serveur de Dutiva, et vous vous y connectez. Votre propre serveur garde ce qu’il a.',
  ); // [FR self-authored]
  static const ownSheetIntro = Msg(
    'Paste the connect link from your server’s setup. It fills in the rest.',
    'Collez le lien de connexion fourni par votre serveur. Il remplit le reste.',
  ); // [FR self-authored]
  static const connectLink = Msg('Connect link', 'Lien de connexion'); // [FR self-authored]
  static const connectLinkBad = Msg(
    'That isn’t a connect link the app can read.',
    'L’application ne peut pas lire ce lien de connexion.',
  ); // [FR self-authored]
  static const linkReads = Msg('Server: {host}', 'Serveur : {host}'); // [FR self-authored]
  static const serverUrl = Msg(
    'Server address (https only)',
    'Adresse du serveur (https seulement)',
  ); // [FR self-authored]
  static const serverKey = Msg('Public key', 'Clé publique'); // [FR self-authored]
  static const serverUrlBad = Msg(
    'Only a secure address works here: it starts with https://.',
    'Seule une adresse sécurisée fonctionne ici : elle commence par https://.',
  ); // [FR self-authored]
  static const ownSignInNote = Msg(
    'You’ll sign in again on that server. What’s on Dutiva’s server stays there until you delete it in Your data.',
    'Vous vous connecterez de nouveau sur ce serveur. Ce qui est sur le serveur de Dutiva y reste jusqu’à ce que vous le supprimiez dans Vos données.',
  ); // [FR self-authored]
  static const connect = Msg('Connect', 'Se connecter'); // [FR self-authored]
  static const connectTitle = Msg(
    'Connect to this server?',
    'Se connecter à ce serveur?',
  ); // [FR self-authored]
  static const connectBody = Msg(
    'This link asks the app to use the server at {host}. Say yes only if you set it up or trust who did. You’ll sign in again there.',
    'Ce lien demande à l’application d’utiliser le serveur à {host}. Acceptez seulement si vous l’avez installé ou si vous faites confiance à qui l’a fait. Vous vous y connecterez de nouveau.',
  ); // [FR self-authored]
  static const notNow = Msg('Not now', 'Pas maintenant'); // [FR self-authored]
  static const signInOwn = Msg(
    'Signing in to your own server: {host}',
    'Connexion à votre propre serveur : {host}',
  ); // [FR self-authored]
  static const useDutiva = Msg(
    'Use Dutiva’s server',
    'Utiliser le serveur de Dutiva',
  ); // [FR self-authored]
}

/// Where Mira thinks (ADR-0018): the shared screen's words, in Wellness's
/// voice. Every French line is [FR self-authored].
abstract final class WellnessThinks {
  static const intro = Msg(
    'Choose where Mira thinks. This choice is for this device only.',
    'Choisissez où Mira réfléchit. Ce choix vaut pour cet appareil seulement.',
  ); // [FR self-authored]
  static const device = Msg('On this device', 'Sur cet appareil'); // [FR self-authored]
  static const deviceHint = Msg(
    'A model right here, on this phone, computer or browser. What you say stays on it.',
    'Un modèle ici même, sur ce téléphone, cet ordinateur ou ce navigateur. Ce que vous dites y reste.',
  ); // [FR self-authored]
  static const deviceNone = Msg(
    'This device has no model Mira can use yet.',
    'Cet appareil n’a pas encore de modèle que Mira peut utiliser.',
  ); // [FR self-authored]
  static const own = Msg('Your own model', 'Votre propre modèle'); // [FR self-authored]
  static const ownHint = Msg(
    'On your computer or home network, or a provider you choose with your own key.',
    'Sur votre ordinateur ou votre réseau à la maison, ou un fournisseur que vous choisissez, avec votre propre clé.',
  ); // [FR self-authored]
  static const keptHere = Msg(
    'On this device or with your own model, your conversations stay on this device, and a crisis message never goes to the model: Mira answers with the same safety reply and the 9‑8‑8 card.',
    'Sur cet appareil ou avec votre propre modèle, vos conversations restent sur cet appareil, et un message de crise n’est jamais envoyé au modèle : Mira répond avec la même réponse de sécurité et la carte 9‑8‑8.',
  ); // [FR self-authored]
  static const deviceTitle = Msg(
    'A model on this device',
    'Un modèle sur cet appareil',
  ); // [FR self-authored]
  static const builtInReady = Msg(
    '{name} is ready on this device.',
    '{name} est prêt sur cet appareil.',
  ); // [FR self-authored]
  static const builtInGetting = Msg(
    '{name} is getting ready. It can take a few minutes.',
    '{name} se prépare. Cela peut prendre quelques minutes.',
  ); // [FR self-authored]
  static const builtInGet = Msg('Get {name}', 'Obtenir {name}'); // [FR self-authored]
  static const gemmaIntro = Msg(
    '{name} is Google’s open model: a one-time download from Hugging Face, checked before it’s used. Only the model is downloaded; nothing about you is sent. Mira’s replies may be shorter and simpler than with a larger model.',
    '{name} est le modèle ouvert de Google : un téléchargement unique depuis Hugging Face, vérifié avant d’être utilisé. Seul le modèle est téléchargé; rien à votre sujet n’est envoyé. Les réponses de Mira peuvent être plus courtes et plus simples qu’avec un plus grand modèle.',
  ); // [FR self-authored]
  static const gemmaGet = Msg(
    'Download {name} ({size})',
    'Télécharger {name} ({size})',
  ); // [FR self-authored]
  static const gemmaDownloading = Msg(
    'Downloading: {done} of {total}',
    'Téléchargement : {done} sur {total}',
  ); // [FR self-authored]
  static const gemmaStop = Msg(
    'Stop the download',
    'Arrêter le téléchargement',
  ); // [FR self-authored]
  static const gemmaReady = Msg(
    '{name} is on this device.',
    '{name} est sur cet appareil.',
  ); // [FR self-authored]
  static const gemmaRemove = Msg('Remove {name}', 'Retirer {name}'); // [FR self-authored]
  static const gemmaRemoveAsk = Msg(
    'Remove {name} from this device? If Mira thinks here, choose another place for her to think. Your conversations stay.',
    'Retirer {name} de cet appareil? Si Mira réfléchit ici, choisissez un autre endroit où elle réfléchira. Vos conversations restent.',
  ); // [FR self-authored]
  static const gemmaNeedsAccess = Msg(
    'Hugging Face asks for access. Add your token under Advanced, then try again.',
    'Hugging Face demande un accès. Ajoutez votre jeton sous Avancé, puis réessayez.',
  ); // [FR self-authored]
  static const gemmaNoMemory = Msg(
    'This device has less memory than {name} needs.',
    'Cet appareil a moins de mémoire que ce dont {name} a besoin.',
  ); // [FR self-authored]
  static const gemmaNoRoom = Msg(
    'This device needs more free space to download {name}.',
    'Cet appareil doit avoir plus d’espace libre pour télécharger {name}.',
  ); // [FR self-authored]
  static const gemmaToken = Msg(
    'Your Hugging Face token (optional)',
    'Votre jeton Hugging Face (facultatif)',
  ); // [FR self-authored]
  static const gemmaTokenHint = Msg(
    'Only needed if Hugging Face asks for it. Sent only to Hugging Face, never kept.',
    'Nécessaire seulement si Hugging Face le demande. Envoyé seulement à Hugging Face, jamais gardé.',
  ); // [FR self-authored]
  static const shareModels = Msg(
    'Share downloaded models with my other Dutiva apps',
    'Partager les modèles téléchargés avec mes autres applications Dutiva',
  ); // [FR self-authored]
  static const shareModelsHint = Msg(
    'One copy of each model on this device: a download in one Dutiva app is used by the others. Only public model files are shared — never your conversations or anything about you.',
    'Une copie de chaque modèle sur cet appareil : un téléchargement dans une application Dutiva est utilisé par les autres. Seuls les fichiers publics des modèles sont partagés — jamais vos conversations ni rien à votre sujet.',
  ); // [FR self-authored]
  static const gemmaShared = Msg(
    '{name} ({size}) is on this device, also used by {apps}.',
    '{name} ({size}) est sur cet appareil, utilisé aussi par {apps}.',
  ); // [FR self-authored]
  static const gemmaKept = Msg(
    'Still used by {apps}; it stays until you remove it there.',
    'Toujours utilisé par {apps}; il reste jusqu’à ce que vous l’y retiriez.',
  ); // [FR self-authored]
  static const ownIntro = Msg(
    'A model you run, or a provider you choose. It’s yours: Dutiva doesn’t review what it says. It sees your words in the conversation and only the memories you let Mira read.',
    'Un modèle que vous faites tourner, ou un fournisseur que vous choisissez. C’est le vôtre : Dutiva ne révise pas ce qu’il dit. Il voit vos mots dans la conversation et seulement les souvenirs que vous laissez Mira lire.',
  ); // [FR self-authored]
  static const found = Msg(
    'Found {model} at {address}.',
    '{model} trouvé à {address}.',
  ); // [FR self-authored]
  static const noneFound = Msg(
    'Nothing found yet. Make sure Ollama or LM Studio is open, or put its address under Advanced.',
    'Rien de trouvé pour l’instant. Vérifiez qu’Ollama ou LM Studio est ouverte, ou inscrivez son adresse sous Avancé.',
  ); // [FR self-authored]
  static const addressHint = Msg(
    'http://localhost:11434 or https://openrouter.ai/api/v1',
    'http://localhost:11434 ou https://openrouter.ai/api/v1',
  ); // [FR self-authored]
  static const key = Msg(
    'Key or token (only if it asks for one)',
    'Clé ou jeton (seulement s’il en demande un)',
  ); // [FR self-authored]
  static const keyKept = Msg(
    'A key is kept on this device. Leave this empty to keep it.',
    'Une clé est gardée sur cet appareil. Laissez ce champ vide pour la garder.',
  ); // [FR self-authored]
  static const localNote = Msg(
    'A model on your computer or home network: what you say stays at home. In a browser, the model app must allow this site (Ollama: OLLAMA_ORIGINS).',
    'Un modèle sur votre ordinateur ou votre réseau : ce que vous dites reste chez vous. Dans un navigateur, l’application de modèle doit permettre ce site (Ollama : OLLAMA_ORIGINS).',
  ); // [FR self-authored]
  static const cloudNote = Msg(
    'This is a cloud provider: what you say to Mira goes to it, under its terms, with your key. Your key stays on this device and goes only to that address.',
    'C’est un fournisseur infonuagique : ce que vous dites à Mira lui est envoyé, selon ses conditions, avec votre clé. Votre clé reste sur cet appareil et ne va qu’à cette adresse.',
  ); // [FR self-authored]
  static const saved = Msg(
    'Mira now thinks with your model.',
    'Mira réfléchit maintenant avec votre modèle.',
  ); // [FR self-authored]
  static const onDevice = Msg(
    'Mira thinks on this device',
    'Mira réfléchit sur cet appareil',
  ); // [FR self-authored]
  static const errDevice = Msg(
    'The model on this device couldn’t answer. Try again, or choose another place for Mira to think.',
    'Le modèle sur cet appareil n’a pas pu répondre. Réessayez, ou choisissez un autre endroit où Mira réfléchit.',
  ); // [FR self-authored]
  static const errNeedsKey = Msg(
    'It asks for a key or token. Add it under Advanced.',
    'Il demande une clé ou un jeton. Ajoutez-le sous Avancé.',
  ); // [FR self-authored]
  static const errNotPrivate = Msg(
    'An http address must be on this computer or your home network. Use https for a provider.',
    'Une adresse http doit être sur cet ordinateur ou votre réseau à la maison. Utilisez https pour un fournisseur.',
  ); // [FR self-authored]
}
