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
  static const rooms = Msg('Rooms', 'Salons'); // spaces_title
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
    'Qu’est-ce qui est vrai pour vous en ce moment?',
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
    'adult_required': Msg(
      'Confirm you are 18 or older to keep this name',
      'Confirmez que vous avez 18 ans ou plus pour garder ce nom',
    ), // [FR self-authored]
  }; // status_*
  static const why = Msg('Why:', 'Pourquoi :'); // status_reason_label
  static const you = Msg('You', 'Vous'); // you_chip
  static const edited = Msg('edited', 'modifié'); // edited_chip
  static const postEdit = Msg('Edit', 'Modifier'); // post_edit
  static const errNotEditable = Msg(
    'This one is waiting for a person to look at it, so it can’t be edited right now. If it was removed, you can appeal instead.',
    'Celle-ci attend qu’une personne la regarde, donc elle ne peut pas être modifiée pour l’instant. Si elle a été retirée, vous pouvez plutôt la contester.',
  ); // err_not_editable [FR self-authored]
  static const appealCta = Msg(
    'Appeal — a person looks',
    'Contester — une personne regarde',
  ); // appeal_cta
  static const appealSent = Msg(
    'Appeal sent — a person at Dutiva reviews it.',
    'Contestation envoyée — une personne chez Dutiva la révise.',
  ); // appeal_sent
  static const reportAlready = Msg('Already reported', 'Déjà signalé'); // report_already

  /// The statuses a person can be asked to look at again.
  static const appealable = {'rejected', 'removed', 'hidden', 'expired'};

  // Bot replies.
  static const botsToggle = Msg('Bot replies', 'Réponses de bots'); // bots_toggle
  static const botsToggleNote = Msg(
    'Hazelbrook is Dutiva’s helper bot in the community — always marked as a bot.',
    'Hazelbrook est le bot d’aide de Dutiva dans la communauté — toujours identifié comme bot.',
  ); // bots_toggle_note

  // The pulse on Today.
  static const pulseEyebrow = Msg('From the community', 'De la communauté'); // pulse_eyebrow
  static const pulseVisit = Msg('Open the square', 'Ouvrir la place'); // pulse_visit
  static const pulseKnownAs = Msg(
    'You appear here as {handle}.',
    'Vous y apparaissez sous « {handle} ».',
  ); // pulse_known_as
  static const pulseHandlePending = Msg(
    'Your handle is under review — reading already works.',
    'Votre pseudo est en révision — la lecture fonctionne déjà.',
  ); // pulse_handle_pending
  static const pulseInviteRead = Msg(
    'Read freely — a handle lets you write.',
    'Lisez librement — un pseudo vous permet d’écrire.',
  ); // pulse_invite_read
  static const pulseWays = Msg('Ways to be here', 'Des façons d’être ici'); // pulse_ways
  static const pulseMira = Msg('Talk with Mira', 'Parler avec Mira'); // pulse_mira
  static const pulseWeekOne = Msg(
    'One moment in the square this week.',
    'Un moment sur la place cette semaine.',
  ); // pulse_week_one
  static const pulseWeekMany = Msg(
    '{n} moments in the square this week.',
    '{n} moments sur la place cette semaine.',
  ); // pulse_week_many
  static const pulseRestricted = Msg(
    'You can post a little less for now; that eases with time.',
    'Vous pouvez publier un peu moins pour l’instant; cela s’assouplit avec le temps.',
  ); // pulse_restricted
  static const pulseRooms = Msg('From your rooms', 'Depuis vos salles'); // pulse_rooms
  static const dutiva = Msg('Dutiva', 'Dutiva'); // prompt_chip
  static const bot = Msg('bot', 'bot'); // bot_badge
  static const pinned = Msg('Pinned', 'Épinglé'); // post_pinned
  static const delete = Msg('Delete', 'Supprimer'); // post_delete
  static const reply = Msg('Reply', 'Répondre'); // post_reply

  // Searching a room.
  static const search = Msg('Search this room', 'Chercher dans cette salle'); // comm_search_ph
  static const searchNone = Msg(
    'Nothing here matches that yet.',
    'Rien ne correspond pour l’instant.',
  ); // comm_search_none
  static const searchReply = Msg('reply', 'réponse'); // comm_search_reply
  static const clearSearch = Msg('Clear search', 'Effacer la recherche'); // library_clear

  // Sharing a check-in's note to the public square (the check-in card).
  static const shareToggle = Msg(
    'Also share to the public square',
    'Partager aussi sur la place publique',
  ); // share_toggle
  static const shareAs = Msg('as {handle}', 'sous {handle}'); // share_as
  static const sharePublished = Msg(
    'Shared — it appears under your handle.',
    'Partagé — visible sous votre pseudo.',
  ); // share_published
  static const shareHeld = Msg(
    'Saved here. The public copy is under review.',
    'Enregistré ici. La version publique est en révision.',
  ); // share_held
  static const shareRejected = Msg(
    'Saved here. The public copy wasn’t posted — {reason}',
    'Enregistré ici. La version publique n’a pas été publiée — {reason}',
  ); // share_rejected
  static const shareError = Msg(
    'Saved here. The public copy didn’t go through — you can retry from the square.',
    'Enregistré ici. La version publique n’a pas abouti — réessayez depuis la place publique.',
  ); // share_error

  // Private notes.
  static const notes = Msg('Notes', 'Notes'); // notes_nav
  static const notesTitle = Msg('Private notes', 'Notes privées'); // notes_title
  static const notesSubtitle = Msg(
    'One-to-one, between handles. Private between the two of you, and checked for safety like everything here.',
    'En tête-à-tête, entre pseudos. Privées entre vous deux, et vérifiées pour la sécurité comme tout le reste ici.',
  ); // notes_subtitle
  static const noteRequests = Msg('Requests', 'Demandes'); // note_requests_t
  static const noteThreads = Msg('Conversations', 'Conversations'); // note_threads_t
  static const noteThreadsEmpty = Msg(
    'No conversations yet. When someone’s words stay with you, you can ask to write to them from their post.',
    'Pas encore de conversation. Quand les mots de quelqu’un vous restent, vous pouvez lui demander d’écrire depuis sa publication.',
  ); // note_threads_empty
  static const noteRequestLine = Msg(
    '{handle} would like to write to you',
    '{handle} aimerait vous écrire',
  ); // note_request_line
  static const noteAccept = Msg('Accept', 'Accepter'); // note_accept
  static const noteIgnore = Msg('Not now', 'Pas maintenant'); // note_ignore
  static const noteCta = Msg('Private note', 'Note privée'); // note_cta
  static const noteTo = Msg('Write to {handle}', 'Écrire à {handle}'); // note_to
  static const noteRequestHint = Msg(
    'They see it only if they accept — declining stays private.',
    'La personne ne la voit que si elle accepte — un refus reste privé.',
  ); // note_request_hint
  static const notePlaceholder = Msg(
    'Say why you’re reaching out…',
    'Dites pourquoi vous écrivez…',
  ); // note_ph
  static const noteSend = Msg('Send', 'Envoyer'); // note_send
  static const noteSentPending = Msg(
    'Sent — they’ll see it if they accept.',
    'Envoyée — la personne la verra si elle accepte.',
  ); // note_sent_pending
  static const noteSentHeld = Msg(
    'Sent — it’s under review first.',
    'Envoyée — en révision d’abord.',
  ); // note_sent_held
  static const noteErrTier = Msg(
    'Private notes open once you’ve been here a little while.',
    'Les notes privées s’ouvrent après un petit temps de présence.',
  ); // note_err_tier
  static const noteErrPending = Msg(
    'A note is already on its way between you two.',
    'Une note est déjà en route entre vous deux.',
  ); // note_err_pending
  static const noteErrThread = Msg(
    'A conversation is already open — check your notes.',
    'Une conversation est déjà ouverte — voyez vos notes.',
  ); // note_err_thread
  static const noteErrUnavailable = Msg(
    'This conversation isn’t available.',
    'Cette conversation n’est pas disponible.',
  ); // note_err_unavailable
  static const noteWith = Msg('with {handle}', 'avec {handle}'); // note_with
  static const noteThreadNote = Msg(
    'Just the two of you — screened like everything else.',
    'Juste vous deux — filtré comme tout le reste.',
  ); // note_thread_note
  static const noteBlock = Msg('Block {handle}', 'Bloquer {handle}'); // note_block
  static const noteBlockedDone = Msg(
    'Blocked — they can’t reach you again.',
    'Bloqué — cette personne ne peut plus vous écrire.',
  ); // note_blocked_done
  static const noteHidden = Msg(
    'This note is no longer visible.',
    'Cette note n’est plus visible.',
  ); // note_hidden
  static const noteHiddenOwn = Msg(
    'This note was removed by review.',
    'Cette note a été retirée lors de la révision.',
  ); // note_hidden_own
  static const noteMessage = Msg(
    'Write something kind or true…',
    'Écrivez quelque chose de gentil ou de vrai…',
  ); // note_msg_ph
  static const noteNew = Msg('New', 'Nouveau'); // note_new
  static const noteBlockedTitle = Msg('Blocked', 'Personnes bloquées'); // note_blocked_t
  static const noteUnblock = Msg('Unblock', 'Débloquer'); // note_unblock
  static const noteBlockedAnon = Msg(
    'Someone you blocked',
    'Une personne que vous avez bloquée',
  ); // note_blocked_anon
  static const noteSentTitle = Msg('Sent requests', 'Demandes envoyées'); // note_sent_t
  static const noteSentRow = Msg(
    'Your private note request',
    'Votre demande de note privée',
  ); // note_sent_row
  static const earlierNotes = Msg(
    'Show earlier messages',
    'Afficher les messages précédents',
  ); // comm_earlier_notes

  // Photos.
  static const photoAttach = Msg('Add a photo', 'Ajouter une photo'); // media_attach
  static const photoAlt = Msg(
    'Photo shared in the community',
    'Photo partagée dans la communauté',
  ); // media_alt
  static const photoRemove = Msg('Remove photo', 'Retirer la photo'); // media_remove
  static const photoReview = Msg(
    'A person reviews every photo before anyone else sees it.',
    'Une personne examine chaque photo avant que quiconque la voie.',
  ); // media_review_note
  static const photoErrType = Msg(
    'Photos can be JPEG, PNG or WebP.',
    'Les photos peuvent être JPEG, PNG ou WebP.',
  ); // media_err_type
  static const photoErrSize = Msg(
    'That photo is over 5 MB — try a smaller one.',
    'Cette photo dépasse 5 Mo — essayez-en une plus petite.',
  ); // media_err_size
  static const photoErrUpload = Msg(
    'The photo didn’t upload — please try again.',
    'La photo n’a pas été envoyée — veuillez réessayer.',
  ); // media_err_upload

  /// The support card's call button (the web shows the number; this opens
  /// the dialer with it, never calling by itself).
  static const call988 = Msg(
    'Call or text 9‑8‑8',
    'Appeler ou texter le 9‑8‑8',
  ); // mira_screen_call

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
    'Reported — a person at Dutiva will look.',
    'Signalé — une personne chez Dutiva va regarder.',
  ); // report_sent

  // Support, when the server holds a post for crisis.
  static const supportTitle = Msg('That sounds heavy', 'Ça semble lourd'); // support_title
  static const supportBody = Msg(
    'If you’re thinking about hurting yourself: call or text 9‑8‑8 — they answer, it’s free, any time. In immediate danger, 911. We held your post so you’d see this first.',
    'Si vous pensez à vous faire du mal : appelez ou textez le 9‑8‑8 — quelqu’un répond, c’est gratuit, à toute heure. En danger immédiat, le 911. Nous avons gardé votre publication de côté pour vous montrer ceci d’abord.',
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
  static const adultCheck = Msg(
    'I am 18 or older',
    'J’ai 18 ans ou plus',
  ); // handle_adult_check [FR self-authored]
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
    'Community rules — the short version\n1. Be kind. This is a support space, not a debate stage.\n2. Share experience, not instructions. “What helped me” is welcome; telling someone to start, stop, or change a treatment isn’t.\n3. Keep it anonymous. No real names — yours or anyone’s — no contact details, no identifying details.\n4. No harassment, hate, or sexual content. No spam, selling, or recruiting.\n5. In crisis? Call or text 9‑8‑8, or 911 if you’re in immediate danger. This space isn’t a crisis service.\nPosts that break the rules may be held, removed, or hidden. You can appeal any removal — a person reviews it.',
    'Règles de la communauté — la version courte\n1. Faites preuve de bienveillance. C’est un espace de soutien, pas une arène de débat.\n2. Partagez des expériences, pas des consignes. « Ce qui m’a fait du bien » est bienvenu; dire à quelqu’un de commencer, d’arrêter ou de changer un traitement ne l’est pas.\n3. Restez anonyme. Pas de vrais noms — ni le vôtre ni celui des autres —, pas de coordonnées, pas de détails identifiants.\n4. Pas de harcèlement, de haine ni de contenu sexuel. Pas de spam, de vente ni de sollicitation.\n5. En crise? Appelez ou textez le 9‑8‑8, ou le 911 en danger immédiat. Cet espace n’est pas un service de crise.\nLes publications qui enfreignent les règles peuvent être retenues, retirées ou masquées. Vous pouvez contester tout retrait — une personne le révise.',
  );
}
