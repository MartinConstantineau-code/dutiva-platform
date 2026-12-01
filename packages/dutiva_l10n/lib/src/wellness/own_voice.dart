// Native-only (ADR-0014): Mira's voice and ears on the member's own
// provider, in "Mira & your data". The web never had these: every French
// line here is [FR self-authored].

part of '../../wellness.dart';

/// Her voice on the member's own provider: the card, the setup page and
/// the plain words about where speech goes.
abstract final class WellnessOwnVoice {
  static const sectionTitle = Msg('Her voice', 'Sa voix'); // [FR self-authored]
  static const sectionIntro = Msg(
    'Mira speaks with this device’s own voice. You can give her a voice of your own instead.',
    'Mira parle avec la voix de cet appareil. Vous pouvez plutôt lui donner une voix à vous.',
  ); // [FR self-authored]
  static const cardTitle = Msg(
    'Your own voice service',
    'Votre propre service vocal',
  ); // [FR self-authored]
  static const cardLine = Msg(
    'A speech service of yours: on your computer, or in the cloud with your own key.',
    'Un service vocal à vous : sur votre ordinateur, ou en ligne avec votre propre clé.',
  ); // [FR self-authored]
  static const cardOn = Msg('Through {host}', 'Par {host}'); // [FR self-authored]
  static const title = Msg('Your own voice', 'Votre propre voix'); // [FR self-authored]
  static const intro = Msg(
    'Any service that speaks the OpenAI audio API works: OpenRouter or OpenAI with your own key, or Kokoro, Piper or Speaches on your own computer.',
    'Tout service compatible avec l’API audio d’OpenAI convient : OpenRouter ou OpenAI avec votre propre clé, ou Kokoro, Piper ou Speaches sur votre ordinateur.',
  ); // [FR self-authored]
  static const presetOpenRouter = Msg('OpenRouter', 'OpenRouter'); // [FR self-authored]
  static const presetOpenAi = Msg('OpenAI', 'OpenAI'); // [FR self-authored]
  static const presetComputer = Msg('On my computer', 'Sur mon ordinateur'); // [FR self-authored]
  static const address = Msg('Address', 'Adresse'); // [FR self-authored]
  static const key = Msg('Your key', 'Votre clé'); // [FR self-authored]
  static const keyKept = Msg(
    'A key is kept. Leave this empty to keep it.',
    'Une clé est conservée. Laissez ce champ vide pour la garder.',
  ); // [FR self-authored]
  static const keyHint = Msg(
    'Kept only in this app’s locked vault, and sent only to this service. Dutiva never sees it.',
    'Conservée seulement dans le coffre verrouillé de l’application, et envoyée seulement à ce service. Dutiva ne la voit jamais.',
  ); // [FR self-authored]
  static const speakModel = Msg('Speaking model', 'Modèle de parole'); // [FR self-authored]
  static const voiceName = Msg('Voice', 'Voix'); // [FR self-authored]
  static const listenModel = Msg('Listening model', 'Modèle d’écoute'); // [FR self-authored]
  static const listenModelHint = Msg(
    'Leave empty if this service doesn’t listen.',
    'Laissez vide si ce service n’écoute pas.',
  ); // [FR self-authored]
  static const save = Msg('Save', 'Enregistrer'); // [FR self-authored]
  static const saved = Msg('Saved.', 'Enregistré.'); // [FR self-authored]
  static const whereItGoes = Msg(
    'What Mira says and what you say aloud go to {host}, under your account there. Dutiva doesn’t see it, and that service’s terms apply. A safety reply is never in this voice.',
    'Ce que dit Mira et ce que vous dites à voix haute vont à {host}, sous votre compte. Dutiva ne le voit pas, et les conditions de ce service s’appliquent. Une réponse de sécurité n’utilise jamais cette voix.',
  ); // [FR self-authored]
  static const speakSwitch = Msg(
    'Mira speaks with this voice',
    'Mira parle avec cette voix',
  ); // [FR self-authored]
  static const listenSwitch = Msg(
    'Mira listens through this service',
    'Mira écoute par ce service',
  ); // [FR self-authored]
  static const forget = Msg('Forget this service', 'Oublier ce service'); // [FR self-authored]
  static const forgetTitle = Msg(
    'Forget this voice service?',
    'Oublier ce service vocal?',
  ); // [FR self-authored]
  static const forgetBody = Msg(
    'Its address and your key are removed from this app. Mira goes back to this device’s voice.',
    'Son adresse et votre clé sont retirées de l’application. Mira reprend la voix de cet appareil.',
  ); // [FR self-authored]
  static const forgotten = Msg('Forgotten.', 'Oublié.'); // [FR self-authored]
  static const errAddress = Msg(
    'Use an https address, or an http address on your own computer or network.',
    'Utilisez une adresse https, ou une adresse http sur votre ordinateur ou votre réseau.',
  ); // [FR self-authored]
  static const errModel = Msg(
    'Name a speaking or listening model.',
    'Nommez un modèle de parole ou d’écoute.',
  ); // [FR self-authored]
  static const errKey = Msg(
    'The service refused your key. Check it there, then save it again.',
    'Le service a refusé votre clé. Vérifiez-la auprès du service, puis enregistrez-la de nouveau.',
  ); // [FR self-authored]
  static const errLimit = Msg(
    'The service says you’re out of credit or going too fast. Mira uses this device’s voice for now.',
    'Le service indique un manque de crédit ou trop de demandes. Mira utilise la voix de cet appareil pour l’instant.',
  ); // [FR self-authored]
}
