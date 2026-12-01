part of '../../hr.dart';

/// A candidate's assessments (ADR-0020). Ported from the web's
/// `hiring.ts` unless marked [FR self-authored]. They are the server's;
/// the app reads them and never writes one, and a person makes the hiring
/// decision.
abstract final class HrHiring {
  static const assessment = Msg(
    // [FR self-authored]
    'Assessment',
    'Évaluation',
  );
  static const assessmentNote = Msg(
    // [FR self-authored]
    'What Dutiva assessed from this candidate’s application and work. A working signal, never a hiring decision: a person decides.',
    'Ce que Dutiva a évalué à partir de la candidature et du travail de cette personne. Un signal de travail, jamais une décision d’embauche : une personne décide.',
  );
  static const adminsOnly = Msg(
    // [FR self-authored]
    'Only owners and admins see a candidate’s assessment.',
    'Seuls les propriétaires et les administrateurs voient l’évaluation d’une candidature.',
  );

  static const tabEvidence = Msg('Evidence screening', 'Analyse des preuves');
  static const tabWorkSample = Msg('Work sample', 'Échantillon de travail');
  static const tabInterview = Msg('Interview', 'Entrevue');
  static const tabScores = Msg('Scores', 'Scores');
  static const assigned = Msg(
    // [FR self-authored]
    'Assigned',
    'Assigné',
  );

  static const evidenceTitle = Msg('Evidence screening', 'Analyse des preuves');
  static const evidenceDescription = Msg(
    'Evidence Dutiva drew from the candidate’s résumé and application.',
    'Preuves que Dutiva a tirées du CV et de la candidature.',
  );
  static const evidenceQuality = Msg('Evidence quality', 'Qualité des preuves');
  static const evidenceConfidence = Msg('Assessment confidence', 'Confiance de l’évaluation');
  static const missing = Msg('Missing information', 'Informations manquantes');
  static const experience = Msg('Relevant experience', 'Expérience pertinente');
  static const scope = Msg('Scope & complexity', 'Portée et complexité');
  static const outcomes = Msg('Quantifiable outcomes', 'Résultats quantifiables');
  static const skills = Msg('Demonstrated skills', 'Compétences démontrées');
  static const trajectory = Msg('Career trajectory', 'Trajectoire de carrière');
  static const domain = Msg('Domain knowledge', 'Connaissances du domaine');
  static const evidence = Msg('Evidence', 'Preuve');
  static const specificity = Msg('Specificity', 'Spécificité');
  static const qualityHigh = Msg('High quality evidence', 'Preuves de haute qualité');
  static const qualityMedium = Msg('Medium quality evidence', 'Preuves de qualité moyenne');
  static const qualityLow = Msg('Low quality evidence', 'Preuves de faible qualité');
  static const qualityGeneric = Msg('Generic claims only', 'Affirmations génériques seulement');
  static const evidenceEmpty = Msg(
    'No evidence screening yet',
    'Aucune analyse des preuves encore',
  );

  static const workSampleTitle = Msg(
    'Work sample assessment',
    'Évaluation de l’échantillon de travail',
  );
  static const scenario = Msg('Scenario', 'Scénario');
  static const submission = Msg('Candidate submission', 'Travail remis');
  static const aiAllowed = Msg('AI tools allowed', 'Outils IA autorisés');
  static const aiDetected = Msg('AI detected', 'IA détectée');
  static const timeTaken = Msg('Time taken', 'Temps pris');
  static const status = Msg('Status', 'Statut');
  static const evaluation = Msg('Evaluation', 'Évaluation');
  static const workSampleEmpty = Msg(
    'No work sample assigned',
    'Aucun échantillon de travail assigné',
  );

  static const interviewTitle = Msg('Follow-up interview', 'Entrevue de suivi');
  static const interviewDescription = Msg(
    'A conversation about the work sample: how the candidate approached it, and why.',
    'Une conversation sur l’échantillon de travail : comment la personne l’a abordé, et pourquoi.',
  );
  static const format = Msg('Format', 'Format');
  static const scheduled = Msg('Scheduled', 'Planifié');
  static const interviewers = Msg(
    // [FR self-authored]: the web's French says "Entretiens".
    'Interviewers',
    'Intervieweurs',
  );
  static const conversation = Msg('Conversation', 'Conversation');
  static const interviewAssessment = Msg('Interview assessment', 'Évaluation de l’entrevue');
  static const interviewEmpty = Msg('No interview scheduled', 'Aucune entrevue planifiée');

  static const scoresTitle = Msg('Five-part score', 'Score en cinq volets');
  static const scoresDescription = Msg(
    'Scores you can trace back to job-related evidence, in five parts.',
    'Des scores qu’on peut relier à des preuves liées au poste, en cinq volets.',
  );
  static const qualification = Msg('Qualification', 'Qualification');
  static const qualificationDesc = Msg(
    'Can they meet the basic requirements?',
    'La personne répond-elle aux exigences de base?',
  );
  static const evidenceScore = Msg('Evidence', 'Preuves');
  static const evidenceDesc = Msg(
    'Have they actually done similar things?',
    'A-t-elle réellement fait des choses semblables?',
  );
  static const capability = Msg('Capability', 'Capacité');
  static const capabilityDesc = Msg('Can they perform the work?', 'Peut-elle faire le travail?');
  static const reasoning = Msg('Reasoning', 'Raisonnement');
  static const reasoningDesc = Msg(
    'Can they explain and defend their decisions?',
    'Peut-elle expliquer et défendre ses décisions?',
  );
  static const motivation = Msg('Motivation', 'Motivation');
  static const motivationDesc = Msg(
    'Do they actually want this job?',
    'Veut-elle vraiment ce poste?',
  );
  static const overall = Msg('Overall score', 'Score global');
  static const scoresEmpty = Msg('Scores not yet calculated', 'Scores pas encore calculés');
  static const notYet = Msg(
    // [FR self-authored]
    'This shows up here once it’s ready.',
    'Ceci s’affichera ici dès que ce sera prêt.',
  );
  static const yes = Msg('Yes', 'Oui');
  static const no = Msg('No', 'Non');

  // The applications inbox (ADR-0026, step 0): what candidates sent
  // through the careers portal to the organization's postings.
  static const applications = Msg('Applications', 'Candidatures');
  static const applicationsEmpty = Msg('No applications yet', 'Aucune candidature pour l’instant');
  static const applicationsEmptyBody = Msg(
    'Applications submitted through your active job postings appear here.',
    'Les candidatures soumises via vos offres actives apparaîtront ici.',
  );
  static const match = Msg('Match', 'Correspondance');
  static const matchNote = Msg(
    // [FR self-authored]
    'The match score is a working signal from Dutiva, never a hiring decision: a person decides.',
    'Le score de correspondance est un signal de travail de Dutiva, jamais une décision d’embauche : une personne décide.',
  );
  static const coverLetter = Msg('Cover letter', 'Lettre de motivation');
  static const submittedResume = Msg('Submitted résumé', 'CV soumis');
  static const suggestions = Msg('AI suggestions', 'Suggestions de l’IA');
  static const withdrawnNote = Msg(
    // [FR self-authored]
    'The candidate withdrew this application, so its status can no longer change.',
    'La personne candidate a retiré cette candidature : son statut ne peut plus changer.',
  );
  static const badStatus = Msg(
    // [FR self-authored]
    'That status isn’t one an employer can set.',
    'Un employeur ne peut pas choisir ce statut.',
  );

  /// An application's status, in the words the candidate's side uses.
  static Msg applicationStatusName(String code) => switch (code) {
    'submitted' => const Msg('Submitted', 'Soumise'),
    'under_review' => const Msg('Under review', 'En cours d’examen'),
    'shortlisted' => const Msg('Shortlisted', 'Présélectionnée'),
    'interview' => const Msg('Interview', 'Entrevue'),
    'offered' => const Msg('Offer extended', 'Offre envoyée'),
    'hired' => const Msg('Hired', 'Embauche'),
    'rejected' => const Msg('Not selected', 'Non retenue'),
    'withdrawn' => const Msg('Withdrawn', 'Retirée'),
    _ => Msg(code, code),
  };

  /// A level or a status the server wrote, in words.
  static Msg level(String code) => switch (code) {
    'high' => const Msg('High', 'Élevé'),
    'medium' => const Msg('Medium', 'Moyen'),
    'low' => const Msg('Low', 'Faible'),
    'insufficient' => const Msg('Insufficient', 'Insuffisant'),
    'specific' => const Msg('Specific', 'Spécifique'),
    'moderate' => const Msg('Moderate', 'Modérée'),
    'generic' => const Msg('Generic', 'Générique'),
    'pending' => const Msg('Pending', 'En attente'),
    'in_progress' => const Msg('In progress', 'En cours'),
    'completed' => const Msg('Completed', 'Terminé'),
    'skipped' => const Msg('Skipped', 'Ignoré'),
    'defend_work' => const Msg('Work-sample walkthrough', 'Retour sur l’échantillon de travail'),
    'technical_deep_dive' => const Msg('Technical interview', 'Entrevue technique'),
    'behavioral' => const Msg('Behavioral', 'Comportemental'),
    // [FR self-authored] from here.
    'scheduled' => const Msg('Scheduled', 'Planifié'),
    'cancelled' => const Msg('Cancelled', 'Annulé'),
    'clear' => const Msg('Clear', 'Claire'),
    'unclear' => const Msg('Unclear', 'Peu claire'),
    'mixed' => const Msg('Mixed', 'Partagée'),
    'strong' => const Msg('Strong', 'Forte'),
    'flat' => const Msg('Flat', 'Stable'),
    'declining' => const Msg('Declining', 'En baisse'),
    'expert' => const Msg('Expert', 'Expert'),
    'advanced' => const Msg('Advanced', 'Avancé'),
    'intermediate' => const Msg('Intermediate', 'Intermédiaire'),
    'beginner' => const Msg('Beginner', 'Débutant'),
    'product_manager' => const Msg('Product manager', 'Gestion de produit'),
    'sales' => const Msg('Sales', 'Ventes'),
    'engineer' => const Msg('Engineering', 'Ingénierie'),
    'marketer' => const Msg('Marketing', 'Marketing'),
    'general' => const Msg('General', 'Général'),
    _ => Msg(code, code),
  };
}
