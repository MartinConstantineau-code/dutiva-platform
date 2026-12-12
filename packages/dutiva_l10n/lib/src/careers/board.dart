part of '../../careers.dart';

/// The board, a posting, applying, and the candidate's applications.
abstract final class CareersBoard {
  static const title = Msg('Find your next role', 'Trouvez votre prochain poste');
  static const subtitle = Msg(
    'Browse open positions from Canadian employers hiring through Dutiva.',
    'Parcourez les postes ouverts offerts par les employeurs canadiens via Dutiva.',
  );
  static const search = Msg(
    'Search by title, department, or location…',
    'Rechercher par titre, département ou lieu…',
  );
  static const empty = Msg('No open positions right now.', 'Aucun poste ouvert pour le moment.');
  static const emptyBody = Msg(
    'New roles are posted regularly — create a free candidate profile and you can apply the moment one opens.',
    'De nouveaux postes sont publiés régulièrement — créez un profil candidat gratuit et vous pourrez postuler dès qu’un poste est publié.',
  );
  static const noResults = Msg(
    'No open positions match your search.',
    'Aucun poste ouvert ne correspond à votre recherche.',
  );
  static const noResultsBody = Msg(
    'Try different keywords or check back soon — new roles are posted regularly.',
    'Essayez d’autres mots-clés ou revenez bientôt — de nouveaux postes sont publiés régulièrement.',
  );
  static const clearAll = Msg('Clear all filters', 'Effacer tous les filtres');
  static const filters = Msg('Filter open roles', 'Filtrer les postes ouverts');
  static const location = Msg('Location', 'Lieu');
  static const locationAll = Msg('All locations', 'Tous les lieux');
  static const workplace = Msg('Work arrangement', 'Mode de travail');
  static const workplaceAll = Msg('All arrangements', 'Tous les modes');
  static const employer = Msg('Employer', 'Employeur');
  static const employerAll = Msg('All employers', 'Tous les employeurs');
  static const department = Msg('Department', 'Service');
  static const departmentAll = Msg('All departments', 'Tous les départements');
  static const salary = Msg('Minimum salary', 'Salaire minimum');
  static const salaryAll = Msg('Any salary', 'Tous les salaires');
  static const sort = Msg('Sort by', 'Trier par');
  static const newest = Msg('Newest first', 'Plus récents d’abord');
  static const relevance = Msg('Best match', 'Pertinence');
  static const found = Msg('{count} roles found', '{count} postes trouvés');
  static const foundOne = Msg('{count} role found', '{count} poste trouvé');
  static const posted = Msg('Posted', 'Publié');
  static const closes = Msg('Closes', 'Clôture');

  /// A workplace code in words.
  static Msg workplaceName(String code) => switch (code) {
    'remote' => const Msg('Remote', 'À distance'),
    'hybrid' => const Msg('Hybrid', 'Hybride'),
    _ => const Msg('On-site', 'Sur place'),
  };

  // A posting.
  static const notFound = Msg(
    'This position is no longer available.',
    'Ce poste n’est plus disponible.',
  );
  static const notFoundBody = Msg(
    'It may have been closed or filled. Browse other open roles.',
    'Il a peut-être été fermé ou pourvu. Parcourez les autres postes ouverts.',
  );
  static const requirements = Msg('Requirements', 'Exigences');
  static const responsibilities = Msg('Responsibilities', 'Responsabilités');
  static const benefits = Msg('Benefits', 'Avantages');
  static const about = Msg('About {employer}', 'À propos de {employer}');
  static const aboutRole = Msg('About the role', 'À propos du poste');
  static const salaryLabel = Msg('Salary', 'Salaire');
  static const employment = Msg('Employment type', 'Type d’emploi');
  static const applyCta = Msg('Apply to this role', 'Postuler à ce poste');
  static const perYear = Msg('/yr', '/an');
  static const perHour = Msg('/hr', '/h');

  // Applying.
  static const applyTitle = Msg('Apply to', 'Postuler à');
  static const applyIntro = Msg(
    'Review your information and submit your application.',
    'Vérifiez vos informations et soumettez votre candidature.',
  );
  static const coverLetter = Msg('Cover letter (optional)', 'Lettre de motivation (facultative)');
  static const coverLetterHint = Msg(
    'Why are you a good fit for this role?',
    'Pourquoi êtes-vous un bon candidat pour ce poste?',
  );
  static const resume = Msg('Résumé', 'CV');
  static const resumeFromProfile = Msg(
    // [FR self-authored]
    'We’ll send your profile’s résumé unless you change it here.',
    'Nous enverrons le CV de votre profil, à moins que vous le modifiiez ici.',
  );
  static const submit = Msg('Submit application', 'Soumettre la candidature');
  static const confirmTitle = Msg('Review and submit', 'Vérifiez et envoyez');
  static const confirmBody = Msg(
    'Your profile, résumé, and any cover letter go to {employer} as one application.',
    'Votre profil, votre CV et votre lettre de motivation sont envoyés à {employer} en une seule candidature.',
  );
  static const confirmSubmit = Msg('Confirm and submit', 'Confirmer et envoyer');
  static const submitted = Msg(
    'Application recorded',
    'Candidature enregistrée',
  ); // [FR self-authored]
  static const submittedBody = Msg(
    // [FR self-authored]
    'Your application is on this device and goes to {employer} at the next sync. Track its status in your applications.',
    'Votre candidature est sur cet appareil et sera envoyée à {employer} à la prochaine synchronisation. Suivez son état dans vos candidatures.',
  );
  static const alreadyApplied = Msg(
    'You’ve already applied to this role.',
    'Vous avez déjà postulé à ce poste.',
  );
  static const profileRequired = Msg(
    'Complete your profile before applying.',
    'Complétez votre profil avant de postuler.',
  );
  static const profileRequiredCta = Msg('Go to profile', 'Aller au profil');

  // The candidate's applications.
  static const yourApplications = Msg('Your applications', 'Vos candidatures');
  static const noApplications = Msg(
    'You haven’t applied to any roles yet.',
    'Vous n’avez pas encore postulé à un poste.',
  );
  static const browse = Msg('Browse open jobs', 'Parcourir les emplois ouverts');
  static const applied = Msg('Applied', 'Candidature envoyée');
  static const postingClosed = Msg('Posting no longer listed', 'L’offre n’est plus affichée');
  static const viewPosting = Msg('View job posting', 'Voir l’offre');
  static const withdraw = Msg('Withdraw', 'Retirer');
  static const withdrawAsk = Msg(
    'Withdraw this application? This can’t be undone.',
    'Retirer cette candidature? Cette action est irréversible.',
  );
  static const withdrawn = Msg('Application withdrawn.', 'Candidature retirée.');
  static const sentResume = Msg('Résumé as sent', 'CV tel qu’envoyé'); // [FR self-authored]

  /// An application's status, the words both sides use.
  static Msg status(String code) => switch (code) {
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
}
