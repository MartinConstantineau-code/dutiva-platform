part of '../../careers.dart';

/// The job-search agent (ADR-0026, decision 9): it runs on Dutiva's server;
/// here the candidate sets it up and reads what it did.
abstract final class CareersAgent {
  static const title = Msg('Job-search agent', 'Agent de recherche d’emploi'); // [FR self-authored]
  static const intro = Msg(
    // [FR self-authored]
    'The agent watches the company job boards you name, every night, scores what it finds against your résumé, and prepares a tailored résumé and cover letter for the good matches.',
    'L’agent surveille chaque nuit les sites d’emploi des entreprises que vous nommez, évalue ce qu’il trouve par rapport à votre CV et prépare un CV adapté et une lettre de motivation pour les bonnes correspondances.',
  );
  static const enabled = Msg(
    'Watch the boards for me',
    'Surveiller les sites pour moi',
  ); // [FR self-authored]
  static const autonomy = Msg(
    'When it finds a match',
    'Quand il trouve une correspondance',
  ); // [FR self-authored]
  static const review = Msg(
    // [FR self-authored]
    'Wait for me to approve each one',
    'Attendre que j’approuve chacune',
  );
  static const autoSubmit = Msg(
    // [FR self-authored]
    'Apply on my behalf, up to my daily limit',
    'Postuler en mon nom, jusqu’à ma limite quotidienne',
  );

  // Consent to applications sent on the candidate's behalf (ADR-0034,
  // amended 2026-11-27). The version is the core's
  // `AUTO_SUBMIT_CONSENT_VERSION`: change these words, change both.
  static const consentVersion = '2026-11-27';
  static const consentTitle = Msg(
    // [FR self-authored]
    'Let the agent apply in your name?',
    'Laisser l’agent postuler en votre nom?',
  );
  static const consentBody = Msg(
    // [FR self-authored]
    'If you agree, the agent sends the applications it prepares in your name, with its tailored résumé and cover letter, without asking you each time. It only sends where a company board takes applications, never more than {cap} in a day, and each one is listed in its log. You can stop it at any time, and raising the limit asks you again.',
    'Si vous acceptez, l’agent envoie en votre nom les candidatures qu’il prépare, avec son CV adapté et sa lettre de motivation, sans vous demander chaque fois. Il n’envoie que là où le site d’une entreprise accepte des candidatures, jamais plus de {cap} par jour, et chacune figure dans son journal. Vous pouvez l’arrêter en tout temps, et augmenter la limite vous le redemandera.',
  );
  static const consentAgree = Msg('I agree', 'J’accepte'); // [FR self-authored]
  static const consentNotNow = Msg('Not now', 'Pas maintenant'); // [FR self-authored]
  static const consentGiven = Msg(
    // [FR self-authored]
    'You agreed on {date} to applications sent in your name, up to {cap} a day.',
    'Vous avez accepté le {date} que des candidatures soient envoyées en votre nom, jusqu’à {cap} par jour.',
  );
  static const consentStop = Msg(
    'Stop applying for me',
    'Cesser de postuler pour moi',
  ); // [FR self-authored]
  static const consentStopped = Msg(
    // [FR self-authored]
    'Stopped. Each application now waits for you.',
    'C’est arrêté. Chaque candidature vous attend maintenant.',
  );
  static const consentAgain = Msg(
    // [FR self-authored]
    'A higher daily limit needs your agreement again.',
    'Une limite quotidienne plus élevée demande de nouveau votre accord.',
  );
  static const keywords = Msg('Roles to look for', 'Postes recherchés'); // [FR self-authored]
  static const keywordsHint = Msg(
    // [FR self-authored]
    'Separated by commas: baker, pastry chef',
    'Séparés par des virgules : boulanger, pâtissier',
  );
  static const locations = Msg('Places', 'Lieux'); // [FR self-authored]
  static const locationsHint = Msg(
    // [FR self-authored]
    'Separated by commas: Ottawa, Gatineau',
    'Séparés par des virgules : Ottawa, Gatineau',
  );
  static const remote = Msg(
    'Remote roles count',
    'Les postes à distance comptent',
  ); // [FR self-authored]
  static const minScore = Msg(
    'Lowest match to prepare (0 to 100)',
    'Correspondance minimale (0 à 100)',
  ); // [FR self-authored]
  static const cap = Msg(
    'Most applications a day (1 to 25)',
    'Candidatures par jour, au plus (1 à 25)',
  ); // [FR self-authored]
  static const boards = Msg('Company boards', 'Sites des entreprises'); // [FR self-authored]
  static const boardsHint = Msg(
    // [FR self-authored]
    'Greenhouse or Lever names, separated by commas: greenhouse:maple, lever:rye',
    'Noms Greenhouse ou Lever, séparés par des virgules : greenhouse:maple, lever:rye',
  );
  static const saveSettings = Msg('Save the agent', 'Enregistrer l’agent'); // [FR self-authored]
  static const scan = Msg('Run a search now', 'Lancer une recherche'); // [FR self-authored]
  static const scanned = Msg(
    // [FR self-authored]
    'Found {found}, prepared {prepared}, sent {sent}.',
    'Trouvé {found}, préparé {prepared}, envoyé {sent}.',
  );
  static const log = Msg('What it prepared', 'Ce qu’il a préparé'); // [FR self-authored]
  static const logEmpty = Msg(
    // [FR self-authored]
    'Nothing yet. Name a board and turn it on.',
    'Rien pour l’instant. Nommez un site et activez-le.',
  );
  static const approve = Msg('Approve and send', 'Approuver et envoyer'); // [FR self-authored]
  static const skip = Msg('Skip', 'Passer'); // [FR self-authored]
  static const close = Msg('Close', 'Fermer'); // [FR self-authored]
  static const openPosting = Msg('Open the posting', 'Ouvrir l’offre'); // [FR self-authored]
  static const channel = Msg('Channel', 'Canal'); // [FR self-authored]
  static const sentAt = Msg('Sent', 'Envoyée'); // [FR self-authored]
  static const error = Msg('Problem', 'Problème'); // [FR self-authored]
  static const queuedBody = Msg(
    // [FR self-authored]
    'The server started sending it. Because an answer can be lost, it never sends the same application twice; this line updates when the outcome is known.',
    'Le serveur a commencé l’envoi. Comme une réponse peut se perdre, il n’envoie jamais la même candidature deux fois; cette ligne change quand le résultat est connu.',
  );
  static const unconfirmedBody = Msg(
    // [FR self-authored]
    'The server tried to send it, but the employer board’s answer was lost. It may or may not have been received. The agent will not send it again; check with the employer before applying by hand.',
    'Le serveur a tenté de l’envoyer, mais la réponse du site de l’employeur s’est perdue. Elle peut avoir été reçue ou non. L’agent ne l’enverra pas de nouveau; vérifiez auprès de l’employeur avant de postuler vous-même.',
  );
  static const tailored = Msg('Tailored résumé', 'CV adapté'); // [FR self-authored]
  static const letter = Msg('Cover letter', 'Lettre de motivation');

  /// A package's status in words.
  static Msg status(String code) => switch (code) {
    'needs_review' => const Msg('Waiting for you', 'Vous attend'), // [FR self-authored]
    'queued' => const Msg('Being sent', 'Envoi en cours'), // [FR self-authored]
    'submitted' => const Msg('Sent', 'Envoyée'), // [FR self-authored]
    'manual_required' => const Msg('Apply by hand', 'À envoyer vous-même'), // [FR self-authored]
    'unconfirmed' => const Msg('Outcome uncertain', 'Résultat incertain'), // [FR self-authored]
    'skipped' => const Msg('Skipped', 'Passée'), // [FR self-authored]
    'closed' => const Msg('Closed', 'Fermée'), // [FR self-authored]
    'failed' => const Msg('Not sent', 'Non envoyée'), // [FR self-authored]
    _ => Msg(code, code),
  };
}
