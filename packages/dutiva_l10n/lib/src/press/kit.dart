part of '../../press.dart';

/// Media lists.
abstract final class PressLists {
  static const title = Msg('Lists', 'Listes'); // [FR self-authored]
  static const empty = Msg(
    'No lists yet. Group contacts by beat or story to pitch them together.',
    'Aucune liste pour l’instant. Regroupez des contacts par domaine ou par sujet pour les solliciter ensemble.',
  ); // [FR self-authored]
  static const newOne = Msg('New list', 'Nouvelle liste'); // [FR self-authored]
  static const name = Msg('Name', 'Nom'); // [FR self-authored]
  static const note = Msg('What it’s for', 'À quoi elle sert'); // [FR self-authored]
  static const members = Msg('On this list', 'Dans cette liste'); // [FR self-authored]
  static const noMembers = Msg(
    'Nobody on this list yet.',
    'Personne dans cette liste pour l’instant.',
  ); // [FR self-authored]
  static const addContact = Msg('Add a contact', 'Ajouter un contact'); // [FR self-authored]
  static const remove = Msg('Take off the list', 'Retirer de la liste'); // [FR self-authored]
  static const count = Msg('{n} on the list', '{n} dans la liste'); // [FR self-authored]
}

/// The press kit and briefs, in Studio.
abstract final class PressKit {
  static const assets = Msg('Press kit', 'Dossier de presse'); // [FR self-authored]
  static const noAssets = Msg(
    'No press-kit items yet. Start with your boilerplate in both languages.',
    'Aucun élément du dossier de presse pour l’instant. Commencez par votre présentation dans les deux langues.',
  ); // [FR self-authored]
  static const newAsset = Msg(
    'New press-kit item',
    'Nouvel élément du dossier',
  ); // [FR self-authored]
  static const title = Msg('Title', 'Titre'); // [FR self-authored]
  static const kind = Msg('Kind', 'Type'); // [FR self-authored]
  static const textEn = Msg('Text (English)', 'Texte (anglais)'); // [FR self-authored]
  static const textFr = Msg('Text (French)', 'Texte (français)'); // [FR self-authored]
  static const kinds = {
    'boilerplate': Msg('Boilerplate', 'Présentation'), // [FR self-authored]
    'fact_sheet': Msg('Fact sheet', 'Fiche d’information'), // [FR self-authored]
    'logo': Msg('Logo', 'Logo'), // [FR self-authored]
    'photo': Msg('Photo', 'Photo'), // [FR self-authored]
    'other': Msg('Other', 'Autre'), // [FR self-authored]
  };
  static const fileHelp = Msg(
    'PNG, JPEG or WebP for a logo or photo; PDF for a fact sheet. Up to 5 MB.',
    'PNG, JPEG ou WebP pour un logo ou une photo; PDF pour une fiche d’information. Jusqu’à 5 Mo.',
  ); // [FR self-authored]
  static const uploadFile = Msg('Add the file', 'Ajouter le fichier'); // [FR self-authored]
  static const replaceFile = Msg('Replace the file', 'Remplacer le fichier'); // [FR self-authored]
  static const inNewsroom = Msg(
    'Shown in the newsroom',
    'Affiché dans la salle de presse',
  ); // [FR self-authored]
  static const show = Msg(
    'Show in the newsroom',
    'Afficher dans la salle de presse',
  ); // [FR self-authored]
  static const showAsk = Msg(
    'Show this in the newsroom?',
    'Afficher ceci dans la salle de presse?',
  ); // [FR self-authored]
  static const showBody = Msg(
    'It appears in your public newsroom for anyone to read, in English and French.',
    'Il paraît dans votre salle de presse publique, en anglais et en français, et tout le monde peut le lire.',
  ); // [FR self-authored]
  static const hide = Msg(
    'Take it out of the newsroom',
    'Retirer de la salle de presse',
  ); // [FR self-authored]

  static const briefs = Msg('Briefs', 'Notes d’information'); // [FR self-authored]
  static const noBriefs = Msg(
    'No briefs yet: interview prep, crisis language or a coverage summary.',
    'Aucune note pour l’instant : préparation d’entrevue, langage de crise ou résumé des retombées.',
  ); // [FR self-authored]
  static const newBrief = Msg('New brief', 'Nouvelle note'); // [FR self-authored]
  static const briefKinds = {
    'interview_prep': Msg('Interview prep', 'Préparation d’entrevue'), // [FR self-authored]
    'crisis': Msg('Crisis language', 'Langage de crise'), // [FR self-authored]
    'coverage_summary': Msg('Coverage summary', 'Résumé des retombées'), // [FR self-authored]
  };
}

/// Search keywords, in Signal.
abstract final class PressSearch {
  static const title = Msg('Search', 'Recherche'); // [FR self-authored]
  static const empty = Msg(
    'No keywords tracked yet. Add the searches you want to be found for.',
    'Aucun mot-clé suivi pour l’instant. Ajoutez les recherches où vous voulez apparaître.',
  ); // [FR self-authored]
  static const newOne = Msg('Track a keyword', 'Suivre un mot-clé'); // [FR self-authored]
  static const keyword = Msg('Keyword', 'Mot-clé'); // [FR self-authored]
  static const target = Msg(
    'Page meant to rank (optional)',
    'Page qui devrait se classer (facultatif)',
  ); // [FR self-authored]
  static const check = Msg('Record a check', 'Noter une vérification'); // [FR self-authored]
  static const position = Msg('Rank (1 to 100)', 'Rang (1 à 100)'); // [FR self-authored]
  static const notRanked = Msg(
    'Not in the first 100',
    'Pas dans les 100 premiers',
  ); // [FR self-authored]
  static const unchecked = Msg('Not checked yet', 'Pas encore vérifié'); // [FR self-authored]
  static const rank = Msg('Rank {n}', 'Rang {n}'); // [FR self-authored]
  static const up = Msg('up {n}', 'en hausse de {n}'); // [FR self-authored]
  static const down = Msg('down {n}', 'en baisse de {n}'); // [FR self-authored]
  static const same = Msg('no change', 'aucun changement'); // [FR self-authored]
  static const how = Msg(
    'You check the rank yourself, in a search you trust; Press keeps the record.',
    'Vous vérifiez le rang vous-même, dans une recherche de confiance; Presse en garde la trace.',
  ); // [FR self-authored]
}

/// AI-answer prompts, in Signal.
abstract final class PressAnswers {
  static const title = Msg('AI answers', 'Réponses d’IA'); // [FR self-authored]
  static const empty = Msg(
    'No questions tracked yet. Add the questions people ask about your field.',
    'Aucune question suivie pour l’instant. Ajoutez les questions que les gens posent sur votre domaine.',
  ); // [FR self-authored]
  static const newOne = Msg('Track a question', 'Suivre une question'); // [FR self-authored]
  static const prompt = Msg(
    'What a person would ask',
    'Ce qu’une personne demanderait',
  ); // [FR self-authored]
  static const engine = Msg('Where to check it', 'Où la vérifier'); // [FR self-authored]
  static const engines = {
    'chatgpt': Msg('ChatGPT', 'ChatGPT'),
    'perplexity': Msg('Perplexity', 'Perplexity'),
    'gemini': Msg('Gemini', 'Gemini'),
    'copilot': Msg('Copilot', 'Copilot'),
    'other': Msg('Other', 'Autre'), // [FR self-authored]
  };
  static const results = {
    'unchecked': Msg('Not checked yet', 'Pas encore vérifiée'), // [FR self-authored]
    'cited': Msg('Cited, with a link', 'Citée, avec un lien'), // [FR self-authored]
    'mentioned': Msg('Named, no link', 'Nommée, sans lien'), // [FR self-authored]
    'absent': Msg('Not there', 'Absente'), // [FR self-authored]
  };
  static const check = Msg('Record a spot-check', 'Noter une vérification'); // [FR self-authored]
  static const result = Msg(
    'What the answer did',
    'Ce que la réponse a fait',
  ); // [FR self-authored]
  static const note = Msg('Note', 'Note'); // [FR self-authored]
  static const byYou = Msg(
    'checked by a person',
    'vérifiée par une personne',
  ); // [FR self-authored]
  static const bySweep = Msg(
    'checked by monitoring',
    'vérifiée par la veille',
  ); // [FR self-authored]
  static const hedge = Msg(
    'An answer differs by person and by day; a check is one reading, not a ranking.',
    'Une réponse varie selon la personne et le jour; une vérification est une lecture, pas un classement.',
  ); // [FR self-authored]
}

/// Feeds, in Signal.
abstract final class PressFeeds {
  static const title = Msg('Feeds', 'Fils'); // [FR self-authored]
  static const empty = Msg(
    'No feeds yet. Paste a news alert or an outlet’s RSS address; monitoring reads it for coverage.',
    'Aucun fil pour l’instant. Collez une alerte de nouvelles ou l’adresse RSS d’un média; la veille le lit pour trouver des retombées.',
  ); // [FR self-authored]
  static const newOne = Msg('Add a feed', 'Ajouter un fil'); // [FR self-authored]
  static const url = Msg(
    'Feed address (https://…)',
    'Adresse du fil (https://…)',
  ); // [FR self-authored]
  static const label = Msg('What to call it', 'Comment l’appeler'); // [FR self-authored]
  static const neverRead = Msg('Not read yet', 'Pas encore lu'); // [FR self-authored]
  static const lastRead = Msg(
    'Read {when}, {n} items',
    'Lu le {when}, {n} éléments',
  ); // [FR self-authored]
}

/// The month's report, in Signal.
abstract final class PressReportText {
  static const title = Msg('The month’s report', 'Le rapport du mois'); // [FR self-authored]
  static const open = Msg('Open the report', 'Ouvrir le rapport'); // [FR self-authored]
  static const month = Msg('Month', 'Mois'); // [FR self-authored]
  static const from = Msg(
    'Counted from what the desk recorded; nothing here is estimated.',
    'Compté à partir de ce que le bureau a consigné; rien ici n’est estimé.',
  ); // [FR self-authored]
  static const coverage = Msg('Coverage', 'Retombées'); // [FR self-authored]
  static const items = Msg('Items', 'Éléments'); // [FR self-authored]
  static const topOutlets = Msg('Most coverage', 'Le plus de retombées'); // [FR self-authored]
  static const content = Msg('Content published', 'Contenus publiés'); // [FR self-authored]
  static const campaigns = Msg('Campaigns now', 'Campagnes en ce moment'); // [FR self-authored]
  static const search = Msg('Search checks', 'Vérifications de recherche'); // [FR self-authored]
  static const checked = Msg('Checked', 'Vérifiés'); // [FR self-authored]
  static const better = Msg('Ranking better', 'Mieux classés'); // [FR self-authored]
  static const worse = Msg('Ranking worse', 'Moins bien classés'); // [FR self-authored]
  static const flat = Msg(
    'Same, or first check',
    'Pareils, ou première vérification',
  ); // [FR self-authored]
  static const answers = Msg(
    'AI-answer checks',
    'Vérifications des réponses d’IA',
  ); // [FR self-authored]
  static const bySweep = Msg('By monitoring', 'Par la veille'); // [FR self-authored]
  static const byPeople = Msg('By people', 'Par des personnes'); // [FR self-authored]
}

/// Deleting a record.
abstract final class PressDelete {
  static const action = Msg('Delete', 'Supprimer'); // [FR self-authored]
  static const ask = Msg('Delete this?', 'Supprimer ceci?'); // [FR self-authored]
  static const body = Msg(
    'It’s removed for everyone in the organization.',
    'Ceci est retiré pour tous les membres de l’organisation.',
  ); // [FR self-authored]
}

/// The public newsroom, as the app points to it.
abstract final class PressNewsroom {
  static const title = Msg('Your newsroom', 'Votre salle de presse'); // [FR self-authored]
  static const intro = Msg(
    'Releases you publish and press-kit items you show appear here, for anyone to read.',
    'Les communiqués que vous publiez et les éléments du dossier que vous affichez y paraissent, et tout le monde peut les lire.',
  ); // [FR self-authored]
  static const open = Msg('Open the newsroom', 'Ouvrir la salle de presse'); // [FR self-authored]
  static const openRelease = Msg(
    'Open it in the newsroom',
    'L’ouvrir dans la salle de presse',
  ); // [FR self-authored]
  static const contact = Msg(
    'Press contact email',
    'Courriel des relations de presse',
  ); // [FR self-authored]
  static const contactNote = Msg(
    'Shown in the newsroom as an email link. Leave it empty to show none.',
    'Affiché dans la salle de presse comme lien de courriel. Laissez-le vide pour n’en afficher aucun.',
  ); // [FR self-authored]
  static const noContact = Msg(
    'No press contact shown.',
    'Aucun contact de presse affiché.',
  ); // [FR self-authored]
  static const onlyManagers = Msg(
    'Owners and admins set the press contact.',
    'Les propriétaires et les administrateurs choisissent le contact de presse.',
  ); // [FR self-authored]
  static const saved = Msg('Saved.', 'Enregistré.'); // [FR self-authored]
}
