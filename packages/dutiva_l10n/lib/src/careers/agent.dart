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
  static const autoSubmitNote = Msg(
    // [FR self-authored]
    'It sends applications in your name without asking each time, only where a board takes them, and never more than your limit in a day.',
    'Il envoie des candidatures en votre nom sans vous demander chaque fois, seulement là où un site les accepte, et jamais plus que votre limite par jour.',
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
  static const openPosting = Msg('Open the posting', 'Ouvrir l’offre'); // [FR self-authored]
  static const tailored = Msg('Tailored résumé', 'CV adapté'); // [FR self-authored]
  static const letter = Msg('Cover letter', 'Lettre de motivation');

  /// A package's status in words.
  static Msg status(String code) => switch (code) {
    'needs_review' => const Msg('Waiting for you', 'En attente de vous'), // [FR self-authored]
    'queued' => const Msg('Queued', 'En file'), // [FR self-authored]
    'submitted' => const Msg('Sent', 'Envoyée'), // [FR self-authored]
    'manual_required' => const Msg('Apply by hand', 'À envoyer vous-même'), // [FR self-authored]
    'skipped' => const Msg('Skipped', 'Passée'), // [FR self-authored]
    'failed' => const Msg('Did not go', 'Non envoyée'), // [FR self-authored]
    _ => Msg(code, code),
  };
}
