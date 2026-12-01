part of '../../ops.dart';

/// Home: the operating picture, from stored rows (`ops_home`).
abstract final class OpsHomeText {
  static const intro = Msg(
    'What’s due, what waits on you, and what changed.',
    'Ce qui est dû, ce qui vous attend et ce qui a changé.',
  ); // [FR self-authored]
  static const emptyTitle = Msg('A fresh start', 'Un nouveau départ'); // [FR self-authored]
  static const emptyBody = Msg(
    // [FR self-authored]
    'Nothing is recorded yet. Start with the people you work with, then a plan for what comes next.',
    'Rien n’est encore consigné. Commencez par les gens avec qui vous travaillez, puis un plan pour la suite.',
  );
  static const firstCompany = Msg(
    'Add your first company',
    'Ajouter une première entreprise',
  ); // [FR self-authored]
  static const firstPlan = Msg(
    'Write your first plan',
    'Rédiger un premier plan',
  ); // [FR self-authored]
  static const inviteTeam = Msg('Invite your team', 'Inviter votre équipe'); // [FR self-authored]
  static const dueToday = Msg('Due today', 'Dû aujourd’hui'); // [FR self-authored]
  static const overdue = Msg('Late', 'En retard'); // [FR self-authored]
  static const nothingDue = Msg(
    'Nothing of yours is due today.',
    'Rien à faire pour vous aujourd’hui.',
  ); // [FR self-authored]
  static const approvals = Msg(
    'Waiting on your decision',
    'En attente de votre décision',
  ); // [FR self-authored]
  static const noApprovals = Msg(
    'No approvals are waiting on you.',
    'Aucune approbation ne vous attend.',
  ); // [FR self-authored]
  static const opportunities = Msg(
    'Open opportunities',
    'Occasions ouvertes',
  ); // [FR self-authored]
  static const noOpportunities = Msg(
    'No open opportunity.',
    'Aucune occasion ouverte.',
  ); // [FR self-authored]
  static const recent = Msg('Changed lately', 'Modifiés récemment'); // [FR self-authored]
  static const noRecent = Msg(
    'No documents or entries yet.',
    'Aucun document ni fiche pour l’instant.',
  ); // [FR self-authored]
  static const filings = Msg('Filings coming due', 'Déclarations à venir'); // [FR self-authored]
  static const noFilings = Msg(
    'No filings due within 30 days.',
    'Aucune déclaration due dans les 30 prochains jours.',
  ); // [FR self-authored]
  static const notifications = Msg('Notifications', 'Notifications'); // [FR self-authored]
  static const noNotifications = Msg('Nothing new.', 'Rien de nouveau.'); // [FR self-authored]
  static const unread = Msg('{n} unread', '{n} non lues'); // [FR self-authored]
  static const unreadOne = Msg('1 unread', '1 non lue'); // [FR self-authored]
  static const markRead = Msg('Mark read', 'Marquer comme lue'); // [FR self-authored]
  static const countDue = Msg('Due today', 'Dû aujourd’hui'); // [FR self-authored]
  static const countLate = Msg('Late', 'En retard'); // [FR self-authored]
  static const countApprovals = Msg('To decide', 'À décider'); // [FR self-authored]
  static const countOpen = Msg('Open opportunities', 'Occasions ouvertes'); // [FR self-authored]
  static const recentKinds = {
    'document': Msg('Document', 'Document'), // [FR self-authored]
    'knowledge': Msg('Knowledge entry', 'Fiche de connaissances'), // [FR self-authored]
  };
}
