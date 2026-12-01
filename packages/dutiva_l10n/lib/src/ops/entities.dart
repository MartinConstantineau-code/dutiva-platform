part of '../../ops.dart';

/// The registry (`finance_entities`): reached by finance or governance.
abstract final class OpsEntities {
  static const title = Msg('Registry', 'Registre'); // [FR self-authored]
  static const intro = Msg(
    // [FR self-authored]
    'Each entity’s finance and governance records. Ops keeps the record; your books stay where they are.',
    'Les dossiers de finances et de gouvernance de chaque entité. Opérations tient le dossier; vos livres restent où ils sont.',
  );
  static const newOne = Msg('New entity', 'Nouvelle entité'); // [FR self-authored]
  static const empty = Msg(
    'No entities yet.',
    'Aucune entité pour l’instant.',
  ); // [FR self-authored]
  static const legalName = Msg('Legal name', 'Dénomination'); // [FR self-authored]
  static const legalForm = Msg('Legal form', 'Forme juridique'); // [FR self-authored]
  static const forms = {
    'corp': Msg('Corporation', 'Société par actions'), // [FR self-authored]
    'trust': Msg('Trust', 'Fiducie'), // [FR self-authored]
    'partnership': Msg('Partnership', 'Société de personnes'), // [FR self-authored]
    'other': Msg('Other', 'Autre'), // [FR self-authored]
  };
  static const jurisdiction = Msg('Jurisdiction', 'Compétence'); // [FR self-authored]
  static const parent = Msg('Held by', 'Détenue par'); // [FR self-authored]
  static const ownership = Msg(
    'Share the parent holds (0 to 100)',
    'Part détenue par la société mère (0 à 100)',
  ); // [FR self-authored]
  static const heldBy = Msg(
    '{pct} held by {parent}',
    '{pct} détenue par {parent}',
  ); // [FR self-authored]
  static const details = Msg('Details', 'Détails'); // [FR self-authored]
  static const finance = Msg('Finance', 'Finances'); // [FR self-authored]
  static const governance = Msg('Governance', 'Gouvernance'); // [FR self-authored]
}

/// Parties (`finance_parties`): counterparties, investors, lenders, vendors.
abstract final class OpsParties {
  static const title = Msg('Parties', 'Parties'); // [FR self-authored]
  static const newOne = Msg('New party', 'Nouvelle partie'); // [FR self-authored]
  static const empty = Msg(
    'No parties yet.',
    'Aucune partie pour l’instant.',
  ); // [FR self-authored]
  static const needsParty = Msg(
    'Add a party first.',
    'Ajoutez d’abord une partie.',
  ); // [FR self-authored]
  static const name = Msg('Name', 'Nom'); // [FR self-authored]
  static const type = Msg('Type', 'Type'); // [FR self-authored]
  static const types = {
    'contact': Msg('Person', 'Personne'), // [FR self-authored]
    'company': Msg('Company', 'Entreprise'), // [FR self-authored]
    'investor': Msg('Investor', 'Investisseur'), // [FR self-authored]
    'lender': Msg('Lender', 'Prêteur'), // [FR self-authored]
    'vendor': Msg('Vendor', 'Fournisseur'), // [FR self-authored]
  };
  static const contactName = Msg('Who to reach', 'Personne-ressource'); // [FR self-authored]
  static const contactEmail = Msg('Their email', 'Son courriel'); // [FR self-authored]
  static const contactPhone = Msg('Their phone', 'Son téléphone'); // [FR self-authored]
  static const crmCompany = Msg(
    'The same company in Relationships',
    'La même entreprise dans Relations',
  ); // [FR self-authored]
}

/// Accounts (`finance_accounts`) and their movements.
abstract final class OpsAccounts {
  static const title = Msg('Accounts', 'Comptes'); // [FR self-authored]
  static const newOne = Msg('New account', 'Nouveau compte'); // [FR self-authored]
  static const empty = Msg(
    'No accounts yet.',
    'Aucun compte pour l’instant.',
  ); // [FR self-authored]
  static const name = Msg('Name', 'Nom'); // [FR self-authored]
  static const kind = Msg('Kind', 'Type'); // [FR self-authored]
  static const kinds = {
    'bank': Msg('Bank', 'Banque'), // [FR self-authored]
    'credit': Msg('Credit', 'Crédit'), // [FR self-authored]
    'investment': Msg('Investment', 'Placement'), // [FR self-authored]
    'cash': Msg('Cash', 'Encaisse'), // [FR self-authored]
  };
  static const institution = Msg('Held at', 'Détenu chez'); // [FR self-authored]
  static const balance = Msg('Recorded balance', 'Solde consigné'); // [FR self-authored]
  static const balanceNote = Msg(
    // [FR self-authored]
    'The sum of the movements recorded here, not a bank statement.',
    'La somme des mouvements consignés ici, pas un relevé bancaire.',
  );
  static const movements = Msg('Movements', 'Mouvements'); // [FR self-authored]
  static const noMovements = Msg(
    'No movements recorded yet.',
    'Aucun mouvement consigné pour l’instant.',
  ); // [FR self-authored]
  static const newMovement = Msg(
    'Record a movement',
    'Consigner un mouvement',
  ); // [FR self-authored]
  static const saveFirst = Msg(
    'Save the account, then record its movements.',
    'Enregistrez le compte, puis consignez ses mouvements.',
  ); // [FR self-authored]
  static const amount = Msg(
    'Amount (negative for money out)',
    'Montant (négatif pour une sortie)',
  ); // [FR self-authored]
  static const movementKind = Msg('Kind', 'Type'); // [FR self-authored]
  static const movementKinds = {
    'deposit': Msg('Deposit', 'Dépôt'), // [FR self-authored]
    'withdrawal': Msg('Withdrawal', 'Retrait'), // [FR self-authored]
    'transfer': Msg('Transfer', 'Virement'), // [FR self-authored]
    'fee': Msg('Fee', 'Frais'), // [FR self-authored]
    'interest': Msg('Interest', 'Intérêts'), // [FR self-authored]
    'contribution': Msg('Contribution', 'Apport'), // [FR self-authored]
    'distribution': Msg('Distribution', 'Distribution'), // [FR self-authored]
    'other': Msg('Other', 'Autre'), // [FR self-authored]
  };
  static const booked = Msg(
    'Booked on (leave blank for today)',
    'Inscrit le (laissez vide pour aujourd’hui)',
  ); // [FR self-authored]
  static const memo = Msg('Memo', 'Note'); // [FR self-authored]
}

/// Deals (`finance_deals`).
abstract final class OpsDeals {
  static const title = Msg('Deals', 'Transactions'); // [FR self-authored]
  static const newOne = Msg('New deal', 'Nouvelle transaction'); // [FR self-authored]
  static const empty = Msg(
    'No deals yet.',
    'Aucune transaction pour l’instant.',
  ); // [FR self-authored]
  static const name = Msg('What it is', 'Objet'); // [FR self-authored]
  static const kind = Msg('Kind', 'Type'); // [FR self-authored]
  static const kinds = {
    'acquisition': Msg('Acquisition', 'Acquisition'), // [FR self-authored]
    'investment': Msg('Investment', 'Investissement'), // [FR self-authored]
    'divestiture': Msg('Divestiture', 'Cession'), // [FR self-authored]
    'financing': Msg('Financing', 'Financement'), // [FR self-authored]
    'other': Msg('Other', 'Autre'), // [FR self-authored]
  };
  static const stage = Msg('Stage', 'Étape'); // [FR self-authored]
  static const stages = {
    'sourcing': Msg('Sourcing', 'Repérage'), // [FR self-authored]
    'diligence': Msg('Diligence', 'Vérification diligente'), // [FR self-authored]
    'negotiation': Msg('Negotiation', 'Négociation'), // [FR self-authored]
    'agreement': Msg('Agreement', 'Entente'), // [FR self-authored]
    'closed': Msg('Closed', 'Conclue'), // [FR self-authored]
    'passed': Msg('Dropped', 'Abandonnée'), // [FR self-authored]
  };
  static const counterparty = Msg('The other side', 'L’autre partie'); // [FR self-authored]
  static const value = Msg('Value', 'Valeur'); // [FR self-authored]
  static const target = Msg('Target close date', 'Conclusion visée'); // [FR self-authored]
  static const owner = Msg('Owner', 'Responsable'); // [FR self-authored]
  static const holding = Msg(
    'Holding created when it closed',
    'Placement issu de sa conclusion',
  ); // [FR self-authored]
  static const logDecision = Msg('Log a decision', 'Consigner une décision'); // [FR self-authored]
}

/// Commitments (`finance_commitments`) and capital calls.
abstract final class OpsCommitments {
  static const title = Msg('Commitments', 'Engagements'); // [FR self-authored]
  static const newOne = Msg('New commitment', 'Nouvel engagement'); // [FR self-authored]
  static const empty = Msg(
    'No commitments yet.',
    'Aucun engagement pour l’instant.',
  ); // [FR self-authored]
  static const party = Msg('Who committed', 'Qui s’est engagé'); // [FR self-authored]
  static const committed = Msg('Committed', 'Engagé'); // [FR self-authored]
  static const called = Msg('Received so far', 'Reçu jusqu’ici'); // [FR self-authored]
  static const calledLine = Msg(
    '{called} of {committed} received',
    '{called} reçus sur {committed}',
  ); // [FR self-authored]
  static const calledNote = Msg(
    'Calculated from the calls received; you don’t enter it.',
    'Calculé à partir des appels reçus; vous ne le saisissez pas.',
  ); // [FR self-authored]
  static const nextCall = Msg('Next call', 'Prochain appel'); // [FR self-authored]
  static const calls = Msg('Capital calls', 'Appels de capital'); // [FR self-authored]
  static const noCalls = Msg('No calls yet.', 'Aucun appel pour l’instant.'); // [FR self-authored]
  static const newCall = Msg('New call', 'Nouvel appel'); // [FR self-authored]
  static const saveFirst = Msg(
    'Save the commitment, then add its calls.',
    'Enregistrez l’engagement, puis ajoutez ses appels.',
  ); // [FR self-authored]
  static const amount = Msg('Amount', 'Montant'); // [FR self-authored]
  static const due = Msg('Due', 'Échéance'); // [FR self-authored]
  static const reference = Msg('Reference', 'Référence'); // [FR self-authored]
  static const received = Msg('Received on', 'Reçu le'); // [FR self-authored]
  static const receivedNote = Msg(
    'A received call needs the day it came in.',
    'Un appel reçu exige le jour de sa réception.',
  ); // [FR self-authored]
  static const status = Msg('Status', 'Statut'); // [FR self-authored]
  static const statuses = {
    'scheduled': Msg('Scheduled', 'Prévu'), // [FR self-authored]
    'notified': Msg('Notified', 'Avisé'), // [FR self-authored]
    'received': Msg('Received', 'Reçu'), // [FR self-authored]
    'cancelled': Msg('Cancelled', 'Annulé'), // [FR self-authored]
  };
}

/// Holdings (`finance_holdings`).
abstract final class OpsHoldings {
  static const title = Msg('Holdings', 'Placements'); // [FR self-authored]
  static const newOne = Msg('New holding', 'Nouveau placement'); // [FR self-authored]
  static const empty = Msg(
    'No holdings yet.',
    'Aucun placement pour l’instant.',
  ); // [FR self-authored]
  static const kind = Msg('Kind', 'Type'); // [FR self-authored]
  static const kinds = {
    'equity': Msg('Equity', 'Capitaux propres'), // [FR self-authored]
    'debt': Msg('Debt', 'Dette'), // [FR self-authored]
    'fund': Msg('Fund', 'Fonds'), // [FR self-authored]
    'property': Msg('Property', 'Bien'), // [FR self-authored]
    'other': Msg('Other', 'Autre'), // [FR self-authored]
  };
  static const party = Msg('Held in or with', 'Détenu dans ou auprès de'); // [FR self-authored]
  static const quantity = Msg('Units', 'Unités'); // [FR self-authored]
  static const cost = Msg('What it cost', 'Coût'); // [FR self-authored]
  static const value = Msg('What it’s worth', 'Valeur'); // [FR self-authored]
  static const asOf = Msg('Value as of', 'Valeur en date du'); // [FR self-authored]
  static const valueOn = Msg('{value} on {day}', '{value} le {day}'); // [FR self-authored]
  static const deal = Msg(
    'The deal that produced it',
    'La transaction d’origine',
  ); // [FR self-authored]
}

/// The decision journal (`finance_decisions`).
abstract final class OpsJournal {
  static const title = Msg('Decision journal', 'Journal des décisions'); // [FR self-authored]
  static const newOne = Msg('Log a decision', 'Consigner une décision'); // [FR self-authored]
  static const empty = Msg(
    'No decisions logged yet.',
    'Aucune décision consignée pour l’instant.',
  ); // [FR self-authored]
  static const name = Msg('What was decided', 'Ce qui a été décidé'); // [FR self-authored]
  static const bodyEn = Msg('Why (English)', 'Pourquoi (anglais)'); // [FR self-authored]
  static const bodyFr = Msg('Why (French)', 'Pourquoi (français)'); // [FR self-authored]
  static const decided = Msg(
    'Decided on (leave blank for today)',
    'Décidé le (laissez vide pour aujourd’hui)',
  ); // [FR self-authored]
  static const deal = Msg('About the deal', 'Au sujet de la transaction'); // [FR self-authored]
}

/// The minute book (`gov_records`) and its decisions (`gov_decisions`).
abstract final class OpsMinutes {
  static const title = Msg('Minute book', 'Registre des procès-verbaux'); // [FR self-authored]
  static const newOne = Msg('New record', 'Nouvelle pièce'); // [FR self-authored]
  static const empty = Msg(
    'Nothing in the minute book yet.',
    'Rien au registre pour l’instant.',
  ); // [FR self-authored]
  static const note = Msg(
    'A minute records what was decided; it certifies nothing.',
    'Un procès-verbal consigne ce qui a été décidé; il n’atteste rien.',
  ); // [FR self-authored]
  static const kind = Msg('Kind', 'Type'); // [FR self-authored]
  static const kinds = {
    'minutes': Msg('Minutes', 'Procès-verbal'), // [FR self-authored]
    'resolution': Msg('Resolution', 'Résolution'), // [FR self-authored]
    'register': Msg('Register', 'Registre'), // [FR self-authored]
    'filing': Msg('Filing', 'Déclaration'), // [FR self-authored]
  };
  static const name = Msg('Title', 'Titre'); // [FR self-authored]
  static const date = Msg(
    'Date (leave blank for today)',
    'Date (laissez vide pour aujourd’hui)',
  ); // [FR self-authored]
  static const document = Msg(
    'The document that holds it',
    'Le document qui le contient',
  ); // [FR self-authored]
  static const status = Msg('Status', 'Statut'); // [FR self-authored]
  static const statuses = {
    'draft': Msg('Draft', 'Brouillon'), // [FR self-authored]
    'final': Msg('Final', 'Définitif'), // [FR self-authored]
    'archived': Msg('Archived', 'Archivé'), // [FR self-authored]
  };
  static const decisions = Msg('Decisions', 'Décisions'); // [FR self-authored]
  static const noDecisions = Msg(
    'No decisions yet.',
    'Aucune décision pour l’instant.',
  ); // [FR self-authored]
  static const newDecision = Msg('New decision', 'Nouvelle décision'); // [FR self-authored]
  static const decision = Msg('What was decided', 'Ce qui a été décidé'); // [FR self-authored]
  static const decidedOn = Msg(
    'Decided on (leave blank for today)',
    'Décidée le (laissez vide pour aujourd’hui)',
  ); // [FR self-authored]
  static const resolutionEn = Msg(
    'Resolution (English)',
    'Résolution (anglais)',
  ); // [FR self-authored]
  static const resolutionFr = Msg(
    'Resolution (French)',
    'Résolution (français)',
  ); // [FR self-authored]
  static const record = Msg('Minuted in', 'Consignée dans'); // [FR self-authored]
}

/// Directors and officers (`gov_officers`).
abstract final class OpsOfficers {
  static const title = Msg(
    'Directors and officers',
    'Administrateurs et dirigeants',
  ); // [FR self-authored]
  static const newOne = Msg(
    'New director or officer',
    'Nouvel administrateur ou dirigeant',
  ); // [FR self-authored]
  static const empty = Msg(
    'No one recorded yet.',
    'Personne de consigné pour l’instant.',
  ); // [FR self-authored]
  static const party = Msg('Who', 'Qui'); // [FR self-authored]
  static const role = Msg('Role', 'Rôle'); // [FR self-authored]
  static const roles = {
    'director': Msg('Director', 'Administrateur'), // [FR self-authored]
    'officer': Msg('Officer', 'Dirigeant'), // [FR self-authored]
  };
  static const jobTitle = Msg('Title', 'Titre'); // [FR self-authored]
  static const appointed = Msg('Appointed on', 'Nommé le'); // [FR self-authored]
  static const resigned = Msg('Resigned on', 'Démission le'); // [FR self-authored]
  static const serving = Msg('Serving', 'En fonction'); // [FR self-authored]
  static const resignedOn = Msg('Resigned {day}', 'Démission le {day}'); // [FR self-authored]
}

/// Shareholders (`gov_shareholders`).
abstract final class OpsShareholders {
  static const title = Msg('Shareholders', 'Actionnaires'); // [FR self-authored]
  static const newOne = Msg('New shareholder', 'Nouvel actionnaire'); // [FR self-authored]
  static const empty = Msg(
    'No shareholders recorded yet.',
    'Aucun actionnaire consigné pour l’instant.',
  ); // [FR self-authored]
  static const party = Msg('Holder', 'Détenteur'); // [FR self-authored]
  static const shareClass = Msg(
    'Class (leave blank for common)',
    'Catégorie (laissez vide pour ordinaires)',
  ); // [FR self-authored]
  static const count = Msg('Shares', 'Actions'); // [FR self-authored]
  static const pct = Msg(
    'Share of the entity (0 to 100)',
    'Part de l’entité (0 à 100)',
  ); // [FR self-authored]
  static const asOf = Msg(
    'As of (leave blank for today)',
    'En date du (laissez vide pour aujourd’hui)',
  ); // [FR self-authored]
  static const line = Msg(
    '{count} {class} shares',
    '{count} actions {class}',
  ); // [FR self-authored]
}

/// Filings (`gov_filings`): filed only when a member records it.
abstract final class OpsFilings {
  static const title = Msg('Filings', 'Déclarations'); // [FR self-authored]
  static const newOne = Msg('New filing', 'Nouvelle déclaration'); // [FR self-authored]
  static const empty = Msg(
    'No filings yet.',
    'Aucune déclaration pour l’instant.',
  ); // [FR self-authored]
  static const kind = Msg(
    'What it’s (an annual return…)',
    'Ce que c’est (une déclaration annuelle…)',
  ); // [FR self-authored]
  static const jurisdiction = Msg('Filed with', 'Déposée auprès de'); // [FR self-authored]
  static const due = Msg('Due', 'Échéance'); // [FR self-authored]
  static const dueOn = Msg('Due {day}', 'Échéance le {day}'); // [FR self-authored]
  static const status = Msg('Status', 'Statut'); // [FR self-authored]
  static const statuses = {
    'upcoming': Msg('Upcoming', 'À venir'), // [FR self-authored]
    'due': Msg('Due', 'À déposer'), // [FR self-authored]
    'overdue': Msg('Late', 'En retard'), // [FR self-authored]
    'filed': Msg('Recorded as filed', 'Consignée comme déposée'), // [FR self-authored]
  };
  static const markFiled = Msg('Record it as filed', 'Consigner son dépôt'); // [FR self-authored]
  static const filedAsk = Msg(
    'On which day was it filed?',
    'Quel jour a-t-elle été déposée?',
  ); // [FR self-authored]
  static const filedBody = Msg(
    // [FR self-authored]
    'You’re recording that it was filed. Ops files nothing and checks nothing with the authority; you can take back a mark made by mistake.',
    'Vous consignez qu’elle a été déposée. Opérations ne dépose rien et ne vérifie rien auprès de l’autorité; une mention faite par erreur peut être retirée.',
  );
  static const statusByDate = Msg(
    '{status} (based on the due date)',
    '{status} (selon l’échéance)',
  ); // [FR self-authored]
  static const unfile = Msg(
    'Take back the filed mark',
    'Retirer la mention de dépôt',
  ); // [FR self-authored]
  static const unfileAsk = Msg(
    'Take back the filed mark?',
    'Retirer la mention de dépôt?',
  ); // [FR self-authored]
  static const unfileBody = Msg(
    // [FR self-authored]
    'It goes back to upcoming, and its status follows its due date again.',
    'Elle redevient à venir, et son statut suit de nouveau son échéance.',
  );
  static const filedOn = Msg(
    'Recorded as filed on {day}',
    'Consignée comme déposée le {day}',
  ); // [FR self-authored]
}
