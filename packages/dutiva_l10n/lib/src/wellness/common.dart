// Ported from the Wellness web app (Wellness repo, commit 995b633):
// src/i18n/messages/landing.ts (brand_name, disclaimer) and
// src/i18n/messages/portal.ts (the rest; the web key is beside each entry).
// Text as the web ships it. The web marks both files' French
// [FR self-authored — no design handoff; reviewed against the copy rules],
// so it needs the same review here before release.

part of '../../wellness.dart';

/// The strings every Wellness screen shares: the brand, the two standing
/// notices, invite-only sign-in, the shell, loading and failure, and the
/// basics of You.
abstract final class WellnessCommon {
  // landing.ts
  static const appName = Msg('Dutiva Wellness', 'Dutiva Mieux-être'); // brand_name

  /// The standing non-clinical disclaimer. Canonical: render it, never
  /// retype or paraphrase it (Wellness AGENTS.md).
  static const disclaimer = Msg(
    'Dutiva Wellness is a self-tracking and reflection tool. It does not provide medical or mental-health advice, diagnosis, or treatment — and it is not a crisis service.',
    'Dutiva Mieux-être est un outil d’autosuivi et de réflexion. Il n’offre ni conseil médical ou en santé mentale, ni diagnostic, ni traitement — et ce n’est pas un service de crise.',
  ); // disclaimer

  /// Under every conversation with Mira.
  static const miraDisclaimer = Msg(
    'Software, not a therapist — for emergencies call or text 9‑8‑8.',
    'Un logiciel, et non un ou une thérapeute — en urgence, composez ou textez le 9‑8‑8.',
  ); // mira_disclaimer

  // Access and sign-in.
  static const loading = Msg('Loading…', 'Chargement…'); // gate_loading
  static const inviteTitle = Msg(
    'Access is by invitation',
    'L’accès se fait sur invitation',
  ); // gate_invite_t
  static const inviteBody = Msg(
    'This email isn’t on the invite list. If that looks wrong, contact whoever invited you — or write to us from the invited address.',
    'Ce courriel n’est pas sur la liste d’invitations. Si c’est une erreur, contactez la personne qui vous a invité ou invitée — ou écrivez-nous depuis l’adresse invitée.',
  ); // gate_invite_b
  static const signOut = Msg('Sign out', 'Se déconnecter'); // gate_signout
  static const accessErrorTitle = Msg(
    'We couldn’t check your access',
    'Impossible de vérifier votre accès',
  ); // gate_error_t
  static const accessErrorBody = Msg(
    'The connection dropped while we looked you up. Nothing is wrong with your account — try again.',
    'La connexion a coupé pendant la vérification. Votre compte n’a aucun problème — réessayez.',
  ); // gate_error_b
  static const signInTitle = Msg('Member sign-in', 'Connexion membre'); // auth_title
  // Sign-up is open (ADR-0011): the same code signs in or makes the
  // account. [FR self-authored]
  static const signInIntro = Msg(
    'Enter your email — we’ll send a one-time code. No password. New here? The same code sets up your account.',
    'Entrez votre courriel — nous enverrons un code à usage unique. Aucun mot de passe. Nouveau ici? Le même code crée votre compte.',
  ); // auth_intro (reworded: sign-up is open)
  static const emailLabel = Msg(
    'Email',
    'Courriel',
  ); // auth_email_label (reworded) [FR self-authored]
  static const sendCode = Msg('Send code', 'Envoyer le code'); // auth_send
  static const emailPlaceholder = Msg(
    'you@example.com',
    'vous@exemple.com',
  ); // landing.ts waitlist_email_placeholder
  static const backHome = Msg('Back to the home page', 'Retour à l’accueil'); // gate_home
  static const langSwitch = Msg('FR', 'EN'); // landing.ts nav_lang_label
  static const langSwitchLabel = Msg(
    'Switch to French',
    'Passer à l’anglais',
  ); // landing.ts nav_lang_sr
  static const themeToggle = Msg(
    'Toggle dark theme',
    'Basculer le thème sombre',
  ); // landing.ts nav_theme_sr
  static const sending = Msg('Sending…', 'Envoi…'); // auth_sending
  static const codeSentTo = Msg(
    'We sent a 6-digit code to',
    'Nous avons envoyé un code à 6 chiffres à',
  ); // auth_code_sent
  static const codeLabel = Msg('Code', 'Code'); // auth_code_label
  static const verify = Msg('Verify', 'Vérifier'); // auth_verify
  static const verifying = Msg('Verifying…', 'Vérification…'); // auth_verifying
  static const differentEmail = Msg(
    'Use a different email',
    'Utiliser un autre courriel',
  ); // auth_different_email
  static const sendFailed = Msg(
    'Couldn’t send the code — try again.',
    'Le code n’a pas pu être envoyé — réessayez.',
  ); // auth_error_send
  static const codeFailed = Msg(
    'That code didn’t work — check it and try again.',
    'Ce code n’a pas fonctionné — vérifiez-le et réessayez.',
  ); // auth_error_verify
  static const invalidEmail = Msg(
    'Enter a valid email address.',
    'Entrez un courriel valide.',
  ); // auth_invalid_email

  // The shell.
  static const today = Msg('Today', 'Aujourd’hui'); // nav_today, home_title
  static const you = Msg('You', 'Vous'); // portal_nav_you, you_title

  /// The welcome meets the member where the day is (the web's dayPhase:
  /// morning 5-12, afternoon 12-17, evening 17-22, night otherwise).
  static const morning = Msg('Good morning', 'Bonjour'); // today_phase_morning
  static const afternoon = Msg('Good afternoon', 'Bon après-midi'); // today_phase_afternoon
  static const evening = Msg('Good evening', 'Bonsoir'); // today_phase_evening
  static const night = Msg('A quiet hour', 'Une heure tranquille'); // today_phase_night
  static const mira = Msg('Mira', 'Mira'); // portal_nav_mira
  static const community = Msg('Community', 'Communauté'); // portal_nav_community
  static const talkWithMira = Msg('Talk with Mira', 'Parler avec Mira'); // nav_talk_mira
  static const todaySubtitle = Msg(
    'This is your space. Arrive as you are — nothing here has to be done.',
    'C’est votre espace. Arrivez comme vous êtes — rien ici n’est obligatoire.',
  ); // home_subtitle
  static const opening = Msg(
    'Opening your space…',
    'Ouverture de votre espace…',
  ); // surface_loading
  static const loadFailed = Msg(
    'Something didn’t load — try again.',
    'Quelque chose n’a pas chargé — réessayez.',
  ); // surface_error
  static const tryAgain = Msg('Try again', 'Réessayer'); // surface_retry
  static const close = Msg('Close', 'Fermer'); // mira_close
  static const cancel = Msg('Cancel', 'Annuler'); // entry_cancel

  // You: the basics.
  static const preferences = Msg('Preferences', 'Préférences'); // you_prefs_t
  static const language = Msg('Language', 'Langue'); // you_language
  static const theme = Msg('Theme', 'Thème'); // you_theme
  static const themeSystem = Msg('Device', 'Appareil'); // you_theme_system
  static const themeLight = Msg('Light', 'Clair'); // you_theme_light
  static const themeDark = Msg('Dark', 'Sombre'); // you_theme_dark
  static const save = Msg('Save', 'Enregistrer'); // you_save
  static const saved = Msg('Saved', 'Enregistré'); // you_saved
  static const saveFailed = Msg(
    'Couldn’t save — try again.',
    'L’enregistrement a échoué — réessayez.',
  ); // you_save_error
}
