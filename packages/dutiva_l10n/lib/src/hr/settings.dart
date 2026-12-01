part of '../../hr.dart';

/// The organization's settings, the team and billing (ADR-0020). All
/// [FR self-authored].
abstract final class HrSettings {
  static const organization = Msg('Organization profile', 'Profil de l’organisation');
  static const team = Msg('Team and access', 'Équipe et accès');
  static const billing = Msg('Plan and billing', 'Forfait et facturation');

  static const name = Msg('Name', 'Nom');
  static const legalName = Msg('Legal name', 'Nom légal');
  static const website = Msg('Website', 'Site Web');
  static const industry = Msg('Industry', 'Secteur');
  static const mainJurisdiction = Msg('Main jurisdiction', 'Compétence principale');
  static const jurisdictions = Msg('Where you have people', 'Où se trouvent vos employés');
  static const language = Msg('Documents in', 'Documents en');
  static const both = Msg('English and French', 'Anglais et français');
  static const modules = Msg('Areas you use', 'Sections utilisées');
  static const modulesNote = Msg(
    'An area turned off is hidden for everyone in the organization. Its records stay.',
    'Une section désactivée est masquée pour toute l’organisation. Ses dossiers sont conservés.',
  );
  static const reviewDays = Msg(
    'Review policies every (days)',
    'Réviser les politiques tous les (jours)',
  );
  static const reminderDays = Msg(
    'Remind signers every (days)',
    'Relancer les signataires tous les (jours)',
  );
  static const badDays = Msg(
    'Policies: 30 to 365 days. Reminders: 1 to 14 days.',
    'Politiques : de 30 à 365 jours. Relances : de 1 à 14 jours.',
  );

  static const members = Msg('Members', 'Membres');
  static const invited = Msg('Invited', 'Invitations');
  static const invite = Msg('Invite someone', 'Inviter une personne');
  static const inviteEmail = Msg('Their email', 'Son courriel');
  static const role = Msg('Role', 'Rôle');
  static const sendInvite = Msg('Send the invitation', 'Envoyer l’invitation');
  static const inviteSent = Msg(
    'Invitation sent. They join when they sign in with that email.',
    'Invitation envoyée. La personne se joint en se connectant avec ce courriel.',
  );
  static const inviteNotEmailed = Msg(
    'Invitation saved, but the email didn’t go. They can still sign in with that address to join.',
    'Invitation enregistrée, mais le courriel n’est pas parti. La personne peut quand même se connecter avec cette adresse pour se joindre.',
  );
  static const revoke = Msg('Withdraw', 'Retirer');
  static const remove = Msg('Remove from the organization', 'Retirer de l’organisation');
  static const you = Msg('You', 'Vous');
  static const scope = Msg('Areas they may open', 'Sections accessibles');
  static const scopeNote = Msg(
    'For consultants and viewers. None chosen means every area.',
    'Pour les consultants et les observateurs. Aucune sélection veut dire toutes les sections.',
  );
  static const until = Msg('Access until', 'Accès jusqu’au');
  static const teamNeedsNetwork = Msg(
    'The team is managed online. Connect, then try again.',
    'L’équipe se gère en ligne. Connectez-vous, puis réessayez.',
  );
  static const notYourself = Msg(
    'You can’t change your own access here. Ask another owner or admin.',
    'Vous ne pouvez pas modifier votre propre accès ici. Demandez à un autre propriétaire ou administrateur.',
  );
  static const ownersOnly = Msg(
    'Only an owner can make, change or remove an owner.',
    'Seul un propriétaire peut nommer, modifier ou retirer un propriétaire.',
  );

  static const roleOwner = Msg('Owner', 'Propriétaire');
  static const roleAdmin = Msg('Admin', 'Administrateur');
  static const roleManager = Msg('Manager', 'Gestionnaire');
  static const roleProfessional = Msg('HR professional', 'Professionnel RH');
  static const roleMember = Msg('Member', 'Membre');
  static const roleConsultant = Msg('Consultant', 'Consultant');
  static const roleViewer = Msg('Viewer', 'Observateur');

  static const currentPlan = Msg('Current plan', 'Forfait actuel');
  static const planFree = Msg('Free', 'Gratuit');
  static const planStarter = Msg('Starter', 'Starter');
  static const planGrowth = Msg('Growth', 'Growth');
  static const planPro = Msg('Professional', 'Professional');
  static const monthly = Msg('Monthly', 'Mensuel');
  static const annual = Msg('Yearly', 'Annuel');
  static const choose = Msg('Choose {plan}', 'Choisir {plan}');
  static const manage = Msg('Manage billing', 'Gérer la facturation');
  static const billingNote = Msg(
    'Payment happens on Stripe, in your browser. Your plan changes here once Stripe confirms it.',
    'Le paiement se fait sur Stripe, dans votre navigateur. Votre forfait change ici dès que Stripe le confirme.',
  );
  static const billingNeedsNetwork = Msg(
    'Billing needs a connection.',
    'La facturation demande une connexion.',
  );
  static const pricing = Msg('Compare plans', 'Comparer les forfaits');
}
