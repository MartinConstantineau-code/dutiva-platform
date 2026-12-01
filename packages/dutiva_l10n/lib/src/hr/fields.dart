part of '../../hr.dart';

/// Labels for the core's schema-driven HR records (`hr_more`), keyed
/// `<kind>`, `<kind>.add`, `<kind>.<field>` and `<kind>.<field>.<value>`.
/// All [FR self-authored].
abstract final class HrFields {
  /// The label for [key], or null when the catalogue has none.
  static Msg? of(String key) => _labels[key];

  /// The label for [key], or the key itself in both languages.
  static Msg label(String key) => _labels[key] ?? Msg(key, key);

  static const empty = Msg('Nothing here yet.', 'Rien pour l’instant.');
  static const yes = Msg('Yes', 'Oui');
  static const no = Msg('No', 'Non');
  static const linesHint = Msg('One per line', 'Un par ligne');
  static const forPerson = Msg('For', 'Pour');
  static const all = Msg('Everyone', 'Tout le monde');
  static const fixed = Msg(
    'Saved notes are kept as written; add a new one to say more.',
    'Les notes enregistrées restent telles quelles; ajoutez-en une pour préciser.',
  );
  static const postings = Msg('Job postings', 'Offres d’emploi');
  static const candidates = Msg('Candidates', 'Candidats');

  static const _labels = <String, Msg>{
    // A person's notes.
    'employee_note': Msg('Notes', 'Notes'),
    'employee_note.add': Msg('Add a note', 'Ajouter une note'),
    'employee_note.body': Msg('Note', 'Note'),
    // Leaves.
    'leave': Msg('Leaves', 'Congés'),
    'leave.add': Msg('Add a leave', 'Ajouter un congé'),
    'leave.leave_type': Msg('Kind of leave', 'Type de congé'),
    'leave.is_protected': Msg('Job-protected leave', 'Congé avec protection d’emploi'),
    'leave.start_date': Msg('Starts', 'Début'),
    'leave.expected_return_date': Msg('Expected back', 'Retour prévu'),
    'leave.ended_on': Msg('Ended', 'Fin'),
    // Onboarding.
    'onboarding_task': Msg('Onboarding', 'Intégration'),
    'onboarding_task.add': Msg('Add a step', 'Ajouter une étape'),
    'onboarding_task.title': Msg('Step', 'Étape'),
    'onboarding_task.due_date': Msg('Due', 'Échéance'),
    'onboarding_task.completed': Msg('Done', 'Fait'),
    'onboarding_task.assignee_employee_id': Msg('Who helps', 'Qui accompagne'),
    'onboarding_task.notes': Msg('Notes', 'Notes'),
    // Reviews.
    'review': Msg('Performance reviews', 'Évaluations du rendement'),
    'review.add': Msg('Add a review', 'Ajouter une évaluation'),
    'review.review_date': Msg('Review date', 'Date de l’évaluation'),
    'review.rating': Msg('Overall', 'Appréciation globale'),
    'review.rating.exceeds': Msg('Exceeds expectations', 'Dépasse les attentes'),
    'review.rating.meets': Msg('Meets expectations', 'Répond aux attentes'),
    'review.rating.needs_improvement': Msg(
      'Needs support to improve',
      'A besoin de soutien pour progresser',
    ),
    'review.rating.unrated': Msg('Not rated', 'Non évalué'),
    'review.goals': Msg('Goals', 'Objectifs'),
    'review.notes': Msg('Notes', 'Notes'),
    'review.next_review_date': Msg('Next review', 'Prochaine évaluation'),
    // Expiring certifications and documents.
    'expiry': Msg('Certifications and expiries', 'Certifications et échéances'),
    'expiry.add': Msg('Add a certification or expiry', 'Ajouter une certification ou une échéance'),
    'expiry.name': Msg('Name', 'Nom'),
    'expiry.kind': Msg('Kind', 'Type'),
    'expiry.kind.certification': Msg('Certification', 'Certification'),
    'expiry.kind.document': Msg('Document', 'Document'),
    'expiry.expiry_date': Msg('Expires', 'Expire le'),
    // Compensation.
    'compensation': Msg('Compensation', 'Rémunération'),
    'compensation.add': Msg('Add a pay record', 'Ajouter un relevé de rémunération'),
    'compensation.base_salary': Msg('Base salary', 'Salaire de base'),
    'compensation.band': Msg('Pay band', 'Échelle salariale'),
    'compensation.band_midpoint': Msg('Band midpoint', 'Point milieu de l’échelle'),
    'compensation.effective_date': Msg('Effective', 'En vigueur le'),
    'compensation.note': Msg('Note', 'Note'),
    // Job postings.
    'job_posting': Msg('Job postings', 'Offres d’emploi'),
    'job_posting.add': Msg('Add a posting', 'Ajouter une offre'),
    'job_posting.title': Msg('Job title', 'Titre du poste'),
    'job_posting.department': Msg('Department', 'Service'),
    'job_posting.location': Msg('Location', 'Lieu'),
    'job_posting.type': Msg('Type (full time, contract…)', 'Type (temps plein, contrat…)'),
    'job_posting.status': Msg('Status', 'Statut'),
    'job_posting.status.draft': Msg('Draft', 'Brouillon'),
    'job_posting.status.active': Msg('Open', 'Ouverte'),
    'job_posting.status.closed': Msg('Closed', 'Fermée'),
    'job_posting.description': Msg('About the role', 'À propos du poste'),
    'job_posting.responsibilities': Msg('Responsibilities', 'Responsabilités'),
    'job_posting.requirements': Msg('Requirements', 'Exigences'),
    'job_posting.benefits': Msg('Benefits', 'Avantages'),
    'job_posting.work_sample_scenario': Msg('Work sample', 'Mise en situation'),
    'job_posting.salary_min': Msg('Pay from', 'Rémunération de'),
    'job_posting.salary_max': Msg('Pay to', 'Rémunération à'),
    'job_posting.salary_period': Msg('Per', 'Par'),
    'job_posting.salary_period.year': Msg('Year', 'Année'),
    'job_posting.salary_period.hour': Msg('Hour', 'Heure'),
    'job_posting.closing_date': Msg('Closes', 'Date limite'),
    // Candidates.
    'candidate': Msg('Candidates', 'Candidats'),
    'candidate.add': Msg('Add a candidate', 'Ajouter un candidat'),
    'candidate.name': Msg('Name', 'Nom'),
    'candidate.email': Msg('Email', 'Courriel'),
    'candidate.phone': Msg('Phone', 'Téléphone'),
    'candidate.location': Msg('Location', 'Lieu'),
    'candidate.position': Msg('Position', 'Poste visé'),
    'candidate.current_role': Msg('Current role', 'Poste actuel'),
    'candidate.years_experience': Msg('Years of experience', 'Années d’expérience'),
    'candidate.work_authorization': Msg('Work authorization', 'Autorisation de travail'),
    'candidate.work_authorization.authorized': Msg(
      'Authorized to work in Canada',
      'Autorisé à travailler au Canada',
    ),
    'candidate.work_authorization.needs_sponsorship': Msg(
      'Needs sponsorship',
      'A besoin d’un parrainage',
    ),
    'candidate.work_authorization.unknown': Msg('Not known yet', 'Pas encore connue'),
    'candidate.status': Msg('Stage', 'Étape'),
    'candidate.status.application': Msg('Applied', 'Candidature reçue'),
    'candidate.status.basic_qualified': Msg('Meets the basics', 'Répond aux exigences de base'),
    'candidate.status.evidence_qualified': Msg('Evidence reviewed', 'Preuves examinées'),
    'candidate.status.work_sample': Msg('Work sample', 'Mise en situation'),
    'candidate.status.interview': Msg('Interview', 'Entrevue'),
    'candidate.status.hired': Msg('Hired', 'Embauché'),
    'candidate.status.rejected': Msg('Not moving forward', 'Candidature non retenue'),
    'candidate.resume': Msg('Résumé', 'CV'),
    'candidate.compensation_expectations': Msg('Pay expectations', 'Attentes salariales'),
    'candidate.applied_date': Msg('Applied on', 'Date de candidature'),
    // Wellbeing.
    'wellbeing': Msg('Wellbeing initiatives', 'Initiatives de bien-être'),
    'wellbeing.add': Msg('Add an initiative', 'Ajouter une initiative'),
    'wellbeing.name': Msg('Name', 'Nom'),
    'wellbeing.kind': Msg('Kind', 'Type'),
    'wellbeing.kind.eap': Msg('Employee assistance program', 'Programme d’aide aux employés'),
    'wellbeing.kind.training': Msg('Training', 'Formation'),
    'wellbeing.kind.policy': Msg('Policy', 'Politique'),
    'wellbeing.kind.check_in': Msg('Check-ins', 'Points de contact'),
    'wellbeing.kind.accommodation_support': Msg(
      'Accommodation support',
      'Soutien aux mesures d’adaptation',
    ),
    'wellbeing.kind.other': Msg('Other', 'Autre'),
    'wellbeing.status': Msg('Status', 'Statut'),
    'wellbeing.status.planned': Msg('Planned', 'Prévue'),
    'wellbeing.status.active': Msg('Running', 'En cours'),
    'wellbeing.status.paused': Msg('Paused', 'En pause'),
    'wellbeing.status.retired': Msg('Ended', 'Terminée'),
    'wellbeing.owner': Msg('Who owns it', 'Responsable'),
    'wellbeing.review_date': Msg('Review on', 'Révision le'),
    'wellbeing.note': Msg('Note', 'Note'),
    // Communications log.
    'communication': Msg('Message log', 'Journal des messages'),
    'communication.add': Msg('Log a message', 'Consigner un message'),
    'communication.title': Msg('What it’s about', 'Objet'),
    'communication.audience': Msg('Who it’s for', 'Destinataires'),
    'communication.channel': Msg('How', 'Moyen'),
    'communication.channel.email': Msg('Email', 'Courriel'),
    'communication.channel.meeting': Msg('Meeting', 'Réunion'),
    'communication.channel.intranet': Msg('Intranet', 'Intranet'),
    'communication.channel.letter': Msg('Letter', 'Lettre'),
    'communication.channel.other': Msg('Other', 'Autre'),
    'communication.status': Msg('Status', 'Statut'),
    'communication.status.draft': Msg('Draft', 'Brouillon'),
    'communication.status.scheduled': Msg('Scheduled', 'Planifié'),
    'communication.status.sent': Msg('Sent', 'Envoyé'),
    'communication.scheduled_for': Msg('Scheduled for', 'Prévu le'),
    'communication.sent_on': Msg('Sent on', 'Envoyé le'),
    'communication.template_tid': Msg('Template used', 'Modèle utilisé'),
    'communication.note': Msg('Note', 'Note'),
  };
}
