part of '../../ops.dart';

/// Documents (`documents`), their versions and links.
abstract final class OpsDocuments {
  static const title = Msg('Documents', 'Documents'); // [FR self-authored]
  static const newOne = Msg('New document', 'Nouveau document'); // [FR self-authored]
  static const empty = Msg(
    'No documents yet.',
    'Aucun document pour l’instant.',
  ); // [FR self-authored]
  static const name = Msg('Title', 'Titre'); // [FR self-authored]
  static const folder = Msg(
    'Folder (/contracts/2026)',
    'Dossier (/contrats/2026)',
  ); // [FR self-authored]
  static const tags = Msg(
    'Tags, separated by commas',
    'Étiquettes, séparées par des virgules',
  ); // [FR self-authored]
  static const kind = Msg('What kind of document', 'Type de document'); // [FR self-authored]
  static const status = Msg('Status', 'Statut'); // [FR self-authored]
  static const statuses = {
    'draft': Msg('Draft', 'Brouillon'), // [FR self-authored]
    'active': Msg('In force', 'En vigueur'), // [FR self-authored]
    'archived': Msg('Archived', 'Archivé'), // [FR self-authored]
  };
  static const versions = Msg('Versions', 'Versions'); // [FR self-authored]
  static const noVersions = Msg(
    'No versions yet. A document is in force only once it has one.',
    'Aucune version pour l’instant. Un document n’est en vigueur qu’une fois qu’il en a une.',
  ); // [FR self-authored]
  static const saveFirst = Msg(
    'Save the document, then add its first version.',
    'Enregistrez le document, puis ajoutez sa première version.',
  ); // [FR self-authored]
  static const version = Msg('Version {n}', 'Version {n}'); // [FR self-authored]
  static const current = Msg('Current', 'Actuelle'); // [FR self-authored]
  static const newVersion = Msg('Add a version', 'Ajouter une version'); // [FR self-authored]
  static const content = Msg('Text', 'Texte'); // [FR self-authored]
  static const path = Msg(
    'File location (leave blank to keep it in Ops)',
    'Emplacement du fichier (laissez vide pour le garder dans Opérations)',
  ); // [FR self-authored]
  static const versionNote = Msg(
    'A version is never changed; a new one is added.',
    'Une version ne change jamais; on en ajoute une nouvelle.',
  ); // [FR self-authored]
  static const versionAdded = Msg('Version added.', 'Version ajoutée.'); // [FR self-authored]
  static const duplicates = Msg(
    'Possible duplicate: the same text as {titles}.',
    'Doublon possible : le même texte que {titles}.',
  ); // [FR self-authored]
  static const links = Msg('Linked to', 'Lié à'); // [FR self-authored]
  static const noLinks = Msg(
    'Not linked to any record.',
    'Lié à aucun dossier.',
  ); // [FR self-authored]
  static const link = Msg('Link to a record', 'Lier à un dossier'); // [FR self-authored]
  static const linkType = Msg('Kind of record', 'Type de dossier'); // [FR self-authored]
  static const linkRecord = Msg('Record', 'Dossier'); // [FR self-authored]
  static const linked = Msg('Linked.', 'Lien créé.'); // [FR self-authored]
  static const unlink = Msg('Remove the link', 'Retirer le lien'); // [FR self-authored]
  static const documentsHere = Msg('Documents', 'Documents'); // [FR self-authored]
  static const noDocumentsHere = Msg(
    'No document is linked here. Link one from Records.',
    'Aucun document n’est lié ici. Liez-en un depuis Dossiers.',
  ); // [FR self-authored]
}

/// Knowledge entries (`knowledge_entries`): SOPs, references, notes.
abstract final class OpsKnowledge {
  static const title = Msg('Knowledge', 'Connaissances'); // [FR self-authored]
  static const newOne = Msg('New entry', 'Nouvelle fiche'); // [FR self-authored]
  static const empty = Msg('No entries yet.', 'Aucune fiche pour l’instant.'); // [FR self-authored]
  static const name = Msg('Title', 'Titre'); // [FR self-authored]
  static const kind = Msg('Kind', 'Type'); // [FR self-authored]
  static const kinds = {
    'sop': Msg('Procedure', 'Procédure'), // [FR self-authored]
    'reference': Msg('Reference', 'Référence'), // [FR self-authored]
    'note': Msg('Note', 'Note'), // [FR self-authored]
  };
  static const bodyEn = Msg('Text (English)', 'Texte (anglais)'); // [FR self-authored]
  static const bodyFr = Msg('Text (French)', 'Texte (français)'); // [FR self-authored]
  static const tags = Msg(
    'Tags, separated by commas',
    'Étiquettes, séparées par des virgules',
  ); // [FR self-authored]
  static const status = Msg('Status', 'Statut'); // [FR self-authored]
  static const statuses = {
    'draft': Msg('Draft', 'Brouillon'), // [FR self-authored]
    'active': Msg('In use', 'En usage'), // [FR self-authored]
    'archived': Msg('Archived', 'Archivée'), // [FR self-authored]
  };
  static const reviewed = Msg('Reviewed {day}', 'Révisée le {day}'); // [FR self-authored]
  static const neverReviewed = Msg('Never reviewed', 'Jamais révisée'); // [FR self-authored]
  static const markReviewed = Msg('I reviewed it', 'Je l’ai révisée'); // [FR self-authored]
  static const markedReviewed = Msg(
    'Marked reviewed.',
    'Marquée comme révisée.',
  ); // [FR self-authored]
}

/// The organization's tables, in words: what an approval is about, or
/// what a document is linked to.
abstract final class OpsTables {
  static const names = {
    'crm_companies': Msg('Company', 'Entreprise'), // [FR self-authored]
    'crm_contacts': Msg('Contact', 'Contact'), // [FR self-authored]
    'crm_opportunities': Msg('Opportunity', 'Occasion'), // [FR self-authored]
    'comms_drafts': Msg(
      'Correspondence draft',
      'Brouillon de correspondance',
    ), // [FR self-authored]
    'comms_log': Msg('Logged correspondence', 'Correspondance consignée'), // [FR self-authored]
    'tasks': Msg('Task', 'Tâche'), // [FR self-authored]
    'plans': Msg('Plan', 'Plan'), // [FR self-authored]
    'workflows': Msg('Workflow', 'Flux de travail'), // [FR self-authored]
    'approvals': Msg('Approval', 'Approbation'), // [FR self-authored]
    'documents': Msg('Document', 'Document'), // [FR self-authored]
    'knowledge_entries': Msg('Knowledge entry', 'Fiche de connaissances'), // [FR self-authored]
    'finance_entities': Msg('Entity', 'Entité'), // [FR self-authored]
    'finance_parties': Msg('Party', 'Partie'), // [FR self-authored]
    'finance_accounts': Msg('Account', 'Compte'), // [FR self-authored]
    'finance_movements': Msg('Movement', 'Mouvement'), // [FR self-authored]
    'finance_deals': Msg('Deal', 'Transaction'), // [FR self-authored]
    'finance_commitments': Msg('Commitment', 'Engagement'), // [FR self-authored]
    'finance_capital_calls': Msg('Capital call', 'Appel de capital'), // [FR self-authored]
    'finance_holdings': Msg('Holding', 'Placement'), // [FR self-authored]
    'finance_decisions': Msg(
      'Decision journal entry',
      'Entrée du journal des décisions',
    ), // [FR self-authored]
    'gov_records': Msg(
      'Minute book record',
      'Pièce du registre des procès-verbaux',
    ), // [FR self-authored]
    'gov_decisions': Msg('Governance decision', 'Décision de gouvernance'), // [FR self-authored]
    'gov_officers': Msg('Director or officer', 'Administrateur ou dirigeant'), // [FR self-authored]
    'gov_shareholders': Msg('Shareholder', 'Actionnaire'), // [FR self-authored]
    'gov_filings': Msg('Filing', 'Déclaration'), // [FR self-authored]
  };
}
