// Which of HR's 50 document templates each plan includes (the founder,
// 2026-11-30): Free has the core templates only, and each plan up adds the
// ones that make sense for its size of employer (Starter up to 10 active
// employees, Growth up to 50, Professional up to 100); Scale and Partner
// have all 50. Each plan includes everything below it. ADR-0033, Amended
// 2026-11-30.
//
// The names are the templates page's own (content/hr/pricing.json, from the
// HR repo's catalogue of 50: T01 to T50, T17 to T20 from its
// customTemplates.ts) and the platform core's (data/hr_templates.json, which
// has 46: its export leaves T17 to T20 out). test/site_test.dart holds that
// every template in either has a tier here, in both languages, that Free
// holds only core ones, and that the plans' words match the counts.

import 'site.dart';

/// The plan a template first comes with.
enum TemplateTier {
  free,
  starter,
  growth,
  professional,
  scale;

  /// The plan's name in the templates' plan line.
  Msg get label => switch (this) {
    TemplateTier.free => const Msg('Every plan', 'Tous les forfaits'),
    TemplateTier.starter => const Msg('Starter and up', 'Starter et plus'),
    TemplateTier.growth => const Msg('Growth and up', 'Growth et plus'),
    TemplateTier.professional => const Msg('Professional and up', 'Professional et plus'),
    TemplateTier.scale => const Msg('Scale and Partner', 'Scale et Partner'),
  }; // [FR self-authored]

  /// The heading of this tier's list on the pricing page.
  Msg get heading => switch (this) {
    TemplateTier.free => const Msg('Free: the core templates', 'Gratuit : les modèles de base'),
    TemplateTier.starter => const Msg(
      'Starter adds: teams up to 10',
      'Starter ajoute : équipes de 10 personnes ou moins',
    ),
    TemplateTier.growth => const Msg(
      'Growth adds: teams up to 50',
      'Growth ajoute : équipes de 50 personnes ou moins',
    ),
    TemplateTier.professional => const Msg(
      'Professional adds: teams up to 100',
      'Professional ajoute : équipes de 100 personnes ou moins',
    ),
    TemplateTier.scale => const Msg(
      'Scale and Partner add: the rest',
      'Scale et Partner ajoutent : le reste',
    ),
  }; // [FR self-authored]
}

class HrTemplate {
  const HrTemplate(this.name, this.tier);
  final Msg name;
  final TemplateTier tier;
}

const hrTemplates = [
  // Free: what any employer needs to hire, set the terms, keep the rules
  // the law asks of everyone, and end employment properly. Only templates
  // the library marks core (`core: true` in core/dutiva-core's
  // data/hr_templates.json); the tests hold it.
  HrTemplate(
    Msg('Offer of employment letter (Ontario)', 'Lettre d’offre d’emploi (Ontario)'),
    TemplateTier.free,
  ),
  HrTemplate(Msg('Québec offer letter', 'Lettre d’offre — Québec'), TemplateTier.free),
  HrTemplate(
    Msg('Employment agreement (Ontario)', 'Contrat de travail (Ontario)'),
    TemplateTier.free,
  ),
  HrTemplate(Msg('Confidentiality agreement', 'Entente de confidentialité'), TemplateTier.free),
  HrTemplate(
    Msg('Vacation & leave policy', 'Politique de vacances et de congés'),
    TemplateTier.free,
  ),
  HrTemplate(
    Msg('Respectful workplace policy', 'Politique sur le respect en milieu de travail'),
    TemplateTier.free,
  ),
  HrTemplate(
    Msg('Probationary period review', 'Évaluation de la période de probation'),
    TemplateTier.free,
  ),
  HrTemplate(Msg('Resignation acceptance', 'Acceptation de démission'), TemplateTier.free),
  HrTemplate(
    Msg('Termination letter (without cause)', 'Lettre de cessation d’emploi (sans motif)'),
    TemplateTier.free,
  ),
  HrTemplate(
    Msg('Record of Employment preparation', 'Préparation du relevé d’emploi'),
    TemplateTier.free,
  ),

  // Starter, up to 10: hiring a few people well, the first standing rules,
  // a first warning, and an accommodation request answered.
  HrTemplate(
    Msg('Independent contractor agreement', 'Contrat de travailleur autonome'),
    TemplateTier.starter,
  ),
  HrTemplate(Msg('Leave request form', 'Formulaire de demande de congé'), TemplateTier.starter),
  HrTemplate(
    Msg('Candidate rejection letter', 'Lettre de refus de candidature'),
    TemplateTier.starter,
  ),
  HrTemplate(Msg('Onboarding package', 'Trousse d’intégration'), TemplateTier.starter),
  HrTemplate(Msg('Code of conduct', 'Code de conduite'), TemplateTier.starter),
  HrTemplate(
    Msg('Remote & hybrid work policy', 'Politique de télétravail et hybride'),
    TemplateTier.starter,
  ),
  HrTemplate(
    Msg('Expense reimbursement policy', 'Politique de remboursement des dépenses'),
    TemplateTier.starter,
  ),
  HrTemplate(Msg('Written warning', 'Avertissement écrit'), TemplateTier.starter),
  HrTemplate(
    Msg('Promotion & salary adjustment', 'Promotion et ajustement salarial'),
    TemplateTier.starter,
  ),
  HrTemplate(
    Msg('Return from leave confirmation', 'Confirmation de retour de congé'),
    TemplateTier.starter,
  ),
  HrTemplate(
    Msg('Accommodation request form', 'Formulaire de demande d’accommodement'),
    TemplateTier.starter,
  ),
  HrTemplate(
    Msg('Accommodation request response', 'Réponse à une demande d’accommodement'),
    TemplateTier.starter,
  ),
  HrTemplate(Msg('Reference letter', 'Lettre de recommandation'), TemplateTier.starter),
  HrTemplate(Msg('Offboarding checklist', 'Liste de vérification de départ'), TemplateTier.starter),

  // Growth, up to 50: a handbook and written policies (Ontario asks for some
  // at 25 employees), managers' tools, the full accommodation file,
  // separations with a release or a layoff, and the group termination
  // notice, which the library marks required from 50 employees, Growth's
  // own limit.
  HrTemplate(
    Msg('Employee handbook (Ontario)', 'Manuel de l’employé (Ontario)'),
    TemplateTier.growth,
  ),
  HrTemplate(Msg('Attendance policy', 'Politique de présence au travail'), TemplateTier.growth),
  HrTemplate(Msg('Sick leave policy', 'Politique de congé de maladie'), TemplateTier.growth),
  HrTemplate(Msg('Policy template', 'Modèle de politique'), TemplateTier.growth),
  HrTemplate(
    Msg('Policy introduction memo', 'Note d’introduction d’une politique'),
    TemplateTier.growth,
  ),
  HrTemplate(
    Msg('Policy acknowledgement form', 'Formulaire d’accusé de réception de politiques'),
    TemplateTier.growth,
  ),
  HrTemplate(
    Msg('Policy update notification', 'Avis de mise à jour d’une politique'),
    TemplateTier.growth,
  ),
  HrTemplate(
    Msg('Performance improvement plan (PIP)', 'Plan d’amélioration du rendement (PAR)'),
    TemplateTier.growth,
  ),
  HrTemplate(
    Msg('Restrictive covenants agreement', 'Entente de clauses restrictives'),
    TemplateTier.growth,
  ),
  HrTemplate(Msg('Accommodation plan', 'Plan d’accommodement'), TemplateTier.growth),
  HrTemplate(
    Msg('Medical information request letter', 'Lettre de demande de renseignements médicaux'),
    TemplateTier.growth,
  ),
  HrTemplate(Msg('Full & final release', 'Quittance complète et finale'), TemplateTier.growth),
  HrTemplate(Msg('Temporary layoff notice', 'Avis de mise à pied temporaire'), TemplateTier.growth),
  HrTemplate(Msg('Salary review letter', 'Lettre de révision salariale'), TemplateTier.growth),
  HrTemplate(Msg('Departure announcement', 'Annonce de départ'), TemplateTier.growth),
  HrTemplate(
    Msg('Group termination notice', 'Avis de licenciement collectif'),
    TemplateTier.growth,
  ),

  // Professional, up to 100: investigations, undue hardship, total
  // compensation, wellbeing plans and incidents.
  HrTemplate(
    Msg('Workplace investigation report', 'Rapport d’enquête en milieu de travail'),
    TemplateTier.professional,
  ),
  HrTemplate(
    Msg('Investigation notice to a participant', 'Avis d’enquête à une personne participante'),
    TemplateTier.professional,
  ),
  HrTemplate(
    Msg('Accommodation documentation', 'Documentation d’accommodement'),
    TemplateTier.professional,
  ),
  HrTemplate(
    Msg('Undue hardship assessment', 'Évaluation de la contrainte excessive'),
    TemplateTier.professional,
  ),
  HrTemplate(
    Msg('Total compensation summary', 'Sommaire de la rémunération globale'),
    TemplateTier.professional,
  ),
  HrTemplate(
    Msg('Wellness action plan', 'Plan d’action pour le bien-être'),
    TemplateTier.professional,
  ),
  HrTemplate(
    Msg('Incident communication', 'Communication à la suite d’un incident'),
    TemplateTier.professional,
  ),

  // Scale and Partner, 101 to 250 and more: restructuring across teams.
  HrTemplate(
    Msg('Layoff announcement script', 'Script d’annonce de licenciements'),
    TemplateTier.scale,
  ),
  HrTemplate(
    Msg('Team restructuring announcement', 'Annonce de réorganisation d’équipe'),
    TemplateTier.scale,
  ),
  HrTemplate(
    Msg(
      'Employee FAQ — layoff & restructuring',
      'FAQ pour les employés — licenciements et réorganisation',
    ),
    TemplateTier.scale,
  ),
];

/// How many templates a plan at [tier] includes: its own and every tier's
/// below it.
int templatesUpTo(TemplateTier tier) => hrTemplates.where((t) => t.tier.index <= tier.index).length;

/// The tier of a template by its name in either language, for the
/// templates page's plan line.
TemplateTier? tierOf(String name) {
  for (final t in hrTemplates) {
    if (t.name.en == name || t.name.fr == name) return t.tier;
  }
  return null;
}
