part of '../../ops.dart';

/// Companies (`crm_companies`).
abstract final class OpsCompanies {
  static const title = Msg('Companies', 'Entreprises'); // [FR self-authored]
  static const newOne = Msg('New company', 'Nouvelle entreprise'); // [FR self-authored]
  static const empty = Msg(
    'No companies yet.',
    'Aucune entreprise pour l’instant.',
  ); // [FR self-authored]
  static const name = Msg('Name', 'Nom'); // [FR self-authored]
  static const domain = Msg('Web domain', 'Domaine Web'); // [FR self-authored]
  static const kind = Msg('Kind', 'Type'); // [FR self-authored]
  static const kinds = {
    'prospect': Msg('Prospect', 'Prospect'), // [FR self-authored]
    'customer': Msg('Customer', 'Client'), // [FR self-authored]
    'partner': Msg('Partner', 'Partenaire'), // [FR self-authored]
    'vendor': Msg('Vendor', 'Fournisseur'), // [FR self-authored]
  };
}

/// Contacts (`crm_contacts`), with merges.
abstract final class OpsContacts {
  static const title = Msg('Contacts', 'Contacts'); // [FR self-authored]
  static const newOne = Msg('New contact', 'Nouveau contact'); // [FR self-authored]
  static const empty = Msg(
    'No contacts yet.',
    'Aucun contact pour l’instant.',
  ); // [FR self-authored]
  static const name = Msg('Name', 'Nom'); // [FR self-authored]
  static const email = Msg('Email', 'Courriel'); // [FR self-authored]
  static const phone = Msg('Phone', 'Téléphone'); // [FR self-authored]
  static const jobTitle = Msg('Title', 'Fonction'); // [FR self-authored]
  static const company = Msg('Company', 'Entreprise'); // [FR self-authored]
  static const merge = Msg(
    'Merge into another contact',
    'Fusionner avec un autre contact',
  ); // [FR self-authored]
  static const mergeInto = Msg('The contact to keep', 'Le contact à garder'); // [FR self-authored]
  static const mergeAsk = Msg(
    'Merge {from} into {into}?',
    'Fusionner {from} avec {into}?',
  ); // [FR self-authored]
  static const mergeBody = Msg(
    // [FR self-authored]
    'Its activities move to the contact you keep. Nothing is deleted: the merged contact stays in the history.',
    'Ses activités passent au contact gardé. Rien n’est supprimé : le contact fusionné reste dans l’historique.',
  );
  static const mergeAction = Msg('Merge', 'Fusionner'); // [FR self-authored]
  static const merged = Msg('Merged.', 'Fusion effectuée.'); // [FR self-authored]
}

/// Opportunities (`crm_opportunities`): the pipeline.
abstract final class OpsOpportunities {
  static const title = Msg('Pipeline', 'Occasions'); // [FR self-authored]
  static const newOne = Msg('New opportunity', 'Nouvelle occasion'); // [FR self-authored]
  static const empty = Msg(
    'No opportunities yet.',
    'Aucune occasion pour l’instant.',
  ); // [FR self-authored]
  static const noneAtStage = Msg(
    'None at this stage.',
    'Aucune à cette étape.',
  ); // [FR self-authored]
  static const name = Msg('What it is', 'Objet'); // [FR self-authored]
  static const company = Msg('Company', 'Entreprise'); // [FR self-authored]
  static const needsCompany = Msg(
    'An opportunity is pursued with a company: add one first.',
    'Une occasion se poursuit avec une entreprise : ajoutez-en une d’abord.',
  ); // [FR self-authored]
  static const stage = Msg('Stage', 'Étape'); // [FR self-authored]
  static const stages = {
    'lead': Msg('Lead', 'Piste'), // [FR self-authored]
    'qualified': Msg('Qualified', 'Qualifiée'), // [FR self-authored]
    'proposal': Msg('Proposal', 'Proposition'), // [FR self-authored]
    'won': Msg('Won', 'Gagnée'), // [FR self-authored]
    'lost': Msg('Lost', 'Perdue'), // [FR self-authored]
  };
  static const value = Msg('Value', 'Valeur'); // [FR self-authored]
  static const expectedClose = Msg('Expected to close', 'Conclusion prévue'); // [FR self-authored]
  static const owner = Msg('Owner', 'Responsable'); // [FR self-authored]
  static const lostReason = Msg(
    'Why it was lost',
    'Pourquoi elle a été perdue',
  ); // [FR self-authored]
  static const closedOn = Msg('Closed {day}', 'Conclue le {day}'); // [FR self-authored]
  static const closedNote = Msg(
    'Won and lost stay as they are; pursuing it again is a new opportunity.',
    'Gagnée ou perdue, elle reste ainsi; la reprendre est une nouvelle occasion.',
  ); // [FR self-authored]
}

/// Activities (`crm_activities`): what happened.
abstract final class OpsActivities {
  static const title = Msg('Activities', 'Activités'); // [FR self-authored]
  static const newOne = Msg('Log an activity', 'Consigner une activité'); // [FR self-authored]
  static const empty = Msg(
    'Nothing logged yet.',
    'Rien de consigné pour l’instant.',
  ); // [FR self-authored]
  static const kind = Msg('Kind', 'Type'); // [FR self-authored]
  static const kinds = {
    'note': Msg('Note', 'Note'), // [FR self-authored]
    'call': Msg('Call', 'Appel'), // [FR self-authored]
    'meeting': Msg('Meeting', 'Rencontre'), // [FR self-authored]
    'email': Msg('Email', 'Courriel'), // [FR self-authored]
  };
  static const bodyEn = Msg(
    'What happened (English)',
    'Ce qui s’est passé (anglais)',
  ); // [FR self-authored]
  static const bodyFr = Msg(
    'What happened (French)',
    'Ce qui s’est passé (français)',
  ); // [FR self-authored]
  static const when = Msg('When', 'Quand'); // [FR self-authored]
  static const whenNote = Msg(
    'Leave blank for now.',
    'Laissez vide pour maintenant.',
  ); // [FR self-authored]
  static const contact = Msg('With the contact', 'Avec le contact'); // [FR self-authored]
  static const company = Msg('With the company', 'Avec l’entreprise'); // [FR self-authored]
  static const opportunity = Msg(
    'About the opportunity',
    'Au sujet de l’occasion',
  ); // [FR self-authored]
}

/// Correspondence: drafts handed to the member's own mail, and the log.
abstract final class OpsComms {
  static const drafts = Msg('Drafts', 'Brouillons'); // [FR self-authored]
  static const newDraft = Msg('New draft', 'Nouveau brouillon'); // [FR self-authored]
  static const noDrafts = Msg(
    'No drafts yet.',
    'Aucun brouillon pour l’instant.',
  ); // [FR self-authored]
  static const log = Msg('Correspondence log', 'Registre de correspondance'); // [FR self-authored]
  static const newLog = Msg(
    'Log correspondence',
    'Consigner une correspondance',
  ); // [FR self-authored]
  static const noLog = Msg(
    'No correspondence logged yet.',
    'Aucune correspondance consignée pour l’instant.',
  ); // [FR self-authored]
  static const channel = Msg('Channel', 'Moyen'); // [FR self-authored]
  static const channels = {
    'email': Msg('Email', 'Courriel'), // [FR self-authored]
    'letter': Msg('Letter', 'Lettre'), // [FR self-authored]
    'message': Msg('Message', 'Message'), // [FR self-authored]
    'call': Msg('Call', 'Appel'), // [FR self-authored]
    'other': Msg('Other', 'Autre'), // [FR self-authored]
  };
  static const subject = Msg('Subject', 'Objet'); // [FR self-authored]
  static const bodyEn = Msg('Text (English)', 'Texte (anglais)'); // [FR self-authored]
  static const bodyFr = Msg('Text (French)', 'Texte (français)'); // [FR self-authored]
  static const status = Msg('Status', 'Statut'); // [FR self-authored]
  static const statuses = {
    'draft': Msg('Draft', 'Brouillon'), // [FR self-authored]
    'approved': Msg('Approved', 'Approuvé'), // [FR self-authored]
    'sent_recorded': Msg('Recorded as sent', 'Consigné comme envoyé'), // [FR self-authored]
    'dismissed': Msg('Dismissed', 'Écarté'), // [FR self-authored]
  };
  static const to = Msg('To (email)', 'À (courriel)'); // [FR self-authored]
  static const toNote = Msg(
    'Leave blank to choose the recipient in your mail app.',
    'Laissez vide pour choisir le destinataire dans votre messagerie.',
  ); // [FR self-authored]
  static const openMail = Msg('Open in my mail', 'Ouvrir dans ma messagerie'); // [FR self-authored]
  static const iSentIt = Msg('I sent it', 'Je l’ai envoyé'); // [FR self-authored]
  static const sentAsk = Msg(
    'Record that it went out?',
    'Consigner son envoi?',
  ); // [FR self-authored]
  static const sentBody = Msg(
    // [FR self-authored]
    'You’re recording that you sent it yourself. Ops sends nothing; once recorded, the draft no longer changes.',
    'Vous consignez que vous l’avez envoyé vous-même. Opérations n’envoie rien; une fois consigné, le brouillon ne change plus.',
  );
  static const sentOn = Msg(
    'Recorded as sent {when}',
    'Consigné comme envoyé le {when}',
  ); // [FR self-authored]
  static const neverSends = Msg(
    'Ops drafts and logs; your own mail sends.',
    'Opérations rédige et consigne; c’est votre messagerie qui envoie.',
  ); // [FR self-authored]
  static const direction = Msg('Direction', 'Sens'); // [FR self-authored]
  static const directions = {
    'inbound': Msg('Received', 'Reçue'), // [FR self-authored]
    'outbound': Msg('Sent', 'Envoyée'), // [FR self-authored]
  };
  static const counterparty = Msg('With', 'Avec'); // [FR self-authored]
  static const summaryEn = Msg(
    'What it said (English)',
    'Ce qu’elle disait (anglais)',
  ); // [FR self-authored]
  static const summaryFr = Msg(
    'What it said (French)',
    'Ce qu’elle disait (français)',
  ); // [FR self-authored]
  static const when = Msg('When', 'Quand'); // [FR self-authored]
}
