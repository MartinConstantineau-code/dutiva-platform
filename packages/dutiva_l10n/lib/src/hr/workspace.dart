part of '../../hr.dart';

/// Signing in, the organization door, and the workspace's sync state
/// (ADR-0020). All [FR self-authored] unless marked ported.
abstract final class HrAccess {
  // Sign-in: an emailed code, as every Dutiva app.
  static const signInTitle = Msg('Sign in to Dutiva HR', 'Connectez-vous à Dutiva RH');
  static const signInIntro = Msg(
    'We will email you a 6-digit code. No password needed.',
    'Nous vous enverrons un code à 6 chiffres par courriel. Aucun mot de passe.',
  );
  static const email = Msg('Work email', 'Courriel professionnel');
  static const sendCode = Msg('Email me a code', 'M’envoyer un code');
  static const codeTitle = Msg('Check your email', 'Vérifiez vos courriels');
  static const codeIntro = Msg(
    'Enter the 6-digit code we sent to {email}.',
    'Entrez le code à 6 chiffres envoyé à {email}.',
  );
  static const code = Msg('Code', 'Code');
  static const verify = Msg('Sign in', 'Se connecter');
  static const otherEmail = Msg('Use another email', 'Utiliser un autre courriel');
  static const badEmail = Msg('Enter a work email.', 'Entrez un courriel professionnel.');
  static const badCode = Msg(
    'That code did not work. Check it, or ask for a new one.',
    'Ce code n’a pas fonctionné. Vérifiez-le ou demandez-en un nouveau.',
  );
  static const tooMany = Msg(
    'Too many tries. Wait a minute, then try again.',
    'Trop d’essais. Attendez une minute, puis réessayez.',
  );
  static const signOut = Msg('Sign out', 'Se déconnecter');
  static const signOutNote = Msg(
    'Signing out erases this device’s copy of your workspace, changes not yet sent included.',
    'La déconnexion efface la copie de votre espace sur cet appareil, y compris les changements pas encore envoyés.',
  );

  // The door: an organization, created self-serve.
  static const doorTitle = Msg('Name your organization', 'Nommez votre organisation');
  static const doorIntro = Msg(
    'Your workspace starts empty, with only your own records. You can change these later.',
    'Votre espace commence vide et ne contient que vos propres dossiers. Vous pourrez modifier ces renseignements plus tard.',
  );
  static const orgName = Msg('Organization name', 'Nom de l’organisation');
  static const legalName = Msg('Legal name (optional)', 'Nom légal (facultatif)');
  static const createOrg = Msg('Create the workspace', 'Créer l’espace');
  static const waitlist = Msg(
    'Dutiva HR is full for now. You are on the waitlist; we will email you when a place opens.',
    'Dutiva RH est complet pour le moment. Vous êtes sur la liste d’attente; nous vous écrirons dès qu’une place se libère.',
  );
  static const capacity = Msg(
    'Dutiva HR is not taking new organizations right now. Try again later.',
    'Dutiva RH n’accepte pas de nouvelles organisations pour le moment. Réessayez plus tard.',
  );
  static const organization = Msg('Organization', 'Organisation');
  static const switchOrg = Msg('Switch organization', 'Changer d’organisation');

  // Sync and errors.
  static const offline = Msg(
    'You are offline. Changes are kept on this device and sent when you are back.',
    'Vous êtes hors ligne. Les changements restent sur cet appareil et partent à votre retour.',
  );
  static const signedOut = Msg(
    'Your session ended. Sign in again; nothing on this device is lost.',
    'Votre session a pris fin. Reconnectez-vous; rien n’est perdu sur cet appareil.',
  );
  static const serverError = Msg(
    'Dutiva HR could not be reached properly. Try again in a moment.',
    'Dutiva RH n’a pas pu être joint correctement. Réessayez dans un moment.',
  );
  static const storeError = Msg(
    'This device’s copy could not be opened.',
    'La copie de cet appareil n’a pas pu être ouverte.',
  );
  static const openElsewhere = Msg(
    'Dutiva HR is open in another window or tab. Use it here instead, and that one steps aside.',
    'Dutiva RH est ouvert dans une autre fenêtre ou un autre onglet. Utilisez-le plutôt ici, et l’autre cède sa place.',
  ); // [FR self-authored]
  static const useHere = Msg('Use it here', 'L’utiliser ici'); // [FR self-authored]
  static const notConfigured = Msg(
    'This build has no Dutiva HR server set.',
    'Cette version n’a aucun serveur Dutiva RH configuré.',
  );
  static const pending = Msg('Waiting to sync', 'En attente de synchronisation');
  static const refused = Msg(
    'Not saved on the server: {code}. Edit it to try again.',
    'Non enregistré sur le serveur : {code}. Modifiez-le pour réessayer.',
  );
  static const readOnly = Msg(
    'Your role reads this area; an owner or admin makes changes.',
    'Votre rôle permet de consulter cette section; un propriétaire ou un administrateur fait les changements.',
  );
  static const save = Msg('Save', 'Enregistrer');
  static const cancel = Msg('Cancel', 'Annuler');
  static const retry = Msg('Try again', 'Réessayer');
  static const syncNow = Msg('Sync now', 'Synchroniser');

  // A rule the core refused, by its code.
  static const ruleBlankName = Msg('Enter a name.', 'Entrez un nom.');
  static const ruleBlankTitle = Msg('Enter a title.', 'Entrez un titre.');
  static const ruleBlankNote = Msg('Write the note first.', 'Écrivez d’abord la note.');
  static const ruleBadEmail = Msg('Enter a valid email.', 'Entrez un courriel valide.');
  static const ruleBadDate = Msg('Enter a real date.', 'Entrez une date réelle.');
  static const ruleEndsBeforeStart = Msg(
    'The end date comes before the start date.',
    'La date de fin précède la date de début.',
  );
  static const ruleNotAllowed = Msg(
    'Your role does not make this change.',
    'Votre rôle ne permet pas ce changement.',
  );
  static const ruleTooLong = Msg('That is too long.', 'C’est trop long.');
  static const ruleBadManager = Msg(
    'Choose someone else on the team, who does not report to this person.',
    'Choisissez une autre personne de l’équipe, qui ne relève pas de celle-ci.',
  );
  static const ruleGeneric = Msg('That could not be saved.', 'Impossible d’enregistrer.');
}

/// People and cases (ADR-0020). [FR self-authored] unless marked ported.
abstract final class HrRecords {
  static const addPerson = Msg('Add a person', 'Ajouter une personne');
  static const editPerson = Msg('Edit', 'Modifier');
  static const name = Msg('Name', 'Nom');
  static const jobTitle = Msg('Job title', 'Poste');
  static const email = Msg('Email', 'Courriel');
  static const phone = Msg('Phone', 'Téléphone');
  static const department = Msg('Department', 'Service');
  static const employmentType = Msg('Employment type', 'Type d’emploi');
  static const fullTime = Msg('Full time', 'Temps plein');
  static const partTime = Msg('Part time', 'Temps partiel');
  static const contract = Msg('Contract', 'Contractuel');
  static const intern = Msg('Intern', 'Stagiaire');
  static const startDate = Msg('Start date', 'Date d’entrée en fonction');
  static const probationEnd = Msg('Probation ends', 'Fin de la probation');
  static const terminationDate = Msg('Employment ended', 'Fin d’emploi');
  static const manager = Msg('Manager', 'Gestionnaire'); // ported (employees.ts)
  static const managerUnset = Msg('Not set', 'Non défini'); // ported (employees.ts)
  static const dateHint = Msg('YYYY-MM-DD', 'AAAA-MM-JJ');
  static const status = Msg('Status', 'Statut');
  static const active = Msg('Active', 'Actif');
  static const onLeave = Msg('On leave', 'En congé');
  static const terminated = Msg('No longer employed', 'N’est plus à l’emploi');
  static const jurisdiction = Msg('Jurisdiction', 'Juridiction'); // ported (analytics.ts)
  static const peopleCount = Msg('{n} person', '{n} personne');
  static const peopleCountOther = Msg('{n} people', '{n} personnes');
  static const search = Msg('Search by name', 'Chercher par nom');

  static const openCase = Msg('Open a case', 'Ouvrir un dossier');
  static const caseTitle = Msg('Title', 'Titre');
  static const caseType = Msg('Type', 'Type');
  static const termination = Msg('Termination', 'Cessation d’emploi');
  static const performance = Msg('Performance', 'Rendement');
  static const accommodation = Msg('Accommodation', 'Mesures d’adaptation');
  static const onboarding = Msg('Onboarding', 'Intégration');
  static const caseOpen = Msg('Open', 'Ouvert');
  static const caseInReview = Msg('In review', 'En révision');
  static const caseResolved = Msg('Resolved', 'Réglé');
  static const about = Msg('About', 'Concerne');
  static const nobody = Msg('No one in particular', 'Personne en particulier');
  static const dueDate = Msg('Due', 'Échéance');
  static const notes = Msg('Notes', 'Notes');
  static const noNotes = Msg('No notes yet.', 'Aucune note pour l’instant.');
  static const addNote = Msg('Add a note', 'Ajouter une note');
  static const notePlaceholder = Msg(
    'What happened, what was decided, what comes next.',
    'Ce qui s’est passé, ce qui a été décidé, la suite.',
  );
  static const careNote = Msg(
    'A case is about a person. Write what you would be comfortable with them reading.',
    'Un dossier concerne une personne. Écrivez ce que vous seriez à l’aise qu’elle lise.',
  );
  static const openCount = Msg('{n} open case', '{n} dossier ouvert');
  static const openCountOther = Msg('{n} open cases', '{n} dossiers ouverts');
}
