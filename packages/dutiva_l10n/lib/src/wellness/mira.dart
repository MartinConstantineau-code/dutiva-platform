// Ported from the Wellness web app (Wellness repo, commit c04af9f):
// src/i18n/messages/portal.ts, Mira's conversation (MiraChat.tsx); the web
// key is beside each entry. Text as the web ships it. The web marks its
// French [FR self-authored — no design handoff; reviewed against the copy
// rules], so it needs the same review here before release. The starter
// prompts speak to Mira in "tu", as the web's do.
//
// Mira's own words come from the server, already guarded (the crisis
// route, the legal limit, the safe fallbacks); the app never writes them.

part of '../../wellness.dart';

/// Mira's conversation: the screen's chrome, the composer, waiting, and
/// failures. Her name, "Talk with Mira" and the proposal answers are in
/// [WellnessCommon] and [WellnessMemoryText].
abstract final class WellnessMira {
  static const presence = Msg(
    'Here with you — take your time',
    'Ici avec vous — prenez votre temps',
  ); // mira_presence
  static const loading = Msg('Mira’s getting ready…', 'Mira se prépare…'); // mira_loading
  static const logLabel = Msg('Conversation with Mira', 'Conversation avec Mira'); // mira_log_aria

  static const empty = Msg(
    'Say hi, tell her about your day, or ask her to explain something — she can also help you log today if you’d rather talk than type.',
    'Dites bonjour, parlez-lui de votre journée ou demandez-lui d’expliquer quelque chose — elle peut aussi noter votre journée si vous préférez parler qu’écrire.',
  ); // mira_empty

  /// Starters that fill the composer; they never send by themselves.
  static const discuss = Msg('Discuss with Mira', 'En parler à Mira'); // mira_discuss
  static const discussSeed = Msg(
    'Can we talk about {day}?',
    'On peut parler du {day}?',
  ); // mira_discuss_seed

  /// A day's seed, quoting the day's own words — its note, a journal
  /// line, a record title, a memory, or its mood and energy words —
  /// so the member reads their own words in the composer and chooses
  /// to send them. The seed never sends by itself.
  static const discussDaySeed = Msg(
    'Can we talk about {day}? “{quote}”',
    'On peut parler du {day}? « {quote} »',
  ); // [FR self-authored]

  /// A record item's seed, quoting the item's own title (and its note
  /// when it has one). As the day's seed: a quote, never a new message
  /// written for the member.
  static const discussRecordSeed = Msg(
    'Can we talk about “{quote}”?',
    'On peut parler de « {quote} »?',
  ); // [FR self-authored]

  /// A check-in reflection's seed, quoting Mira's own words back to
  /// her — so the member reads the reflection in the composer and
  /// chooses to talk it over. The seed never sends by itself.
  static const discussReflectionSeed = Msg(
    'Can we talk about what you noticed? “{quote}”',
    'On peut parler de ce que tu as remarqué? « {quote} »',
  ); // [FR self-authored]
  static const seedDay = Msg(
    'Let me tell you about my day.',
    'Laisse-moi te raconter ma journée.',
  ); // mira_seed_day
  static const seedLog = Msg(
    'Can you help me log today?',
    'Tu peux m’aider à noter ma journée?',
  ); // mira_seed_log
  static const seedExplain = Msg(
    'Can you explain something to me?',
    'Tu peux m’expliquer quelque chose?',
  ); // mira_seed_explain

  static const typing = Msg('Mira is thinking…', 'Mira réfléchit…'); // mira_typing
  static const slow = Msg(
    'Still working — replies can take a minute.',
    'Toujours en cours — les réponses peuvent prendre une minute.',
  ); // mira_slow
  static const busyWeb = Msg('Searching the web…', 'Recherche sur le web…'); // mira_busy_web
  static const busyPage = Msg('Reading a page…', 'Lecture d’une page…'); // mira_busy_page
  static const busyRecord = Msg(
    'Looking in your record…',
    'Consultation de votre dossier…',
  ); // mira_busy_record
  static const busyGeneric = Msg(
    'Looking something up…',
    'Recherche en cours…',
  ); // mira_busy_generic

  static const composer = Msg('Tell Mira…', 'Dites à Mira…'); // mira_composer_ph
  static const send = Msg('Send', 'Envoyer'); // mira_send
  static const stop = Msg('Stop', 'Arrêter'); // mira_stop
  static const charsLeft = Msg('{n} characters left', '{n} caractères restants'); // mira_chars_left
  static const earlier = Msg('Earlier messages', 'Messages précédents'); // mira_earlier
  static const earlierLoading = Msg('Loading…', 'Chargement…'); // mira_earlier_loading

  static const error = Msg(
    'Mira isn’t reachable right now — try again in a moment.',
    'Mira n’est pas joignable pour l’instant — réessayez dans un moment.',
  ); // mira_error
  static const errorRateLimited = Msg(
    'That’s a lot of messages in a short time — give it a few minutes, then try again.',
    'Ça fait beaucoup de messages en peu de temps — attendez quelques minutes, puis réessayez.',
  ); // mira_error_ratelimited
  static const errorNotConfigured = Msg(
    'Mira isn’t available on our side yet. You can choose another model in Mira & your data.',
    'Mira n’est pas encore offerte de notre côté. Vous pouvez choisir un autre modèle dans Mira et vos données.',
  ); // mira_error_notconfigured

  /// Beside Save on the check-in: talk it through instead.
  static const tellInstead = Msg('Tell Mira instead', 'Le dire à Mira plutôt'); // mira_tell_instead

  /// What "Tell Mira instead" puts in the composer (a trailing space, so
  /// the member writes on).
  static const tellSeed = Msg(
    'Let me tell you about today: ',
    'Laisse-moi te raconter ma journée : ',
  ); // mira_tell_seed

  // Her conversations, edits and feedback.
  static const threads = Msg('Conversations', 'Conversations'); // mira_threads

  /// The header's menu on a phone: her earlier conversations and the
  /// practices, so her name and presence line keep the bar.
  static const more = Msg('More', 'Plus'); // [FR self-authored]

  /// Mira as an Android bubble: her conversation floats over other apps
  /// in a small window, when the member asks (Android 11+).
  static const floatBubble = Msg(
    'Float as a bubble',
    'Faire flotter en bulle',
  ); // [FR self-authored]
  static const bubbleChannel = Msg('Mira’s bubble', 'La bulle de Mira'); // [FR self-authored]
  static const bubbleYou = Msg('You', 'Vous'); // [FR self-authored]
  static const bubblesOff = Msg(
    'Bubbles are off for Dutiva Wellness. Turn them on in Settings, then try again.',
    'Les bulles sont désactivées pour Dutiva Mieux-être. Activez-les dans les Paramètres, puis réessayez.',
  ); // [FR self-authored]
  static const bubbleSettings = Msg('Settings', 'Paramètres'); // [FR self-authored]
  static const bubbleAllow = Msg(
    'Allow notifications for Dutiva Wellness, then choose Float as a bubble again.',
    'Autorisez les notifications de Dutiva Mieux-être, puis choisissez de nouveau Faire flotter en bulle.',
  ); // [FR self-authored]
  static const bubbleRefused = Msg(
    'Mira couldn’t float just now. Try again in a moment.',
    'Mira n’a pas pu flotter pour l’instant. Réessayez dans un moment.',
  ); // [FR self-authored]
  static const newThread = Msg('New conversation', 'Nouvelle conversation'); // mira_new_thread
  static const threadGeneric = Msg('Conversation', 'Conversation'); // mira_thread_generic
  static const noThreads = Msg(
    'No conversations yet.',
    'Pas encore de conversations.',
  ); // mira_no_threads
  static const threadCurrent = Msg('open', 'ouverte'); // mira_thread_current
  static const threadEmpty = Msg('No messages yet', 'Aucun message'); // mira_thread_empty
  static const threadPhoto = Msg('Photo', 'Photo'); // mira_thread_photo
  static const delete = Msg('Delete', 'Supprimer'); // mira_delete
  static const deleteConfirm = Msg('Delete?', 'Supprimer?'); // mira_delete_confirm
  static const edit = Msg('Edit and resend', 'Modifier et renvoyer'); // mira_edit
  static const helpful = Msg('Helpful', 'Utile'); // mira_helpful
  static const unhelpful = Msg('Not helpful', 'Pas utile'); // mira_unhelpful
  static const dayToday = Msg('Today', 'Aujourd’hui'); // mira_day_today
  static const dayYesterday = Msg('Yesterday', 'Hier'); // mira_day_yesterday

  // Photos with a message, and a conversation's own title.
  static const attach = Msg('Add a photo', 'Ajouter une photo'); // mira_attach
  static const photoRemove = Msg('Remove photo', 'Retirer la photo'); // mira_photo_remove
  static const photoOne = Msg('photo attached', 'photo jointe'); // mira_photo_one
  static const photoMany = Msg('{n} photos attached', '{n} photos jointes'); // mira_photo_many

  /// The photo line's worded form, when the member hides all counts (S5).
  static const photoWords = Msg('Photos attached', 'Photos jointes'); // [FR self-authored]
  static const rename = Msg('Rename', 'Renommer'); // mira_rename

  /// The quiet line under a knowledge-backed reply, before its titles
  /// (the web's `mira_sources` under MiraChat's bubbles). The colon is
  /// in the pair — French sets a narrow no-break space before it, where
  /// the web's pair holds the word alone. [FR self-authored]
  static const sources = Msg('Sources:', 'Sources :'); // mira_sources [FR self-authored]

  // A crisis turn's fixed words (ADR-0005): the route line and the
  // card, ported from the server's `crisisRouteLine` — the core's
  // signal picks the variant, never the network and never a model.

  /// The fixed route line on a self-harm signal (or one that carries
  /// both flags): 9-8-8 first, 911 for immediate danger. The server's
  /// line speaks to the member in "tu"; the catalogue's own crisis card
  /// says "vous", so the app does too. [FR self-authored]
  static const crisisRouteSelf = Msg(
    'If you’re thinking about hurting yourself, please call or text 9‑8‑8 — someone answers, it’s free, any time. If you’re in immediate danger, call 911.',
    'Si vous pensez à vous faire du mal, appelez ou textez le 9‑8‑8 — quelqu’un répond, c’est gratuit, à toute heure. En danger immédiat, le 911.',
  ); // mira_crisis_route_self [FR self-authored]

  /// The route line on a harm-to-others-only signal: 911 first.
  /// [FR self-authored]
  static const crisisRouteOthers = Msg(
    'If someone could be hurt right now, call 911. To talk to someone right away, 9‑8‑8 answers any time (call or text).',
    'Si quelqu’un risque d’être blessé maintenant, appelez le 911. Pour parler à quelqu’un tout de suite, le 9‑8‑8 répond à toute heure (appel ou texto).',
  ); // mira_crisis_route_others [FR self-authored]

  /// The card's text button: texting 9-8-8 reaches the same line.
  /// [FR self-authored]
  static const crisisText = Msg('Text 9‑8‑8', 'Texto 9‑8‑8'); // mira_crisis_text [FR self-authored]

  /// When the device has no phone line: 911, and another way to reach
  /// 9-8-8 — calls and texts go over the phone network, not the
  /// internet. [FR self-authored]
  static const crisisNoPhone = Msg(
    'No phone line on this device: any phone — a friend’s, a neighbour’s — calls or texts 9‑8‑8. In danger right now, call 911.',
    'Pas de ligne téléphonique sur cet appareil : un proche ou un voisin peut appeler ou texter le 9‑8‑8 pour vous. En danger immédiat, le 911.',
  ); // mira_crisis_nophone [FR self-authored]

  /// Lets the member set the card aside; the turn's words stay.
  /// [FR self-authored]
  static const crisisDismiss = Msg(
    'Thanks, I have it',
    'Merci, c’est noté',
  ); // mira_crisis_dismiss [FR self-authored]

  /// Under a member's words kept on the device: they go by themselves
  /// when the network answers again. [FR self-authored]
  static const unsentNote = Msg(
    'Not sent yet — it goes when the network returns.',
    'Pas encore envoyé — il part quand le réseau revient.',
  ); // mira_unsent [FR self-authored]

  /// On a held turn past the core's age limit: it no longer goes by
  /// itself — "Send now" sends it anyway. [FR self-authored]
  static const unsentSendNow = Msg('Send now', 'Envoyer maintenant'); // [FR self-authored]

  /// The held turn's other choice: the vault forgets it (the route line
  /// and the card stay). [FR self-authored]
  static const unsentRemove = Msg('Remove', 'Retirer'); // [FR self-authored]
}

/// The web's busy line for the tools Mira is using (busyLabel.ts).
Msg miraBusyLabel(List<String> tools) {
  if (tools.contains('web_search')) return WellnessMira.busyWeb;
  if (tools.contains('web_fetch')) return WellnessMira.busyPage;
  if (tools.any((t) => t == 'search_record' || t == 'get_recent_record')) {
    return WellnessMira.busyRecord;
  }
  return WellnessMira.busyGeneric;
}
