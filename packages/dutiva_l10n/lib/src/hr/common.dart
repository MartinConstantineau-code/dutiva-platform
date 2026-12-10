part of '../../hr.dart';

/// HR's shell, its areas and its standing notices.
abstract final class HrCommon {
  static const appName = Msg('Dutiva HR', 'Dutiva RH'); // [FR self-authored]

  // Ported (src/i18n/messages/common.ts, `disclaimer`): it ships near every
  // estimate and the Advisor's output, never re-typed.
  static const disclaimer = Msg(
    'Dutiva provides practical HR workflow support and compliance-oriented guidance. It does not provide legal advice.',
    'Dutiva offre un soutien pratique aux flux de travail RH et des conseils axés sur la conformité. Il ne fournit pas de conseils juridiques.',
  );

  // The four destinations and "All areas" (the prototype's bottom bar).
  // Advisor, Employees and Policies are ported (advisorCore.ts); the rest
  // [FR self-authored].
  static const home = Msg('Home', 'Accueil');
  static const advisor = Msg('Ellis', 'Ellis');
  static const people = Msg('People', 'Employés');
  static const cases = Msg('Cases', 'Dossiers');
  static const allAreas = Msg('All areas', 'Toutes les sections');

  /// The tab's own name: short enough for a phone's bottom bar in both
  /// languages; the page keeps [allAreas] as its title.
  static const allAreasTab = Msg('All areas', 'Sections'); // [FR self-authored]

  // The areas beyond the bar, grouped as the prototype groups them
  // [FR self-authored, except Policies, Compliance and Settings, ported].
  static const groupPeople = Msg('People and HR', 'Personnes et RH');
  static const groupLaw = Msg('Documents and the law', 'Documents et droit');
  static const groupPay = Msg('Pay', 'Rémunération');
  static const groupPlanning = Msg('Planning', 'Planification');
  static const groupWhole = Msg('The whole picture', 'Vue d’ensemble');
  static const groupWorkspace = Msg('Your workspace', 'Votre espace');
  static const workflows = Msg('Workflows', 'Processus');
  static const hiring = Msg('Hiring', 'Recrutement');
  static const wellbeing = Msg('Wellbeing', 'Bien-être');
  static const messages = Msg('Message log', 'Journal des messages');
  static const documents = Msg('Documents', 'Documents');
  static const knowledge = Msg('Knowledge', 'Connaissances');
  static const policies = Msg('Policies', 'Politiques');
  static const compensation = Msg('Compensation', 'Rémunération');
  static const compliance = Msg('Compliance', 'Conformité');
  static const analytics = Msg('Analytics', 'Analytique');
  static const settings = Msg('Settings', 'Paramètres');

  // Home, on a workspace that starts empty on purpose (no demo in any
  // app, in any build: ADR-0019, decision 5) [FR self-authored].
  static const homeTitle = Msg('Today', 'Aujourd’hui');
  static const homeEmpty = Msg(
    'Nothing needs you yet. A new workspace starts empty.',
    'Rien ne vous attend encore. Un nouvel espace commence vide.',
  );
  static const setupTitle = Msg('Getting set up', 'Pour bien commencer');
  static const setupPath = Msg(
    'Where to start: 1. Company profile. 2. First-hire documents. 3. Policies. 4. A guided process. 5. People, when you’re ready.',
    'Par où commencer : 1. Le profil de l’entreprise. 2. Les documents d’embauche. 3. Les politiques. 4. Un processus guidé. 5. Les personnes, quand vous voulez.',
  );
  static const peopleTitle = Msg('Your people', 'Vos employés');
  static const peopleEmpty = Msg(
    'No one here yet. People you add show up here.',
    'Personne pour l’instant. Les personnes que vous ajoutez s’affichent ici.',
  );
  static const casesTitle = Msg('Open cases', 'Dossiers ouverts');
  static const casesEmpty = Msg(
    'No open cases. Resolved cases are listed at the end.',
    'Aucun dossier ouvert. Les dossiers réglés sont listés à la fin.',
  );
  static const advisorTitle = Msg('Ask Ellis', 'Demander à Ellis');
  static const advisorIntro = Msg(
    'These estimates check the statutory minimums. They’re estimates, not legal advice.',
    'Ces estimations vérifient les minimums prévus par la loi. Ce sont des estimations, pas un avis juridique.',
  );

  // Settings [FR self-authored].
  static const language = Msg('Language', 'Langue');
  static const theme = Msg('Theme', 'Thème');
  static const themeSystem = Msg('Device', 'Appareil');
  static const themeLight = Msg('Light', 'Clair');
  static const themeDark = Msg('Dark', 'Sombre');

  // Crisis line: the same fixed resource every Dutiva app shows, never a
  // model's words (ADR-0018, decision 4) [FR self-authored].
  static const crisisLine = Msg(
    'In crisis? In Canada, call or text 9‑8‑8, the Suicide Crisis Helpline, any time.',
    'En crise? Au Canada, appelez ou textez le 9‑8‑8, la Ligne d’aide en cas de crise de suicide, en tout temps.',
  );
  static const crisisCall = Msg('Call 9‑8‑8', 'Appeler le 9‑8‑8');
  static const notScreening = Msg(
    'Dutiva HR is workplace support software. It does not screen, assess or diagnose anyone.',
    'Dutiva RH est un logiciel de soutien en milieu de travail. Il ne dépiste, n’évalue ni ne diagnostique personne.',
  );

  // The app lock, in Invest's words (its own strings, French self-authored).
  static const lockSwitch = Msg(
    // [FR self-authored]
    'Lock with Face ID, fingerprint or passcode',
    'Verrouiller avec Face ID, l’empreinte ou le code',
  );
  static const lockHint = Msg(
    // [FR self-authored]
    'Asked when the app opens and when you come back to it. Your device checks it; the app never sees it.',
    'Demandé à l’ouverture et à votre retour dans l’application. Votre appareil le vérifie; l’application ne le voit jamais.',
  );
  static const locked = Msg(
    'Dutiva HR is locked',
    'Dutiva RH est verrouillée',
  ); // [FR self-authored]
  static const unlock = Msg('Unlock', 'Déverrouiller'); // [FR self-authored]
  static const unlockReason = Msg(
    'Unlock Dutiva HR',
    'Déverrouiller Dutiva RH',
  ); // [FR self-authored]

  // Sensory and access (the names are every app's, `AccessText`): what
  // each setting does in HR.
  static const lowStimulationHint = Msg(
    // [FR self-authored]
    'Taps and clicks leave no ripple, and nothing casts a shadow.',
    'Les touches et les clics ne laissent aucune onde, et rien ne projette d’ombre.',
  );
  static const reduceMotionHint = Msg(
    // [FR self-authored]
    'Screens change at once, with no movement, even when your device allows it.',
    'Les écrans changent d’un coup, sans mouvement, même si votre appareil le permet.',
  );
  static const hideCountsHint = Msg(
    // [FR self-authored]
    'Home says what’s waiting in words, not numbers, and the bell shows a dot.',
    'L’accueil dit ce qui attend en mots plutôt qu’en chiffres, et la cloche montre un point.',
  );
  static const focusModeHint = Msg(
    // [FR self-authored]
    'Home shows only the tasks that are due. Everything else stays in its own tab.',
    'L’accueil ne montre que les tâches à faire. Tout le reste demeure dans son onglet.',
  );
  static const overdueWords = Msg(
    'Some tasks are overdue',
    'Des tâches sont en retard',
  ); // [FR self-authored]
  static const dueSoonWords = Msg(
    // [FR self-authored]
    'Some tasks are due this week',
    'Des tâches sont dues cette semaine',
  );
  static const openCasesWords = Msg('Open cases', 'Dossiers ouverts'); // [FR self-authored]
  static const focusNothing = Msg(
    // [FR self-authored]
    'No task is due this week. Everything else stays in its own tab.',
    'Aucune tâche n’est due cette semaine. Tout le reste demeure dans son onglet.',
  );

  // A wide window (the desktop audit, 2026-11-30) [FR self-authored].
  static const settingsSummary = Msg(
    // [FR self-authored]
    'Language, theme, display and accessibility, your organization and Ellis.',
    'Langue, thème, affichage et accessibilité, votre organisation et Ellis.',
  );
  static const setupIntro = Msg(
    // [FR self-authored]
    'One step at a time, in this order, when you’re ready.',
    'Une étape à la fois, dans cet ordre, à votre rythme.',
  );
  static const setupProfile = Msg(
    'Company profile',
    'Profil de l’entreprise',
  ); // [FR self-authored]
  static const setupDocuments = Msg(
    'First-hire documents',
    'Documents de la première embauche',
  ); // [FR self-authored]
  static const setupPolicies = Msg('Policies', 'Politiques'); // [FR self-authored]
  static const setupProcess = Msg('A guided process', 'Un processus guidé'); // [FR self-authored]
  static const setupPeople = Msg('Your people', 'Vos employés'); // [FR self-authored]
  static const setupDone = Msg('Done', 'Fait'); // [FR self-authored]
  static const findHint = Msg(
    // [FR self-authored]
    'A page, a person, a case or a template',
    'Une page, une personne, un dossier ou un modèle',
  );
  static const findPerson = Msg('Person', 'Personne'); // [FR self-authored]
  static const findCase = Msg('Case', 'Dossier'); // [FR self-authored]
  static const findTemplate = Msg('Template', 'Modèle'); // [FR self-authored]
  static const pickPerson = Msg(
    // [FR self-authored]
    'Pick someone in the list to see their details here.',
    'Choisissez une personne dans la liste pour voir sa fiche ici.',
  );
  static const pickCase = Msg(
    // [FR self-authored]
    'Pick a case in the list to read it here.',
    'Choisissez un dossier dans la liste pour le lire ici.',
  );
  // The bounded scan structure every tab shares (the neurodivergent-friendly
  // reorganization, 2026-12-10) [FR self-authored].
  static const needsYou = Msg('Needs you', 'À traiter');
  static const nothingNeedsYou = Msg(
    'Nothing needs you right now.',
    'Rien ne vous attend pour l’instant.',
  );
  static const showAll = Msg('Show all {n}', 'Tout afficher ({n})');
  static const showFewer = Msg('Show fewer', 'Réduire');
  static const reference = Msg('Reference', 'Référence');
  static const earlier = Msg('Earlier', 'Plus ancien');
  static const openNow = Msg('Open now', 'En cours');
  static const finished = Msg('Finished', 'Terminé');
  static const unread = Msg('Unread', 'Non lus');
  static const read = Msg('Read', 'Lus');
  static const active = Msg('Active', 'Actives');
  static const former = Msg('Former', 'Anciennes');
  static const newest = Msg('Newest', 'Plus récents');
  static const moreRecords = Msg('More records', 'Plus de dossiers');
  static const discard = Msg('Discard changes', 'Annuler les changements'); // [FR self-authored]
  static const saved = Msg('Saved.', 'Enregistré.'); // [FR self-authored]
}
