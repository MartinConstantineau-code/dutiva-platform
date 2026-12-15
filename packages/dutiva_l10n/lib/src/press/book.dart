part of '../../press.dart';

/// Plan: campaigns.
abstract final class PressCampaigns {
  static const title = Msg('Campaigns', 'Campagnes'); // [FR self-authored]
  static const empty = Msg(
    'No campaigns yet. Add one to plan the desk’s work.',
    'Aucune campagne pour l’instant. Ajoutez-en une pour planifier le travail du bureau.',
  ); // [FR self-authored]
  static const newOne = Msg('New campaign', 'Nouvelle campagne'); // [FR self-authored]
  static const one = Msg('Campaign', 'Campagne'); // [FR self-authored]
  static const name = Msg('Name', 'Nom'); // [FR self-authored]
  static const channel = Msg('Channel', 'Canal'); // [FR self-authored]
  static const status = Msg('Status', 'Statut'); // [FR self-authored]
  static const objective = Msg('Objective', 'Objectif'); // [FR self-authored]
  static const budget = Msg('Budget (CAD)', 'Budget (CAD)'); // [FR self-authored]
  static const starts = Msg('Starts', 'Début'); // [FR self-authored]
  static const ends = Msg('Ends', 'Fin'); // [FR self-authored]
  static const channels = {
    'mixed': Msg('Mixed', 'Mixte'), // [FR self-authored]
    'social': Msg('Social', 'Réseaux sociaux'), // [FR self-authored]
    'search': Msg('Search', 'Recherche'), // [FR self-authored]
    'display': Msg('Display', 'Affichage'), // [FR self-authored]
    'email': Msg('Email', 'Courriel'), // [FR self-authored]
    'press': Msg('Press', 'Presse'), // [FR self-authored]
    'events': Msg('Events', 'Événements'), // [FR self-authored]
    'other': Msg('Other', 'Autre'), // [FR self-authored]
  };
  static const statuses = {
    'draft': Msg('Draft', 'Brouillon'), // [FR self-authored]
    'active': Msg('Active', 'Active'), // [FR self-authored]
    'paused': Msg('Paused', 'En pause'), // [FR self-authored]
    'done': Msg('Done', 'Terminée'), // [FR self-authored]
  };
}

/// Studio: content and releases.
abstract final class PressStudio {
  static const content = Msg('Content', 'Contenus'); // [FR self-authored]
  static const releases = Msg('Releases', 'Communiqués'); // [FR self-authored]
  static const noContent = Msg(
    'No content yet. Draft a post, an ad, an article or a brief.',
    'Aucun contenu pour l’instant. Rédigez une publication, une annonce, un article ou une note.',
  ); // [FR self-authored]
  static const noReleases = Msg(
    'No releases yet. Write one in both languages.',
    'Aucun communiqué pour l’instant. Rédigez-en un dans les deux langues.',
  ); // [FR self-authored]
  static const newContent = Msg('New content', 'Nouveau contenu'); // [FR self-authored]
  static const newRelease = Msg('New release', 'Nouveau communiqué'); // [FR self-authored]
  static const titleEn = Msg('Title (English)', 'Titre (anglais)'); // [FR self-authored]
  static const titleFr = Msg('Title (French)', 'Titre (français)'); // [FR self-authored]
  static const bodyEn = Msg('Text (English)', 'Texte (anglais)'); // [FR self-authored]
  static const bodyFr = Msg('Text (French)', 'Texte (français)'); // [FR self-authored]
  static const headlineEn = Msg('Headline (English)', 'Titre (anglais)'); // [FR self-authored]
  static const headlineFr = Msg('Headline (French)', 'Titre (français)'); // [FR self-authored]
  static const kind = Msg('Kind', 'Type'); // [FR self-authored]
  static const channel = Msg('Where it goes', 'Où il paraît'); // [FR self-authored]
  static const status = Msg('Status', 'Statut'); // [FR self-authored]
  static const scheduledFor = Msg('Scheduled for', 'Prévu le'); // [FR self-authored]
  static const publishedUrl = Msg(
    'Where it went out (address)',
    'Où il est paru (adresse)',
  ); // [FR self-authored]
  static const slug = Msg(
    'Newsroom address',
    'Adresse dans la salle de presse',
  ); // [FR self-authored]
  static const kinds = {
    'post': Msg('Post', 'Publication'), // [FR self-authored]
    'ad': Msg('Ad', 'Annonce'), // [FR self-authored]
    'article': Msg('Article', 'Article'), // [FR self-authored]
    'brief': Msg('Brief', 'Note'), // [FR self-authored]
  };
  static const statuses = {
    'draft': Msg('Draft', 'Brouillon'), // [FR self-authored]
    'scheduled': Msg('Scheduled', 'Prévu'), // [FR self-authored]
    'published': Msg('Published', 'Publié'), // [FR self-authored]
    'newsroom': Msg('In the newsroom', 'Dans la salle de presse'), // [FR self-authored]
  };
  static const publish = Msg(
    'Publish to the newsroom',
    'Publier dans la salle de presse',
  ); // [FR self-authored]
  static const publishAsk = Msg(
    'Publish this release?',
    'Publier ce communiqué?',
  ); // [FR self-authored]
  static const publishBody = Msg(
    // [FR self-authored]
    'It appears in your public newsroom, in English and French, for anyone to read.',
    'Il paraît dans votre salle de presse publique, en anglais et en français, et tout le monde peut le lire.',
  );
  static const unpublish = Msg(
    'Take it out of the newsroom',
    'Retirer de la salle de presse',
  ); // [FR self-authored]
  static const published = Msg(
    'Published to the newsroom',
    'Publié dans la salle de presse',
  ); // [FR self-authored]
}

/// Media: outlets, contacts and pitches.
abstract final class PressMedia {
  static const contacts = Msg('Contacts', 'Contacts'); // [FR self-authored]
  static const outlets = Msg('Outlets', 'Médias'); // [FR self-authored]
  static const pitches = Msg('Pitches', 'Propositions'); // [FR self-authored]
  static const noContacts = Msg(
    'No contacts yet.',
    'Aucun contact pour l’instant.',
  ); // [FR self-authored]
  static const noOutlets = Msg(
    'No outlets yet.',
    'Aucun média pour l’instant.',
  ); // [FR self-authored]
  static const noPitches = Msg(
    'No pitches yet. Draft one to a contact; you send it from your own mail.',
    'Aucune proposition pour l’instant. Rédigez-en une pour un contact; vous l’envoyez de votre propre courriel.',
  ); // [FR self-authored]
  static const newContact = Msg('New contact', 'Nouveau contact'); // [FR self-authored]
  static const newOutlet = Msg('New outlet', 'Nouveau média'); // [FR self-authored]
  static const newPitch = Msg('New pitch', 'Nouvelle proposition'); // [FR self-authored]
  static const name = Msg('Name', 'Nom'); // [FR self-authored]
  static const beat = Msg('Beat', 'Domaine couvert'); // [FR self-authored]
  static const email = Msg('Email', 'Courriel'); // [FR self-authored]
  static const note = Msg('Note', 'Note'); // [FR self-authored]
  static const outlet = Msg('Outlet', 'Média'); // [FR self-authored]
  static const website = Msg('Website', 'Site Web'); // [FR self-authored]
  static const contact = Msg('Contact', 'Contact'); // [FR self-authored]
  static const subjectEn = Msg('Subject (English)', 'Objet (anglais)'); // [FR self-authored]
  static const subjectFr = Msg('Subject (French)', 'Objet (français)'); // [FR self-authored]
  static const followUp = Msg('Follow up on', 'Relancer le'); // [FR self-authored]
  static const openInMail = Msg(
    'Open in my mail',
    'Ouvrir dans mon courriel',
  ); // [FR self-authored]
  static const markSent = Msg('I sent it', 'Je l’ai envoyée'); // [FR self-authored]
  static const outcome = Msg('What came of it', 'Résultat'); // [FR self-authored]
  static const statuses = {
    'drafted': Msg('Drafted', 'Rédigée'), // [FR self-authored]
    'sent': Msg('Sent', 'Envoyée'), // [FR self-authored]
    'replied': Msg('Replied', 'Réponse reçue'), // [FR self-authored]
    'coverage': Msg('Coverage', 'Retombée'), // [FR self-authored]
    'declined': Msg('Declined', 'Refusée'), // [FR self-authored]
    'none': Msg('No reply', 'Sans réponse'), // [FR self-authored]
  };
  static const kinds = {
    'print': Msg('Print', 'Imprimé'), // [FR self-authored]
    'broadcast': Msg('Broadcast', 'Radio et télé'), // [FR self-authored]
    'online': Msg('Online', 'En ligne'), // [FR self-authored]
    'podcast': Msg('Podcast', 'Balado'), // [FR self-authored]
    'newsletter': Msg('Newsletter', 'Infolettre'), // [FR self-authored]
    'other': Msg('Other', 'Autre'), // [FR self-authored]
  };
}

/// Signal: coverage.
abstract final class PressSignal {
  static const coverage = Msg('Coverage', 'Retombées'); // [FR self-authored]
  static const noCoverage = Msg(
    'No coverage logged yet. Paste a link when your organization gets coverage.',
    'Aucune retombée consignée pour l’instant. Collez un lien quand on parle de votre organisation.',
  ); // [FR self-authored]
  static const newMention = Msg('Log coverage', 'Consigner une retombée'); // [FR self-authored]
  static const headline = Msg('Headline', 'Titre'); // [FR self-authored]
  static const source = Msg('Where it appeared', 'Où elle est parue'); // [FR self-authored]
  static const url = Msg('Address (link)', 'Adresse (lien)'); // [FR self-authored]
  static const tone = Msg('Tone', 'Ton'); // [FR self-authored]
  static const publishedOn = Msg('Published on', 'Paru le'); // [FR self-authored]
  static const tones = {
    'positive': Msg('Positive', 'Positif'), // [FR self-authored]
    'neutral': Msg('Neutral', 'Neutre'), // [FR self-authored]
    'negative': Msg('Negative', 'Négatif'), // [FR self-authored]
  };
}

/// The core's refusals, by code.
abstract final class PressRules {
  static const codes = {
    'blank_name': Msg('A name is needed.', 'Un nom est requis.'), // [FR self-authored]
    'blank_title': Msg(
      'A title is needed in at least one language.',
      'Un titre est requis dans au moins une langue.',
    ), // [FR self-authored]
    'blank_subject': Msg(
      'A subject is needed in at least one language.',
      'Un objet est requis dans au moins une langue.',
    ), // [FR self-authored]
    'too_long': Msg('That’s too long.', 'C’est trop long.'), // [FR self-authored]
    'bad_status': Msg(
      'That move isn’t allowed from where it is.',
      'Ce changement n’est pas permis à cette étape.',
    ), // [FR self-authored]
    'bad_amount': Msg(
      'Enter an amount like 1500 or 1500.50.',
      'Entrez un montant comme 1500 ou 1500,50.',
    ), // [FR self-authored]
    'bad_date': Msg(
      'Enter a date like 2026-12-01.',
      'Entrez une date comme 2026-12-01.',
    ), // [FR self-authored]
    'ends_before_start': Msg(
      'It ends before it starts.',
      'La fin est avant le début.',
    ), // [FR self-authored]
    'no_time': Msg(
      'A scheduled item needs a date and time.',
      'Un élément prévu exige une date et une heure.',
    ), // [FR self-authored]
    'no_address': Msg(
      'A published item needs the link where it appeared.',
      'Un élément publié exige le lien où il a paru.',
    ), // [FR self-authored]
    'bad_url': Msg(
      'Enter a full web address (https://…).',
      'Entrez une adresse Web complète (https://…).',
    ), // [FR self-authored]
    'bad_email': Msg('Enter a valid email.', 'Entrez un courriel valide.'), // [FR self-authored]
    'bad_role': Msg('Choose a role.', 'Choisissez un rôle.'), // [FR self-authored]
    'already_member': Msg(
      'That address is already on the team.',
      'Cette adresse fait déjà partie de l’équipe.',
    ), // [FR self-authored]
    'not_found': Msg(
      'That record is no longer there.',
      'Ce dossier n’y est plus.',
    ), // [FR self-authored]
    'not_conflicted': Msg(
      'That conflict was already resolved.',
      'Ce conflit a déjà été résolu.',
    ), // [FR self-authored]
    'wrong_name': Msg(
      'Type the organization’s exact name.',
      'Tapez le nom exact de l’organisation.',
    ), // [FR self-authored]
    'organization_closing': Msg(
      'This organization is closing, so no new work can be changed in it.',
      'Cette organisation se ferme : aucun nouveau travail ne peut y être changé.',
    ), // [FR self-authored]
    'already_closing': Msg(
      'It is already closing.',
      'Elle est déjà en fermeture.',
    ), // [FR self-authored]
    'not_closing': Msg('It is not closing.', 'Elle n’est pas en fermeture.'), // [FR self-authored]
    'too_late': Msg(
      'Its purge day has passed; it can no longer be kept.',
      'Son jour de purge est passé : elle ne peut plus être conservée.',
    ), // [FR self-authored]
    'bad_slug': Msg(
      'The newsroom address needs letters or numbers.',
      'L’adresse dans la salle de presse doit contenir des lettres ou des chiffres.',
    ), // [FR self-authored]
    'slug_taken': Msg(
      'Another release already has that newsroom address.',
      'Un autre communiqué a déjà cette adresse.',
    ), // [FR self-authored]
    'duplicate': Msg('That’s already on the desk.', 'C’est déjà au bureau.'), // [FR self-authored]
    'published': Msg(
      'Take it out of the newsroom before changing it.',
      'Retirez-le de la salle de presse avant de le modifier.',
    ), // [FR self-authored]
    'not_bilingual': Msg(
      // [FR self-authored]
      'The newsroom needs the headline and text in both English and French.',
      'La salle de presse exige le titre et le texte en anglais et en français.',
    ),
    'no_contact': Msg(
      'Choose a contact first.',
      'Choisissez d’abord un contact.',
    ), // [FR self-authored]
    'no_email': Msg(
      'That contact has no email yet.',
      'Ce contact n’a pas encore de courriel.',
    ), // [FR self-authored]
    'already_sent': Msg(
      'Already marked sent.',
      'Déjà marquée comme envoyée.',
    ), // [FR self-authored]
    'not_sent': Msg(
      'Mark it sent first.',
      'Marquez-la d’abord comme envoyée.',
    ), // [FR self-authored]
    'last_owner': PressCommon.lastOwner,
    'not_allowed': Msg(
      'Only owners and admins can do that.',
      'Seuls les propriétaires et les administrateurs peuvent le faire.',
    ), // [FR self-authored]
    'sent_kept': Msg(
      'A sent pitch stays on the record.',
      'Une proposition envoyée reste au dossier.',
    ), // [FR self-authored]
    'blank_keyword': Msg('Enter a keyword.', 'Entrez un mot-clé.'), // [FR self-authored]
    'blank_prompt': Msg(
      'Enter the question to track.',
      'Entrez la question à suivre.',
    ), // [FR self-authored]
    'bad_position': Msg('A rank is from 1 to 100.', 'Un rang va de 1 à 100.'), // [FR self-authored]
    'no_file': Msg(
      // [FR self-authored]
      'A logo or photo needs its file before the newsroom can show it.',
      'Un logo ou une photo doit avoir son fichier avant que la salle de presse puisse l’afficher.',
    ),
    'empty_file': Msg('The file is empty.', 'Le fichier est vide.'), // [FR self-authored]
    'file_too_large': Msg(
      'The file is over 5 MB.',
      'Le fichier dépasse 5 Mo.',
    ), // [FR self-authored]
    'unsupported_file': Msg(
      'That file is not the kind this press-kit item needs.',
      'Ce fichier n’est pas du type requis pour cet élément du dossier de presse.',
    ), // [FR self-authored]
    'pending_sync': Msg(
      'Sync the press-kit item first, then add its file.',
      'Synchronisez d’abord l’élément du dossier de presse, puis ajoutez son fichier.',
    ), // [FR self-authored]
  };
}
