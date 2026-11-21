// Ported from the Wellness web app (Wellness repo): src/i18n/messages/
// portal.ts, Voice (P5); the web key is beside each entry. Where the web
// speaks of the browser or of "her window", the app says what the device
// does, and those lines are marked [FR self-authored].

part of '../../wellness.dart';

/// Talking with Mira: dictation, reading her replies aloud, and the voice
/// call (ADR-0003).
abstract final class WellnessVoice {
  // Dictation.
  static const mic = Msg('Dictate', 'Dicter'); // voice_mic
  static const stop = Msg('Stop dictating', 'Arrêter la dictée'); // voice_stop
  static const denied = Msg(
    'Mic blocked — allow the microphone in Settings',
    'Micro bloqué — autorisez le micro dans les Réglages',
  ); // voice_denied [FR self-authored]
  static const noSpeech = Msg(
    'Didn’t hear anything — check the mic and try again',
    'Rien entendu — vérifiez le micro et réessayez',
  ); // voice_no_speech
  static const unavailable = Msg(
    'Dictation couldn’t reach the speech service — try again',
    'La dictée n’a pas pu joindre le service vocal — réessayez',
  ); // voice_unavailable
  // The mic can't open on this device at all. [FR self-authored]
  static const noMic = Msg(
    'This device’s microphone couldn’t start for dictation',
    'Le micro de cet appareil n’a pas pu démarrer pour la dictée',
  );
  // Sign-up is open, the speech service is invite-only (ADR-0011).
  // [FR self-authored]
  static const inviteOnly = Msg(
    'Dictation uses Dutiva’s cloud, which is invite-only for now. Your keyboard’s own dictation still works.',
    'La dictée passe par le nuage de Dutiva, sur invitation pour l’instant. La dictée de votre clavier fonctionne toujours.',
  );
  // The browser's ear on the device, downloading its model the first
  // time (ear/worker.js). [FR self-authored]
  static const preparing = Msg(
    'Getting dictation ready on this device — a one-time download. After that, what you say is recognized on the device.',
    'Préparation de la dictée sur cet appareil — un téléchargement unique. Ensuite, ce que vous dites est reconnu sur l’appareil.',
  );
  // What the device said when the mic failed, to pass on. [FR self-authored]
  static const details = Msg('Details', 'Détails');
  static const detailsTitle = Msg('What the device said', 'Ce que l’appareil a répondu');
  static const detailsBody = Msg(
    'If dictation keeps failing, copy this and send it to us. It holds no words and no audio.',
    'Si la dictée échoue encore, copiez ceci et envoyez-le-nous. Il ne contient ni mots ni audio.',
  );

  // Her replies, aloud.
  static const speak = Msg('Read aloud', 'Lire à voix haute'); // voice_speak
  static const stopRead = Msg('Stop reading', 'Arrêter la lecture'); // voice_stop_read
  static const mode = Msg('Voice replies', 'Réponses vocales'); // voice_mode
  static const modeHint = Msg(
    'Mira reads each reply aloud as it arrives, with a voice on this device.',
    'Mira lit chaque réponse à voix haute dès qu’elle arrive, avec une voix de cet appareil.',
  ); // [FR self-authored]

  // The call.
  static const callStart = Msg('Start a voice call', 'Démarrer un appel vocal'); // call_start
  static const callTitle = Msg('Voice call', 'Appel vocal'); // call_title
  static const callCaptions = Msg(
    'Call in captions',
    'Appel sous-titré',
  ); // the call with no voice on the device [FR self-authored]
  static const callEnd = Msg('End call', 'Terminer l’appel'); // call_end
  static const listening = Msg(
    'Listening — talk when you’re ready',
    'À l’écoute — parlez quand vous voulez',
  ); // call_listening
  static const thinking = Msg('Mira’s thinking…', 'Mira réfléchit…'); // call_thinking
  static const speaking = Msg(
    'Mira’s speaking — tap the call to interrupt',
    'Mira parle — touchez l’appel pour l’interrompre',
  ); // call_speaking [FR self-authored]
  static const speakingCaptions = Msg(
    'Mira’s replying in captions — tap the call to interrupt',
    'Mira répond en sous-titres — touchez l’appel pour l’interrompre',
  ); // [FR self-authored]
  static const micOpening = Msg('Opening the mic…', 'Ouverture du micro…'); // [FR self-authored]
  static const talk = Msg('Tap to talk', 'Touchez pour parler'); // call_talk
  static const ptt = Msg('Tap-to-talk', 'Appuyer pour parler'); // call_ptt
  static const openMic = Msg('Open mic', 'Micro ouvert'); // call_open_mic
  static const mute = Msg('Mute mic', 'Couper le micro'); // call_mute
  static const unmute = Msg('Unmute mic', 'Réactiver le micro'); // call_unmute
  static const muted = Msg(
    'Muted — she can’t hear you',
    'Micro coupé — elle ne vous entend pas',
  ); // call_muted
  static const pttHint = Msg(
    'Tap the call, talk, tap again to send',
    'Touchez l’appel, parlez, retouchez pour envoyer',
  ); // call_ptt_hint [FR self-authored]
  static const recording = Msg(
    'Recording — tap the call to send',
    'Enregistrement — touchez l’appel pour envoyer',
  ); // call_recording [FR self-authored]
  static const hearing = Msg(
    'Hearing you — pause when you’re done',
    'Je vous écoute — faites une pause quand vous avez fini',
  ); // call_hearing
  static const retry = Msg(
    'Tap the call to try again',
    'Touchez l’appel pour réessayer',
  ); // call_note_retry
  static const callUnavailable = Msg(
    'The mic couldn’t reach the speech service.',
    'Le micro n’a pas pu joindre le service vocal.',
  ); // call_unavailable
  static const noReply = Msg(
    'Mira couldn’t answer — try that again',
    'Mira n’a pas pu répondre — réessayez',
  ); // call_no_reply [FR self-authored]
  static const noVoice = Msg(
    'Her voice couldn’t play — her reply is in the conversation',
    'Sa voix n’a pas pu jouer — sa réponse est dans la conversation',
  ); // call_no_voice [FR self-authored]

  // Her figure and the video call (docs/plans/mira-avatar.md, C1): the
  // app's own words, no web source.
  static const figure = Msg(
    'Mira, drawn as an illustration',
    'Mira, sous forme d’illustration',
  ); // [FR self-authored]
  static const videoStart = Msg(
    'Start a video call',
    'Démarrer un appel vidéo',
  ); // [FR self-authored]
  static const videoShow = Msg('See Mira', 'Voir Mira'); // [FR self-authored]
  static const videoTitle = Msg(
    'Video call with Mira',
    'Appel vidéo avec Mira',
  ); // [FR self-authored]
  static const cameraOff = Msg(
    'Your camera stays off — only Mira is on screen',
    'Votre caméra reste éteinte — seule Mira est à l’écran',
  ); // [FR self-authored]
  static const captionsOnly = Msg(
    'No voice on this device — her words show here instead',
    'Aucune voix sur cet appareil — ses paroles s’affichent ici',
  ); // [FR self-authored]

  /// What she says as a video call opens, before she listens.
  static const greeting = Msg(
    'Hi, I’m Mira. I’m here to listen — what’s on your mind today?',
    'Bonjour, je suis Mira. Je suis là pour vous écouter — de quoi aimeriez-vous parler aujourd’hui ?',
  ); // [FR self-authored]
}

/// The line for a call's note (the core's `CallView.note`).
Msg? callNote(String? note) => switch (note) {
  'denied' => WellnessVoice.denied,
  'no-speech' => WellnessVoice.noSpeech,
  'unavailable' => WellnessVoice.callUnavailable,
  'no-reply' => WellnessVoice.noReply,
  'no-voice' => WellnessVoice.noVoice,
  _ => null,
};

/// The line for a dictation that failed (`denied`, `no-speech`, or
/// anything else).
Msg dictationFailure(String failure) => switch (failure) {
  'denied' => WellnessVoice.denied,
  'no-speech' => WellnessVoice.noSpeech,
  'unavailable' => WellnessVoice.noMic,
  'invite-only' => WellnessVoice.inviteOnly,
  _ => WellnessVoice.unavailable,
};
