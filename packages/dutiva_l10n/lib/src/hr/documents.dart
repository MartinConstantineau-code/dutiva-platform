part of '../../hr.dart';

/// Documents and signing (ADR-0020, decision 8). [FR self-authored]; the
/// templates' own words come from the core's library, authored in both
/// languages in the HR web app.
abstract final class HrDocuments {
  static const title = Msg('Your documents', 'Vos documents');
  static const yours = Msg('Documents', 'Documents');
  static const library = Msg('Library', 'Bibliothèque');
  // Finding a template on a wide window (the desktop audit, 2026-11-30).
  static const libraryFind = Msg('Find a template', 'Trouver un modèle'); // [FR self-authored]
  static const libraryEverywhere = Msg(
    'Every jurisdiction',
    'Toutes les compétences',
  ); // [FR self-authored]
  static const libraryNone = Msg(
    // [FR self-authored]
    'No template matches. Try fewer words or every jurisdiction.',
    'Aucun modèle ne correspond. Essayez moins de mots ou toutes les compétences.',
  );
  static const empty = Msg(
    'No documents yet. Start from a template in the library.',
    'Aucun document pour l’instant. Partez d’un modèle de la bibliothèque.',
  );
  static const start = Msg('Start this document', 'Commencer ce document');
  static const minutes = Msg('About {n} min', 'Environ {n} min');
  static const lawyer = Msg(
    'Have a lawyer review a document made from this template.',
    'Faites réviser par un avocat tout document tiré de ce modèle.',
  );
  static const bilingual = Msg(
    'English and French in one document',
    'Anglais et français en un seul document',
  );
  static const appRequired = Msg('Required for you', 'Exigé pour vous');
  static const appApplies = Msg('Applies', 'S’applique');
  static const appBelow = Msg('Below the threshold', 'Sous le seuil');
  static const appUnion = Msg('Collective agreement', 'Convention collective');

  static const jurisdiction = Msg('Jurisdiction', 'Compétence');
  static const language = Msg('Document language', 'Langue du document');
  static const about = Msg('About', 'Concerne');
  static const nobody = Msg('No one in particular', 'Personne en particulier');
  static const preview = Msg('Preview', 'Aperçu');
  static const filled = Msg(
    '{filled} of {total} fields filled',
    '{filled} champs remplis sur {total}',
  );
  static const create = Msg('Create the document', 'Créer le document');
  static const missing = Msg(
    'Answer every required question first.',
    'Répondez d’abord à toutes les questions obligatoires.',
  );
  static const requiredMark = Msg('Required', 'Obligatoire');

  static const statusDraft = Msg('Draft', 'Brouillon');
  static const statusApproved = Msg('Approved', 'Approuvé');
  static const statusSent = Msg('Out for signature', 'En signature');
  static const statusPartial = Msg('Partly signed', 'Signé en partie');
  static const statusSigned = Msg('Signed', 'Signé');
  static const statusArchived = Msg('Archived', 'Archivé');
  static const statusOther = Msg('In progress', 'En cours');

  static const approve = Msg('Approve', 'Approuver');
  static const archive = Msg('Archive', 'Archiver');
  static const send = Msg('Send for signature', 'Envoyer pour signature');
  static const voidIt = Msg('Take back from signers', 'Retirer aux signataires');
  static const trail = Msg('History', 'Historique');
  static const signers = Msg('Signers', 'Signataires');
  static const addSigner = Msg('Add a signer', 'Ajouter un signataire');
  static const signerName = Msg('Name', 'Nom');
  static const signerEmail = Msg('Email', 'Courriel');
  static const sendNow = Msg('Send', 'Envoyer');
  static const sendNote = Msg(
    'Each signer gets an email with a private link, in this order. They need no account.',
    'Chaque signataire reçoit un courriel avec un lien privé, dans cet ordre. Aucun compte n’est requis.',
  );
  static const pendingSync = Msg(
    'This document isn’t on the server yet. Sync, then send it.',
    'Ce document n’est pas encore sur le serveur. Synchronisez, puis envoyez-le.',
  );
  static const inviteFailed = Msg(
    'The document is out for signature, but the invitation email didn’t go out. We’ll send a reminder automatically.',
    'Le document est en signature, mais le courriel d’invitation n’est pas parti. Une relance sera envoyée automatiquement.',
  );
  // Exports; ported from the web's doclib.ts and exportProtection.ts
  // unless marked [FR self-authored].
  static const statusExported = Msg('Exported', 'Exporté');
  static const exportPdf = Msg('Download PDF', 'Télécharger le PDF');
  static const storedExports = Msg('Stored exports', 'Exports enregistrés');
  static const completionRecord = Msg('Completion record', 'Attestation de signature');
  static const downloadRecord = Msg('Download record', 'Télécharger le registre');
  static const exportFailed = Msg(
    'Couldn’t export this document.',
    'Impossible d’exporter ce document.',
  );
  static const exportLimit = Msg(
    // [FR self-authored]: the web names the wait; here it is a while.
    'Export limit reached — too many exports in a short time. Try again in a while.',
    'Limite d’exportation atteinte — trop d’exportations en peu de temps. Réessayez dans un moment.',
  );
  static const exportNote = Msg(
    // [FR self-authored]
    'Each page shows who exported it and when, with an export ID. A copy is kept for your organization.',
    'Chaque page indique qui l’a exportée et quand, avec un identifiant d’exportation. Une copie est gardée pour votre organisation.',
  );
  static const exportVersion = Msg(
    // [FR self-authored]
    'Version {n} · {date}',
    'Version {n} · {date}',
  );
  static const needsNetwork = Msg(
    'Sending for signature needs a connection.',
    'L’envoi pour signature demande une connexion.',
  );
  static const signed = Msg('Signed {date}', 'Signé le {date}');
}
