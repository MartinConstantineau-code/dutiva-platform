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
  static const advisor = Msg('Advisor', 'Conseiller');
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
  static const homeTitle = Msg('Today, in one calm page', 'Aujourd’hui, en une page calme');
  static const homeEmpty = Msg(
    'Nothing needs you yet. A new workspace starts empty on purpose.',
    'Rien ne vous attend encore. Un nouvel espace commence vide, exprès.',
  );
  static const setupTitle = Msg('Getting set up', 'Pour bien commencer');
  static const setupPath = Msg(
    'Company profile, then first-hire documents, then policies, then a guided process, then people when you are ready.',
    'Le profil de l’entreprise, puis les documents d’embauche, puis les politiques, puis un processus guidé, puis les personnes quand vous êtes prêt.',
  );
  static const peopleTitle = Msg('Your people', 'Vos employés');
  static const peopleEmpty = Msg(
    'No one here yet. People you add show up here, name first.',
    'Personne pour l’instant. Les personnes que vous ajoutez paraissent ici, le nom d’abord.',
  );
  static const casesTitle = Msg('What needs care', 'Ce qui demande du soin');
  static const casesEmpty = Msg(
    'No open cases. Open ones come first; resolved ones stay visible, at the end.',
    'Aucun dossier ouvert. Les dossiers ouverts viennent d’abord; les dossiers réglés restent visibles, à la fin.',
  );
  static const advisorTitle = Msg('Ask, in plain words', 'Demandez, en mots simples');
  static const advisorIntro = Msg(
    'The Advisor proposes; you approve. Until it is in the app, these estimates check the statutory minimums.',
    'Le Conseiller propose; vous approuvez. D’ici son arrivée dans l’app, ces estimations vérifient les minimums prévus par la loi.',
  );

  // Settings [FR self-authored].
  static const language = Msg('Language', 'Langue');
  static const theme = Msg('Theme', 'Thème');
  static const themeSystem = Msg('System', 'Système');
  static const themeLight = Msg('Light', 'Clair');
  static const themeDark = Msg('Dark', 'Sombre');

  // Crisis line: the same fixed resource every Dutiva app shows, never a
  // model's words (ADR-0018, decision 4) [FR self-authored].
  static const crisisLine = Msg(
    'In crisis? In Canada, call or text 988, the Suicide Crisis Helpline, any time.',
    'En crise? Au Canada, appelez ou textez le 988, la Ligne d’aide en cas de crise de suicide, en tout temps.',
  );
  static const crisisCall = Msg('Call 988', 'Appeler le 988');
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
    'Demandé à l’ouverture et à votre retour dans l’app. Votre appareil le vérifie; l’app ne le voit jamais.',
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
    'Home says what is waiting in words, not numbers, and the bell shows a dot.',
    'L’accueil dit ce qui attend en mots plutôt qu’en chiffres, et la cloche montre un point.',
  );
  static const focusModeHint = Msg(
    // [FR self-authored]
    'Home shows only the tasks that are due; the rest waits in its tabs.',
    'L’accueil ne montre que les tâches à faire; le reste attend dans ses onglets.',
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
    'No task is due this week. The rest waits in its tabs.',
    'Aucune tâche n’est due cette semaine. Le reste attend dans ses onglets.',
  );

  // A wide window (the desktop audit, 2026-11-30) [FR self-authored].
  static const settingsSummary = Msg(
    // [FR self-authored]
    'Language, theme, sensory and access, your organization and the Advisor.',
    'Langue, thème, sens et accès, votre organisation et le Conseiller.',
  );
  static const setupIntro = Msg(
    // [FR self-authored]
    'One step at a time, in this order, when you are ready.',
    'Une étape à la fois, dans cet ordre, quand vous êtes prêt.',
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
    'A place, a person, a case or a template',
    'Un endroit, une personne, un dossier ou un modèle',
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
  static const discard = Msg('Discard changes', 'Annuler les changements'); // [FR self-authored]
  static const saved = Msg('Saved.', 'Enregistré.'); // [FR self-authored]
}
