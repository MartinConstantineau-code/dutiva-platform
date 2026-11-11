// Ported from the Wellness web app (Wellness repo, commit c04af9f):
// src/i18n/messages/community.ts, and the community rules (policy v1, as
// seeded in 20261023000006); the web key is beside each entry. Text as the
// web ships it; its French is self-authored, so it needs the same review
// here before release.
//
// The member appears only by their handle. Crisis is met with support,
// never a violation frame (Wellness docs/wiki/Moderation.md).

part of '../../wellness.dart';

/// The community: rooms, posts, handles and what the server decided.
abstract final class WellnessCommunity {
  static const brand = Msg('Community', 'Communauté'); // comm_brand
  static const tagline = Msg(
    'A quiet place to be around people who get it.',
    'Un endroit calme pour être parmi des gens qui comprennent.',
  ); // comm_tagline
  static const anonNote = Msg(
    'You appear here only by your handle — never your name or record.',
    'Vous apparaissez ici uniquement sous votre pseudo — jamais votre nom ni votre dossier.',
  ); // comm_anon_note
  static const waysTitle = Msg('How we are here', 'Notre façon d’être ici'); // comm_ways_t

  /// The three ways (comm_way_N_t, comm_way_N_d).
  static const ways = [
    (
      Msg('Listen first', 'Écouter d’abord'),
      Msg('Read to understand, not to fix.', 'Lire pour comprendre, pas pour réparer.'),
    ),
    (
      Msg('Speak from your own day', 'Parler de sa propre journée'),
      Msg(
        '“What helped me was…” lands softer than advice.',
        '« Ce qui m’a aidé… » se reçoit mieux qu’un conseil.',
      ),
    ),
    (
      Msg('Take what helps', 'Prendre ce qui aide'),
      Msg(
        'Leave the rest. You can step away any time.',
        'Laisser le reste. Vous pouvez vous retirer quand vous voulez.',
      ),
    ),
  ];

  // Rooms.
  static const rooms = Msg('Rooms', 'Salles'); // spaces_title
  static const join = Msg('Join', 'Rejoindre'); // space_join
  static const joined = Msg('Joined', 'Membre'); // space_joined
  static const publicBadge = Msg(
    'Open to all members',
    'Ouvert à tous les membres',
  ); // space_public_badge
  static const leave = Msg('Leave', 'Quitter'); // space_leave
  static const promptLabel = Msg('Room prompt', 'Sujet du salon'); // space_prompt_label
  static const roomEmpty = Msg(
    'Nothing here yet. The first honest thing is usually the hardest.',
    'Rien ici pour l’instant. La première chose honnête est souvent la plus dure.',
  ); // space_empty
  static const allRooms = Msg('All rooms', 'Toutes les salles'); // space_back
  static const older = Msg('Show older posts', 'Afficher les messages plus anciens'); // comm_older
  static const threadEmptyInvite = Msg(
    'No replies yet. If something here landed with you, a few kind words can mean a lot.',
    'Pas encore de réponse. Si quelque chose ici vous a touché, quelques mots bienveillants peuvent compter beaucoup.',
  ); // thread_empty_invite
  static const threadEmpty = Msg('No replies yet.', 'Pas encore de réponse.'); // thread_empty
  static const replyOne = Msg('{n} reply', '{n} réponse'); // reply_count_one
  static const replyMany = Msg('{n} replies', '{n} réponses'); // reply_count_many

  // Writing.
  static const composerThread = Msg(
    'What’s true for you right now?',
    'Qu’est-ce qui est vrai pour vous en ce moment ?',
  ); // composer_thread_ph
  static const composerSpace = Msg(
    'Write when you’re ready…',
    'Écrivez quand vous le souhaitez.',
  ); // composer_space_ph
  static const composerReply = Msg(
    'Add something kind or true…',
    'Ajoutez quelque chose de gentil ou de vrai…',
  ); // composer_reply_ph
  static const post = Msg('Post', 'Publier'); // post_send
  static const gentle = Msg(
    'Share only what feels okay to share.',
    'Partagez seulement ce qui vous semble correct de partager.',
  ); // composer_gentle
  static const charsLeft = Msg('{n} characters left', '{n} caractères restants'); // composer_left

  // A post.
  static const status = {
    'published': Msg('Posted', 'Publié'),
    'held': Msg('Under review — it shows once checked', 'En révision — visible une fois vérifié'),
    'rejected': Msg('Not posted', 'Non publié'),
    'removed': Msg('Removed', 'Retiré'),
    'hidden': Msg('Hidden after reports — under review', 'Masqué après signalements — en révision'),
    'expired': Msg('Expired — edit and resubmit', 'Expiré — modifiez et republiez'),
  }; // status_*
  static const why = Msg('Why:', 'Pourquoi :'); // status_reason_label
  static const you = Msg('You', 'Vous'); // you_chip
  static const edited = Msg('edited', 'modifié'); // edited_chip
  static const dutiva = Msg('Dutiva', 'Dutiva'); // prompt_chip
  static const bot = Msg('bot', 'bot'); // bot_badge
  static const pinned = Msg('Pinned', 'Épinglé'); // post_pinned
  static const delete = Msg('Delete', 'Supprimer'); // post_delete
  static const reply = Msg('Reply', 'Répondre'); // post_reply

  // Reporting.
  static const report = Msg('Report', 'Signaler'); // report_cta
  static const reportTitle = Msg('Report this', 'Signaler ceci'); // report_title
  static const reportReasons = {
    'harm': Msg('Someone could get hurt', 'Quelqu’un pourrait se faire du mal'),
    'abuse': Msg('Harassment or hate', 'Harcèlement ou haine'),
    'privacy': Msg('Personal details', 'Informations personnelles'),
    'spam': Msg('Spam or selling', 'Spam ou vente'),
    'other': Msg('Something else', 'Autre chose'),
  }; // report_reason_*
  static const reportNote = Msg(
    'Anything that helps the review (optional)',
    'Quelque chose qui aide la révision (facultatif)',
  ); // report_note_ph
  static const reportSend = Msg('Send report', 'Envoyer le signalement'); // report_send
  static const reportSent = Msg(
    'Reported — the founder will look.',
    'Signalé — le fondateur regardera.',
  ); // report_sent

  // Support, when the server holds a post for crisis.
  static const supportTitle = Msg('That sounds heavy', 'Ça semble lourd'); // support_title
  static const supportBody = Msg(
    'If you’re thinking about hurting yourself: call or text 9-8-8 — they answer, it’s free, any time. In immediate danger, 911. Your post was held so this could reach you instead.',
    'Si vous pensez à vous faire du mal : appelez ou textez le 9-8-8 — quelqu’un répond, c’est gratuit, à toute heure. En danger immédiat, le 911. Votre publication a été retenue pour que ceci vous rejoigne plutôt.',
  ); // support_body
  static const supportMira = Msg('Talk to Mira about it', 'En parler à Mira'); // support_mira
  static const supportDismiss = Msg('Back to the rooms', 'Retour aux salles'); // support_dismiss

  // Standing and failures.
  static const muted = Msg(
    'Posting is paused on your account for now.',
    'La publication est suspendue sur votre compte pour l’instant.',
  ); // muted_notice
  static const suspended = Msg(
    'This account isn’t able to post right now.',
    'Ce compte ne peut pas publier pour l’instant.',
  ); // suspended_notice
  static const rateLimited = Msg(
    'That’s a lot for today — more space opens tomorrow.',
    'C’est beaucoup pour aujourd’hui — plus d’espace s’ouvrira demain.',
  ); // rate_limited
  static const errGeneric = Msg(
    'Something didn’t go through — try again.',
    'Quelque chose n’a pas fonctionné — réessayez.',
  ); // err_generic

  // The handle.
  static const joinTitle = Msg(
    'Choose how you’ll appear',
    'Choisissez comment vous apparaîtrez',
  ); // join_title
  static const joinBody = Msg(
    'Pick a handle — that’s all anyone in the community sees. Not your name, not your record, nothing else.',
    'Choisissez un pseudo — c’est tout ce que la communauté voit. Ni votre nom, ni votre dossier, rien d’autre.',
  ); // join_body
  static const handle = Msg('Handle', 'Pseudo'); // handle_label
  static const handleHint = Msg(
    '3–24 characters. Letters, numbers, spaces, . _ - only. No real names or contact details.',
    '3 à 24 caractères. Lettres, chiffres, espaces, . _ - seulement. Pas de vrais noms ni de coordonnées.',
  ); // handle_hint
  static const rulesCheck = Msg(
    'I’ve read the community rules',
    'J’ai lu les règles de la communauté',
  ); // handle_rules_check
  static const rulesTitle = Msg('Community rules', 'Règles de la communauté'); // rules_title
  static const joinCta = Msg('Join the community', 'Rejoindre la communauté'); // join_cta
  static const handleTaken = Msg(
    'That handle is taken — try another.',
    'Ce pseudo est déjà pris — essayez-en un autre.',
  ); // handle_taken
  static const handleErrors = {
    'too_short': Msg('At least 3 characters.', 'Au moins 3 caractères.'),
    'too_long': Msg('24 characters or fewer.', '24 caractères ou moins.'),
    'bad_chars': Msg(
      'Letters, numbers, spaces, . _ - only.',
      'Lettres, chiffres, espaces, . _ - seulement.',
    ),
    'reserved': Msg(
      'That one’s reserved — pick another.',
      'Celui-ci est réservé — choisissez-en un autre.',
    ),
    'contact': Msg('No contact details as a handle.', 'Pas de coordonnées comme pseudo.'),
    'abuse': Msg('That handle isn’t okay here.', 'Ce pseudo ne convient pas ici.'),
  }; // handle_err_*

  /// The community rules, policy v1 as seeded (the server records which
  /// version the member accepted).
  static const rules = Msg(
    'Community rules — the short version\n'
        '1. Be kind. This is a support space, not a debate stage.\n'
        '2. Share experience, not instructions. "What helped me" is welcome; telling someone to start, stop, or change a treatment is not.\n'
        '3. Keep it anonymous. No real names — yours or anyone\'s — no contact details, no identifying details.\n'
        '4. No harassment, hate, or sexual content. No spam, selling, or recruiting.\n'
        '5. In crisis? Call or text 9-8-8, or 911 if you are in immediate danger. This space is not a crisis service.\n'
        'Posts that break the rules may be held, removed, or hidden. You can appeal any removal — a person reviews it.',
    'Règles de la communauté — la version courte\n'
        '1. Soyez bienveillant·e·s. C\'est un espace de soutien, pas une arène de débat.\n'
        '2. Partagez des expériences, pas des consignes. « Ce qui m\'a aidé·e » est bienvenu; dire à quelqu\'un de commencer, d\'arrêter ou de changer un traitement ne l\'est pas.\n'
        '3. Restez anonyme. Pas de vrais noms — ni le vôtre ni celui des autres —, pas de coordonnées, pas de détails identifiants.\n'
        '4. Pas de harcèlement, de haine ni de contenu sexuel. Pas de spam, de vente ni de sollicitation.\n'
        '5. En crise ? Appelez ou textez le 9-8-8, ou le 911 en danger immédiat. Cet espace n\'est pas un service de crise.\n'
        'Les publications qui enfreignent les règles peuvent être retenues, retirées ou masquées. Vous pouvez contester tout retrait — une personne le révise.',
  );
}
